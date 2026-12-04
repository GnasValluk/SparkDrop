//! Long-running SparkDrop node: discovery, trust, pairing and transfers.
//!
//! The FFI bridge and future platform shells share this service. Commands and
//! snapshots use JSON so the Dart layer can evolve independently from the
//! bridge plumbing; the wire protocol stays typed in `sparkdrop-proto`.
//!
//! Every command is handled on the caller thread and long-running work moves to
//! the Tokio runtime owned by [`NodeService`]. `poll` returns a complete
//! snapshot, so a UI that misses a tick still converges.

use std::{
    collections::HashMap,
    net::{IpAddr, Ipv4Addr},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
        mpsc as std_mpsc,
    },
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sparkdrop_net::{
    Announcement, ConfirmFn, ConnectionLimiter, DEFAULT_MAX_BYTES, DEFAULT_PORT,
    DEFAULT_PROBE_BYTES, DiscoveredPeer, DiscoverySession, DiscoverySource, Identity,
    MAX_PROBE_BYTES, NetError, PairClientOptions, PairServerOptions, PairTrust, PairingTicket,
    PeerAddr, Progress, ReceiveOptions, SendOptions, SessionCommand, TrustLookup, format_sas,
    hex_fingerprint, hex_session, local_addresses, pair_connect_timeout, pair_listen_timeout,
    parse_fingerprint, parse_session, probe_throughput, random_pairing_secret, random_session,
    receive_once, send_path,
};
use sparkdrop_net::{FileEvent, FileStatus};
use sparkdrop_proto::{ConflictPolicy, ErrorCode, Offer, PROTOCOL_VERSION, Platform};
use sparkdrop_store::{
    TransferDirection, TransferRecord, TrustStore, TrustVerdict, TrustedDevice, now_unix,
};
use tokio::{net::TcpListener, sync::broadcast};

/// How long the UI has to answer an incoming offer or SAS prompt.
const UI_TIMEOUT: Duration = Duration::from_secs(120);
/// Snapshot cadence while a transfer is running.
const TICK: Duration = Duration::from_millis(500);

/// Configuration supplied by the shell when the node starts.
#[derive(Debug, Clone, Default, Deserialize)]
pub struct NodeConfig {
    #[serde(default)]
    pub name: Option<String>,
    /// Control port. `0` picks a free port.
    #[serde(default)]
    pub port: Option<u16>,
    #[serde(default)]
    pub receive_dir: Option<String>,
    #[serde(default)]
    pub identity: Option<String>,
    #[serde(default)]
    pub store: Option<String>,
    #[serde(default)]
    pub auto_accept: Option<bool>,
    #[serde(default)]
    pub max_threads: Option<usize>,
}

#[derive(Debug, Clone)]
struct Settings {
    device_name: String,
    port: u16,
    receive_dir: PathBuf,
    identity_path: PathBuf,
    store_path: PathBuf,
    auto_accept: bool,
    max_threads: usize,
    conflict: ConflictPolicy,
    max_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
struct PeerView {
    id: String,
    name: String,
    platform: String,
    address: Option<String>,
    fingerprint: Option<String>,
    trusted: bool,
    online: bool,
    /// Unix seconds. Online peers are "seen now"; offline peers keep the value
    /// persisted by the trust store so the UI can say "seen 2 h ago".
    last_seen: Option<i64>,
    source: String,
}

#[derive(Debug, Clone, Serialize)]
struct FileView {
    file_id: u64,
    path: String,
    size: u64,
    status: String,
}

/// The UI only renders a short tail of the per-file list, so the node keeps
/// the newest entries instead of every file in a 100 000-file session.
const MAX_TRANSFER_FILES: usize = 256;

#[derive(Debug, Clone, Serialize)]
struct TransferView {
    session_id: String,
    direction: String,
    peer_id: String,
    peer_name: String,
    state: String,
    bytes_done: u64,
    bytes_total: u64,
    files_done: u64,
    files_total: u64,
    speed_bps: u64,
    eta_seconds: Option<u64>,
    save_path: Option<String>,
    error: Option<String>,
    files: Vec<FileView>,
}

#[derive(Debug, Clone, Serialize)]
struct OfferView {
    session_id: String,
    name: String,
    peer_name: String,
    bytes: u64,
    items: u64,
    scanning: bool,
}

#[derive(Debug, Clone, Serialize)]
struct PairingView {
    mode: String,
    state: String,
    pin: Option<String>,
    qr: Option<String>,
    address: Option<String>,
    sas: Option<String>,
    peer_id: Option<String>,
    peer_name: Option<String>,
    peer_fingerprint: Option<String>,
    error: Option<String>,
    expires_at: Option<i64>,
}

impl PairingView {
    fn waiting(mode: &str) -> Self {
        Self {
            mode: mode.to_owned(),
            state: "waiting".to_owned(),
            pin: None,
            qr: None,
            address: None,
            sas: None,
            peer_id: None,
            peer_name: None,
            peer_fingerprint: None,
            error: None,
            expires_at: None,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
struct ProbeView {
    state: String,
    peer_id: String,
    peer_name: String,
    bytes: u64,
    elapsed_ms: u64,
    bytes_per_second: u64,
    error: Option<String>,
}

#[derive(Debug, Default)]
struct Live {
    peers: Vec<PeerView>,
    transfers: Vec<TransferView>,
    offers: Vec<OfferView>,
    pairing: Option<PairingView>,
    probe: Option<ProbeView>,
    warnings: Vec<String>,
    actual_port: u16,
    started_at: i64,
}

struct Shared {
    identity: Identity,
    store: Mutex<TrustStore>,
    settings: Mutex<Settings>,
    live: Mutex<Live>,
    offer_waiters: Mutex<HashMap<String, std_mpsc::Sender<bool>>>,
    sas_waiter: Mutex<Option<std_mpsc::Sender<bool>>>,
    send_commands: Mutex<HashMap<String, broadcast::Sender<SessionCommand>>>,
    running: AtomicBool,
}

impl Shared {
    fn update<F: FnOnce(&mut Live)>(&self, update: F) {
        let mut guard = self.live.lock().expect("live state");
        update(&mut guard);
    }

    fn upsert_transfer(&self, view: TransferView) {
        self.update(|live| {
            if let Some(existing) = live
                .transfers
                .iter_mut()
                .find(|item| item.session_id == view.session_id)
            {
                *existing = view;
            } else {
                live.transfers.push(view);
            }
        });
    }

    fn update_transfer<F: FnOnce(&mut TransferView)>(&self, session_id: &str, update: F) {
        self.update(|live| {
            if let Some(view) = live
                .transfers
                .iter_mut()
                .find(|item| item.session_id == session_id)
            {
                update(view);
            }
        });
    }

    fn set_pairing(&self, view: Option<PairingView>) {
        self.update(|live| live.pairing = view);
    }

    fn pairing_update<F: FnOnce(&mut PairingView)>(&self, update: F) {
        self.update(|live| {
            if let Some(view) = live.pairing.as_mut() {
                update(view);
            }
        });
    }

    fn push_warning(&self, message: String) {
        self.update(|live| {
            if live.warnings.len() >= 50 {
                live.warnings.remove(0);
            }
            live.warnings.push(message);
        });
    }

    fn record(&self, record: &TransferRecord) {
        if let Ok(store) = self.store.lock() {
            if let Err(error) = store.record_transfer(record) {
                self.push_warning(format!("history: {error}"));
            }
        }
    }
}

/// Long-running node. One instance per process is expected.
pub struct NodeService {
    runtime: tokio::runtime::Runtime,
    shared: Mutex<Option<Arc<Shared>>>,
    started: AtomicBool,
}

impl std::fmt::Debug for NodeService {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("NodeService")
            .field("started", &self.started.load(Ordering::Relaxed))
            .finish_non_exhaustive()
    }
}

impl NodeService {
    /// Build the runtime without starting discovery or listeners.
    pub fn new() -> Result<Self, String> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .thread_name("sparkdrop-node")
            .build()
            .map_err(|error| format!("runtime: {error}"))?;
        Ok(Self {
            runtime,
            shared: Mutex::new(None),
            started: AtomicBool::new(false),
        })
    }

    /// Handle one JSON command and return a JSON reply.
    pub fn call(&self, request: &str) -> String {
        match self.handle(request) {
            Ok(data) => json!({ "ok": true, "data": data }).to_string(),
            Err(message) => json!({ "ok": false, "error": message }).to_string(),
        }
    }

    fn handle(&self, request: &str) -> Result<Value, String> {
        let value: Value =
            serde_json::from_str(request).map_err(|error| format!("invalid request: {error}"))?;
        let command = value
            .get("cmd")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing cmd".to_owned())?;

        if command == "start" {
            let config: NodeConfig = serde_json::from_value(
                value
                    .get("config")
                    .cloned()
                    .unwrap_or_else(|| Value::Object(serde_json::Map::new())),
            )
            .map_err(|error| format!("invalid config: {error}"))?;
            return self.start(config);
        }
        if command == "status" {
            return self.status();
        }

        let shared = self
            .shared
            .lock()
            .map_err(|_| "node state poisoned".to_owned())?
            .clone()
            .ok_or_else(|| "node is not running".to_owned())?;
        let shared = &shared;

        match command {
            "poll" => self.snapshot(shared),
            "stop" => self.stop_node(shared),
            "pair_start" => self.pair_start(shared, &value),
            "pair_confirm" => self.pair_confirm(shared, &value),
            "pair_cancel" => {
                shared.set_pairing(None);
                shared.update(|live| live.offers.clear());
                Ok(Value::Null)
            }
            "respond_offer" => self.respond_offer(shared, &value),
            "send" => self.send(shared, &value),
            "session" => self.session(shared, &value),
            "trusted_list" => self.trusted_list(shared),
            "trusted_remove" => self.trusted_remove(shared, &value),
            "trusted_auto" => self.trusted_auto(shared, &value),
            "settings_get" => Ok(self.settings_json(shared)),
            "settings_set" => self.settings_set(shared, &value),
            "history" => self.history(shared),
            "net_test" => self.net_test(shared, &value),
            "export_logs" => self.export_logs(shared),
            other => Err(format!("unknown command: {other}")),
        }
    }

    fn start(&self, config: NodeConfig) -> Result<Value, String> {
        if self.started.load(Ordering::Relaxed) {
            return self.status();
        }

        let identity_path = config
            .identity
            .as_deref()
            .map(PathBuf::from)
            .unwrap_or_else(default_identity_path);
        let store_path = config
            .store
            .as_deref()
            .map(PathBuf::from)
            .unwrap_or_else(|| default_store_path(&identity_path));
        let receive_dir = config
            .receive_dir
            .as_deref()
            .map(PathBuf::from)
            .unwrap_or_else(default_receive_dir);
        std::fs::create_dir_all(&receive_dir).map_err(|error| format!("receive dir: {error}"))?;

        let identity = Identity::load_or_create(&identity_path)
            .map_err(|error| format!("identity: {error}"))?;
        let store = TrustStore::open(&store_path).map_err(|error| format!("store: {error}"))?;

        let mut settings = Settings {
            device_name: config
                .name
                .clone()
                .unwrap_or_else(default_device_name)
                .chars()
                .filter(|character| !character.is_control())
                .take(64)
                .collect(),
            port: config.port.unwrap_or(DEFAULT_PORT),
            receive_dir,
            identity_path,
            store_path,
            auto_accept: config.auto_accept.unwrap_or(false),
            max_threads: config.max_threads.unwrap_or(0),
            conflict: ConflictPolicy::Rename,
            max_bytes: DEFAULT_MAX_BYTES,
        };
        if let Some(value) = store.setting("device_name").ok().flatten() {
            if !value.trim().is_empty() {
                settings.device_name = value;
            }
        }
        if let Some(value) = store.setting("receive_dir").ok().flatten() {
            let path = PathBuf::from(value);
            if !path.as_os_str().is_empty() {
                settings.receive_dir = path;
            }
        }
        if let Some(value) = store.setting("auto_accept").ok().flatten() {
            settings.auto_accept = value == "true";
        }
        if let Some(value) = store.setting("max_threads").ok().flatten() {
            settings.max_threads = value.parse().unwrap_or(settings.max_threads);
        }
        if let Some(value) = store.setting("port").ok().flatten() {
            if let Ok(port) = value.parse::<u16>() {
                if port >= 1024 {
                    settings.port = port;
                }
            }
        }
        if let Some(value) = store.setting("conflict").ok().flatten() {
            settings.conflict = conflict_from_str(&value);
        }

        let listener = self
            .runtime
            .block_on(TcpListener::bind(("0.0.0.0", settings.port)))
            .map_err(|error| format!("bind port {}: {error}", settings.port))?;
        let actual_port = listener
            .local_addr()
            .map_err(|error| format!("local addr: {error}"))?
            .port();

        let shared = Arc::new(Shared {
            identity: identity.clone(),
            store: Mutex::new(store),
            settings: Mutex::new(settings),
            live: Mutex::new(Live {
                actual_port,
                started_at: now_unix(),
                ..Live::default()
            }),
            offer_waiters: Mutex::new(HashMap::new()),
            sas_waiter: Mutex::new(None),
            send_commands: Mutex::new(HashMap::new()),
            running: AtomicBool::new(true),
        });

        self.started.store(true, Ordering::Relaxed);
        *self
            .shared
            .lock()
            .map_err(|_| "node state poisoned".to_owned())? = Some(Arc::clone(&shared));

        let receive_shared = Arc::clone(&shared);
        self.runtime.spawn(async move {
            receive_loop(receive_shared, listener).await;
        });

        spawn_discovery(Arc::clone(&shared), identity);
        refresh_from_discovery(&shared, &[]);
        self.snapshot(&shared)
    }

    fn stop_node(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        shared.running.store(false, Ordering::Relaxed);
        self.started.store(false, Ordering::Relaxed);
        shared.set_pairing(None);
        let snapshot = self.snapshot(shared);
        if let Ok(mut slot) = self.shared.lock() {
            *slot = None;
        }
        snapshot
    }

    fn status(&self) -> Result<Value, String> {
        let shared = self
            .shared
            .lock()
            .map_err(|_| "node state poisoned".to_owned())?
            .clone();
        match shared {
            Some(shared) => self.snapshot(&shared),
            None => Ok(json!({ "running": false })),
        }
    }

    fn snapshot(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        snapshot_value(shared)
    }

    fn pair_start(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let mode = value
            .get("mode")
            .and_then(Value::as_str)
            .unwrap_or("receive");
        match mode {
            "receive" => self.pair_receive(shared),
            "send" => self.pair_send(shared, value),
            other => Err(format!("unknown pairing mode: {other}")),
        }
    }

    fn pair_receive(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let (token, pin) =
            random_pairing_secret().map_err(|error| format!("pairing secret: {error}"))?;
        let listener = self
            .runtime
            .block_on(TcpListener::bind(("0.0.0.0", 0)))
            .map_err(|error| format!("pairing bind: {error}"))?;
        let port = listener
            .local_addr()
            .map_err(|error| format!("pairing addr: {error}"))?
            .port();
        let host = reachable_host();
        let ticket = PairingTicket::new(
            PeerAddr::new(host.clone(), port),
            shared.identity.fingerprint(),
            token,
        );
        let mut view = PairingView::waiting("receive");
        view.pin = Some(pin.clone());
        view.qr = Some(ticket.to_uri());
        view.address = Some(format!("{host}:{port}"));
        view.expires_at = Some(now_unix() + 300);
        shared.set_pairing(Some(view.clone()));

        let shared_task = Arc::clone(shared);
        let identity = shared.identity.clone();
        let name = shared
            .settings
            .lock()
            .expect("settings")
            .device_name
            .clone();
        self.runtime.spawn(async move {
            let mut options = PairServerOptions::new(name, token);
            options.pin = pin;
            options.trust = trust_lookup(Arc::clone(&shared_task));
            options.confirm = sas_confirm(Arc::clone(&shared_task));
            match pair_listen_timeout(listener, &identity, options).await {
                Ok(peer) => {
                    save_paired(&shared_task, &peer);
                    shared_task.pairing_update(|view| {
                        view.state = "success".to_owned();
                        view.sas = Some(format_sas(peer.sas));
                        view.peer_id = Some(bytes_hex(&peer.device_id));
                        view.peer_name = Some(peer.name.clone());
                        view.peer_fingerprint = Some(hex_fingerprint(peer.fingerprint));
                    });
                    shared_task.push_warning(format!("paired with {}", peer.name));
                }
                Err(error) => {
                    shared_task.pairing_update(|view| {
                        view.state = "error".to_owned();
                        view.error = Some(error.to_string());
                    });
                }
            }
        });
        serde_json::to_value(view).map_err(|error| error.to_string())
    }

    fn pair_send(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let name = shared
            .settings
            .lock()
            .expect("settings")
            .device_name
            .clone();
        let mut options = PairClientOptions::new(name);

        let (addr, mut fingerprint) = if let Some(qr) = value.get("qr").and_then(Value::as_str) {
            let ticket = PairingTicket::parse(qr).map_err(|error| error.to_string())?;
            options.token = Some(ticket.token);
            (ticket.addr, Some(ticket.fingerprint))
        } else {
            let address = value
                .get("address")
                .and_then(Value::as_str)
                .ok_or_else(|| "pairing needs a QR link or an address".to_owned())?;
            if let Some(text) = value.get("pin").and_then(Value::as_str) {
                let pin = text.trim().to_owned();
                if pin.len() != 6 || !pin.chars().all(|character| character.is_ascii_digit()) {
                    return Err("PIN must be 6 digits".to_owned());
                }
                options.pin = Some(pin);
            }
            if options.pin.is_none() {
                return Err("pairing needs a PIN or QR token".to_owned());
            }
            (
                PeerAddr::parse(address).map_err(|error| error.to_string())?,
                None,
            )
        };
        if let Some(text) = value.get("fingerprint").and_then(Value::as_str) {
            fingerprint = Some(parse_fingerprint(text).map_err(|error| error.to_string())?);
        }
        options.expected_fingerprint = fingerprint;
        options.trust = trust_lookup(Arc::clone(shared));
        options.confirm = sas_confirm(Arc::clone(shared));

        let mut view = PairingView::waiting("send");
        view.address = Some(addr.to_string());
        view.expires_at = Some(now_unix() + 300);
        shared.set_pairing(Some(view.clone()));

        let shared_task = Arc::clone(shared);
        let identity = shared.identity.clone();
        self.runtime.spawn(async move {
            match pair_connect_timeout(&addr, &identity, options).await {
                Ok(peer) => {
                    save_paired(&shared_task, &peer);
                    shared_task.pairing_update(|view| {
                        view.state = "success".to_owned();
                        view.sas = Some(format_sas(peer.sas));
                        view.peer_id = Some(bytes_hex(&peer.device_id));
                        view.peer_name = Some(peer.name.clone());
                        view.peer_fingerprint = Some(hex_fingerprint(peer.fingerprint));
                    });
                }
                Err(error) => {
                    shared_task.pairing_update(|view| {
                        view.state = "error".to_owned();
                        view.error = Some(error.to_string());
                    });
                }
            }
        });
        serde_json::to_value(view).map_err(|error| error.to_string())
    }

    fn pair_confirm(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let accepted = value
            .get("sas_ok")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let waiter = shared
            .sas_waiter
            .lock()
            .map_err(|_| "SAS state poisoned".to_owned())?
            .take();
        let Some(waiter) = waiter else {
            return Ok(json!({ "pending": false }));
        };
        let _ = waiter.send(accepted);
        shared.pairing_update(|view| {
            view.state = if accepted {
                "confirming".to_owned()
            } else {
                "rejected".to_owned()
            };
        });
        Ok(json!({ "pending": true }))
    }

    fn respond_offer(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let session = value
            .get("session")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing session".to_owned())?;
        let accepted = value
            .get("accept")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let waiter = shared
            .offer_waiters
            .lock()
            .map_err(|_| "offer state poisoned".to_owned())?
            .remove(session);
        let Some(waiter) = waiter else {
            return Err("offer is no longer waiting".to_owned());
        };
        shared.update(|live| live.offers.retain(|item| item.session_id != session));
        let _ = waiter.send(accepted);
        Ok(json!({ "accepted": accepted }))
    }

    fn send(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let paths: Vec<PathBuf> = value
            .get("paths")
            .and_then(Value::as_array)
            .ok_or_else(|| "send needs paths".to_owned())?
            .iter()
            .filter_map(Value::as_str)
            .map(PathBuf::from)
            .collect();
        if paths.is_empty() {
            return Err("send needs at least one path".to_owned());
        }
        let (addr, fingerprint, peer_id, peer_name) = self.resolve_target(shared, value)?;
        let resume_id = value
            .get("resume")
            .and_then(Value::as_str)
            .map(parse_session)
            .transpose()?;
        if resume_id.is_some() && paths.len() != 1 {
            return Err("resume needs exactly one path".to_owned());
        }

        let (total_bytes, total_files) = estimate_paths(&paths);
        let session_text = resume_id
            .map(|id| hex_session(&id))
            .unwrap_or_else(|| bytes_hex(&random_session().unwrap_or_default()));
        let view = TransferView {
            session_id: session_text.clone(),
            direction: "send".to_owned(),
            peer_id: bytes_hex(&peer_id),
            peer_name,
            state: "active".to_owned(),
            bytes_done: 0,
            bytes_total: total_bytes,
            files_done: 0,
            files_total: total_files,
            speed_bps: 0,
            eta_seconds: None,
            save_path: None,
            error: None,
            files: Vec::new(),
        };
        shared.upsert_transfer(view.clone());

        let mut record = TransferRecord::new(
            session_text.clone(),
            peer_id,
            TransferDirection::Send,
            now_unix(),
        );
        record.total_bytes = total_bytes;
        record.file_count = total_files;
        record.source_paths = Some(
            serde_json::to_string(
                &paths
                    .iter()
                    .map(|path| path.display().to_string())
                    .collect::<Vec<_>>(),
            )
            .map_err(|error| error.to_string())?,
        );
        shared.record(&record);

        let (command_tx, _) = broadcast::channel(16);
        shared
            .send_commands
            .lock()
            .map_err(|_| "send state poisoned".to_owned())?
            .insert(session_text.clone(), command_tx.clone());

        let shared_task = Arc::clone(shared);
        let identity = shared.identity.clone();
        let name = shared
            .settings
            .lock()
            .expect("settings")
            .device_name
            .clone();
        let streams = value
            .get("streams")
            .and_then(Value::as_u64)
            .and_then(|streams| usize::try_from(streams).ok());
        let single_path = paths.len() == 1;

        self.runtime.spawn(async move {
            let committed = Arc::new(AtomicU64::new(0));
            let bytes_target = total_bytes;
            let progress = Arc::new(AtomicU64::new(0));
            let mut done_files = 0_u64;
            let mut failures: Vec<String> = Vec::new();

            let monitor = {
                let shared = Arc::clone(&shared_task);
                let session_text = session_text.clone();
                let progress = Arc::clone(&progress);
                let committed = Arc::clone(&committed);
                tokio::spawn(async move {
                    let mut last = 0_u64;
                    let mut tick = Instant::now();
                    loop {
                        let bytes =
                            committed.load(Ordering::Relaxed) + progress.load(Ordering::Relaxed);
                        let speed = speed_of(&mut last, &mut tick, bytes);
                        shared.update_transfer(&session_text, |view| {
                            view.bytes_done = bytes;
                            view.speed_bps = speed;
                            view.eta_seconds = eta(bytes, bytes_target);
                        });
                        tokio::time::sleep(TICK).await;
                    }
                })
            };

            for (path_index, path) in paths.into_iter().enumerate() {
                let (path_tx, path_rx) = tokio::sync::mpsc::unbounded_channel();
                let mut commands = command_tx.subscribe();
                let forward = tokio::spawn(async move {
                    while let Ok(command) = commands.recv().await {
                        if path_tx.send(command).is_err() {
                            break;
                        }
                    }
                });

                let mut options = SendOptions::new(name.clone());
                options.expected_fingerprint = Some(fingerprint);
                options.progress = Some(Arc::clone(&progress));
                options.streams = streams;
                options.commands = Some(path_rx);
                if let Some(session) = resume_id {
                    options.resume = Some(session);
                } else if single_path {
                    // Keep the wire session and the UI/history session aligned
                    // when there is exactly one path. Multi-path sends reuse one
                    // UI transfer but need distinct wire sessions.
                    if let Ok(session) = parse_session(&session_text) {
                        options.session_id = Some(session);
                    }
                }
                let on_file_shared = Arc::clone(&shared_task);
                let on_file_session = session_text.clone();
                options.on_file = Some(Arc::new(move |event: sparkdrop_net::FileEvent| {
                    let file_id = ((path_index as u64) << 32) | u64::from(event.file_id);
                    let status = file_status_str(event.status);
                    on_file_shared.update_transfer(&on_file_session, |view| {
                        if let Some(existing) =
                            view.files.iter_mut().find(|file| file.file_id == file_id)
                        {
                            existing.size = event.size;
                            existing.status = status.to_owned();
                        } else {
                            if view.files.len() >= MAX_TRANSFER_FILES {
                                view.files.remove(0);
                            }
                            view.files.push(FileView {
                                file_id,
                                path: event.path,
                                size: event.size,
                                status: status.to_owned(),
                            });
                        }
                    });
                }));
                progress.store(0, Ordering::Relaxed);

                let result = send_path(&addr, &path, &identity, options).await;
                forward.abort();
                match result {
                    Ok(report) => {
                        committed.fetch_add(report.bytes + report.skipped_bytes, Ordering::Relaxed);
                        done_files += report.files + report.skipped_files;
                    }
                    Err(error) => failures.push(error.to_string()),
                }
                shared_task.update_transfer(&session_text, |view| {
                    view.bytes_done = committed.load(Ordering::Relaxed);
                    view.files_done = done_files;
                });
            }
            monitor.abort();

            let done_bytes = committed.load(Ordering::Relaxed);
            let state = if failures.is_empty() {
                "completed"
            } else {
                "failed"
            };
            let error = if failures.is_empty() {
                None
            } else {
                Some(failures.join("; "))
            };
            shared_task.update_transfer(&session_text, |view| {
                view.state = state.to_owned();
                view.bytes_done = if failures.is_empty() {
                    view.bytes_total.max(done_bytes)
                } else {
                    done_bytes
                };
                view.files_done = if failures.is_empty() {
                    view.files_total.max(done_files)
                } else {
                    done_files
                };
                view.speed_bps = 0;
                view.eta_seconds = None;
                view.error = error.clone();
            });
            let mut record = TransferRecord::new(
                session_text.clone(),
                peer_id,
                TransferDirection::Send,
                now_unix(),
            );
            record.state = state.to_owned();
            record.total_bytes = total_bytes;
            record.bytes_done = done_bytes;
            record.file_count = total_files;
            record.files_done = done_files;
            record.finished_at = Some(now_unix());
            record.error_code = error;
            shared_task.record(&record);
            if let Ok(mut commands) = shared_task.send_commands.lock() {
                commands.remove(&session_text);
            }
        });

        serde_json::to_value(view).map_err(|error| error.to_string())
    }

    fn resolve_target(
        &self,
        shared: &Arc<Shared>,
        value: &Value,
    ) -> Result<(PeerAddr, [u8; 32], [u8; 16], String), String> {
        let trusted = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .list()
            .unwrap_or_default();

        if let Some(address) = value.get("address").and_then(Value::as_str) {
            let addr = PeerAddr::parse(address).map_err(|error| error.to_string())?;
            let fingerprint = if let Some(text) = value.get("fingerprint").and_then(Value::as_str) {
                parse_fingerprint(text).map_err(|error| error.to_string())?
            } else if let Some(id) = value.get("peer").and_then(Value::as_str) {
                trusted
                    .iter()
                    .find(|item| bytes_hex(&item.device_id).starts_with(id))
                    .map(|item| item.fingerprint)
                    .ok_or_else(|| {
                        "unknown peer: pair it first or pass its fingerprint".to_owned()
                    })?
            } else {
                return Err("untrusted target: pair it first or pass its fingerprint".to_owned());
            };
            let peer_id = device_id_from_fp(fingerprint);
            let name = trusted
                .iter()
                .find(|item| item.device_id == peer_id)
                .map_or_else(|| addr.host.clone(), |item| item.name.clone());
            return Ok((addr, fingerprint, peer_id, name));
        }

        let peer = value
            .get("peer")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|peer| !peer.is_empty())
            .ok_or_else(|| "send needs a peer".to_owned())?;
        if let Some(record) = trusted
            .iter()
            .find(|item| bytes_hex(&item.device_id).starts_with(peer))
        {
            let address = {
                let live = shared.live.lock().map_err(|_| "live state".to_owned())?;
                let discovered = live
                    .peers
                    .iter()
                    .find(|item| item.id == bytes_hex(&record.device_id))
                    .ok_or_else(|| format!("peer {} is offline", record.name))?;
                discovered
                    .address
                    .clone()
                    .ok_or_else(|| format!("peer {} has no address", record.name))?
            };
            let addr = PeerAddr::parse(&address).map_err(|error| error.to_string())?;
            return Ok((
                addr,
                record.fingerprint,
                record.device_id,
                record.name.clone(),
            ));
        }

        // One-off transfer to a device that was discovered but never paired.
        // The receiver still shows its accept/reject prompt; here we only pin
        // the TLS connection to the fingerprint the device announced.
        let live = shared.live.lock().map_err(|_| "live state".to_owned())?;
        resolve_discovered_target(&live.peers, peer)
    }

    fn session(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let session = value
            .get("id")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing session id".to_owned())?;
        let action = value
            .get("action")
            .and_then(Value::as_str)
            .unwrap_or("pause");
        let command = match action {
            "pause" => SessionCommand::Pause,
            "resume" => SessionCommand::Resume,
            "cancel" => SessionCommand::Cancel,
            other => return Err(format!("unknown session action: {other}")),
        };
        let commands = shared
            .send_commands
            .lock()
            .map_err(|_| "send state poisoned".to_owned())?;
        let Some(sender) = commands.get(session) else {
            return Err("session is not running".to_owned());
        };
        sender
            .send(command)
            .map_err(|_| "session ended".to_owned())?;
        drop(commands);
        if command == SessionCommand::Pause {
            shared.update_transfer(session, |view| view.state = "paused".to_owned());
        } else if command == SessionCommand::Resume {
            shared.update_transfer(session, |view| view.state = "active".to_owned());
        } else {
            shared.update_transfer(session, |view| view.state = "cancelled".to_owned());
        }
        Ok(Value::Null)
    }

    fn trusted_list(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        let devices = store.list().map_err(|error| error.to_string())?;
        let values: Vec<Value> = devices
            .into_iter()
            .map(|device| {
                json!({
                    "id": bytes_hex(&device.device_id),
                    "name": device.name,
                    "platform": device.platform,
                    "fingerprint": hex_fingerprint(device.fingerprint),
                    "paired_at": device.paired_at,
                    "last_seen": device.last_seen,
                    "auto_accept": device.auto_accept,
                })
            })
            .collect();
        Ok(Value::Array(values))
    }

    fn trusted_remove(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let id = value
            .get("id")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing device id".to_owned())?;
        let id = parse_device_id(id)?;
        let removed = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .remove(id)
            .map_err(|error| error.to_string())?;
        refresh_from_discovery(shared, &[]);
        Ok(json!({ "removed": removed }))
    }

    fn trusted_auto(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let id = value
            .get("id")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing device id".to_owned())?;
        let id = parse_device_id(id)?;
        let enabled = value
            .get("enabled")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let changed = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .set_auto_accept(id, enabled)
            .map_err(|error| error.to_string())?;
        Ok(json!({ "changed": changed }))
    }

    fn settings_json(&self, shared: &Arc<Shared>) -> Value {
        let settings = shared.settings.lock().expect("settings");
        let actual_port = shared
            .live
            .lock()
            .map(|live| live.actual_port)
            .unwrap_or(settings.port);
        json!({
            "device_name": &settings.device_name,
            "port": actual_port,
            "receive_dir": settings.receive_dir.display().to_string(),
            "auto_accept": settings.auto_accept,
            "max_threads": settings.max_threads,
            "conflict": conflict_str(settings.conflict),
            "identity": settings.identity_path.display().to_string(),
            "store": settings.store_path.display().to_string(),
        })
    }

    fn settings_set(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let mut settings = shared
            .settings
            .lock()
            .map_err(|_| "settings poisoned".to_owned())?;
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;

        if let Some(name) = value.get("device_name").and_then(Value::as_str) {
            let name: String = name
                .chars()
                .filter(|character| !character.is_control())
                .take(64)
                .collect();
            if name.trim().is_empty() {
                return Err("device name cannot be empty".to_owned());
            }
            settings.device_name = name.clone();
            store
                .set_setting("device_name", &name)
                .map_err(|error| error.to_string())?;
        }
        if let Some(dir) = value.get("receive_dir").and_then(Value::as_str) {
            std::fs::create_dir_all(dir).map_err(|error| format!("receive dir: {error}"))?;
            settings.receive_dir = PathBuf::from(dir);
            store
                .set_setting("receive_dir", dir)
                .map_err(|error| error.to_string())?;
        }
        if let Some(auto) = value.get("auto_accept").and_then(Value::as_bool) {
            settings.auto_accept = auto;
            store
                .set_setting("auto_accept", if auto { "true" } else { "false" })
                .map_err(|error| error.to_string())?;
        }
        if let Some(threads) = value.get("max_threads").and_then(Value::as_u64) {
            settings.max_threads = usize::try_from(threads).unwrap_or(0);
            store
                .set_setting("max_threads", &threads.to_string())
                .map_err(|error| error.to_string())?;
        }
        if let Some(port) = value.get("port").and_then(Value::as_u64) {
            let port = u16::try_from(port)
                .map_err(|_| "port must be between 1024 and 65535".to_owned())?;
            if port < 1024 {
                return Err("port must be between 1024 and 65535".to_owned());
            }
            settings.port = port;
            store
                .set_setting("port", &port.to_string())
                .map_err(|error| error.to_string())?;
        }
        if let Some(conflict) = value.get("conflict").and_then(Value::as_str) {
            settings.conflict = conflict_from_str(conflict);
            store
                .set_setting("conflict", conflict_str(settings.conflict))
                .map_err(|error| error.to_string())?;
        }
        drop(settings);
        drop(store);
        Ok(self.settings_json(shared))
    }

    fn export_logs(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let snapshot = snapshot_value(shared)?;
        let logs = shared
            .settings
            .lock()
            .map_err(|_| "settings poisoned".to_owned())?
            .store_path
            .parent()
            .map(|parent| parent.join("logs"))
            .unwrap_or_else(|| PathBuf::from("logs"));
        std::fs::create_dir_all(&logs).map_err(|error| format!("logs dir: {error}"))?;
        let path = logs.join(format!("sparkdrop-diagnostics-{}.json", now_unix()));
        let body = serde_json::to_string_pretty(&snapshot)
            .map_err(|error| format!("serialize diagnostics: {error}"))?;
        std::fs::write(&path, body).map_err(|error| format!("write diagnostics: {error}"))?;
        Ok(json!({ "path": path.display().to_string() }))
    }

    fn net_test(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let (addr, fingerprint, peer_id, peer_name) = self.resolve_target(shared, value)?;
        let bytes = value
            .get("bytes")
            .and_then(Value::as_u64)
            .unwrap_or(DEFAULT_PROBE_BYTES)
            .clamp(1, MAX_PROBE_BYTES);
        let peer_id = bytes_hex(&peer_id);
        shared.update(|live| {
            live.probe = Some(ProbeView {
                state: "running".to_owned(),
                peer_id: peer_id.clone(),
                peer_name: peer_name.clone(),
                bytes,
                elapsed_ms: 0,
                bytes_per_second: 0,
                error: None,
            });
        });
        let shared_task = Arc::clone(shared);
        let identity = shared.identity.clone();
        self.runtime.spawn(async move {
            let report = probe_throughput(&addr, &identity, Some(fingerprint), bytes).await;
            shared_task.update(|live| {
                live.probe = Some(match report {
                    Ok(report) => ProbeView {
                        state: "done".to_owned(),
                        peer_id,
                        peer_name,
                        bytes: report.bytes,
                        elapsed_ms: u64::try_from(report.elapsed.as_millis()).unwrap_or(u64::MAX),
                        bytes_per_second: report.bytes_per_second(),
                        error: None,
                    },
                    Err(error) => ProbeView {
                        state: "failed".to_owned(),
                        peer_id,
                        peer_name,
                        bytes,
                        elapsed_ms: 0,
                        bytes_per_second: 0,
                        error: Some(error.to_string()),
                    },
                });
            });
        });
        Ok(json!({ "started": true, "bytes": bytes }))
    }

    fn history(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let live_sessions: Vec<String> = shared
            .live
            .lock()
            .map_err(|_| "live state".to_owned())?
            .transfers
            .iter()
            .filter(|view| view.state == "active" || view.state == "paused")
            .map(|view| view.session_id.clone())
            .collect();
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        let records = store
            .list_transfers(100)
            .map_err(|error| error.to_string())?;
        let trusted = store.list().unwrap_or_default();
        let values: Vec<Value> = records
            .into_iter()
            .map(|record| {
                let peer_name = trusted
                    .iter()
                    .find(|device| device.device_id == record.peer_id)
                    .map_or_else(|| bytes_hex(&record.peer_id), |device| device.name.clone());
                let active = live_sessions.contains(&record.session_id);
                json!({
                    "session_id": record.session_id,
                    "peer_id": bytes_hex(&record.peer_id),
                    "peer_name": peer_name,
                    "direction": record.direction.as_str(),
                    "state": record.state,
                    "active": active,
                    "total_bytes": record.total_bytes,
                    "bytes_done": record.bytes_done,
                    "file_count": record.file_count,
                    "files_done": record.files_done,
                    "save_path": record.save_path,
                    "source_paths": record
                        .source_paths
                        .as_deref()
                        .and_then(|text| serde_json::from_str::<Vec<String>>(text).ok())
                        .unwrap_or_default(),
                    "started_at": record.started_at,
                    "finished_at": record.finished_at,
                    "error": record.error_code,
                })
            })
            .collect();
        Ok(Value::Array(values))
    }
}

fn snapshot_value(shared: &Arc<Shared>) -> Result<Value, String> {
    let live = shared.live.lock().map_err(|_| "live state".to_owned())?;
    let settings = shared.settings.lock().expect("settings");
    let fingerprint = hex_fingerprint(shared.identity.fingerprint());
    let device_id = bytes_hex(&shared.identity.device_id());
    Ok(json!({
        "running": shared.running.load(Ordering::Relaxed),
        "status": {
            "device_id": device_id,
            "fingerprint": fingerprint,
            "name": settings.device_name,
            "platform": platform_str(platform_from_os()),
            "port": live.actual_port,
            "receive_dir": settings.receive_dir.display().to_string(),
            "auto_accept": settings.auto_accept,
            "max_threads": settings.max_threads,
            "conflict": conflict_str(settings.conflict),
            "started_at": live.started_at,
            "interfaces": local_addresses()
                .into_iter()
                .filter(|addr| !addr.is_loopback())
                .map(|addr| addr.to_string())
                .collect::<Vec<_>>(),
        },
        "peers": &live.peers,
        "transfers": &live.transfers,
        "offers": &live.offers,
        "pairing": &live.pairing,
        "probe": &live.probe,
        "warnings": &live.warnings,
    }))
}

fn trust_lookup(shared: Arc<Shared>) -> TrustLookup {
    Arc::new(move |device_id, fingerprint| {
        let Ok(store) = shared.store.lock() else {
            return PairTrust::New;
        };
        match store.check(device_id, fingerprint) {
            Ok(TrustVerdict::Trusted) => PairTrust::Known,
            Ok(TrustVerdict::Changed { stored }) => PairTrust::Changed { stored },
            _ => PairTrust::New,
        }
    })
}

/// Whether the sender certificate is already in the trust store.
fn peer_is_trusted(shared: &Arc<Shared>, fingerprint: [u8; 32]) -> bool {
    let Ok(store) = shared.store.lock() else {
        return false;
    };
    matches!(
        store.check(device_id_from_fp(fingerprint), fingerprint),
        Ok(TrustVerdict::Trusted)
    )
}

/// Best available display name for a sender, used in the offer prompt.
fn peer_display_name(shared: &Arc<Shared>, fingerprint: [u8; 32]) -> String {
    let device_id = device_id_from_fp(fingerprint);
    if let Ok(store) = shared.store.lock() {
        if let Ok(Some(device)) = store.get(device_id) {
            return device.name;
        }
    }
    let id = bytes_hex(&device_id);
    if let Ok(live) = shared.live.lock() {
        if let Some(peer) = live.peers.iter().find(|peer| peer.id == id) {
            return peer.name.clone();
        }
    }
    "incoming".to_owned()
}

fn sas_confirm(shared: Arc<Shared>) -> sparkdrop_net::SasConfirm {
    Arc::new(move |code| {
        let (sender, receiver) = std_mpsc::channel();
        match shared.sas_waiter.lock() {
            Ok(mut slot) => {
                if slot.is_some() {
                    // Only one prompt can be active; reject the newer request.
                    return false;
                }
                *slot = Some(sender);
            }
            Err(_) => return false,
        }
        shared.pairing_update(|view| {
            view.state = "sas".to_owned();
            view.sas = Some(format_sas(code));
        });
        let accepted = receiver.recv_timeout(UI_TIMEOUT).unwrap_or(false);
        if let Ok(mut slot) = shared.sas_waiter.lock() {
            slot.take();
        }
        accepted
    })
}

fn save_paired(shared: &Arc<Shared>, peer: &sparkdrop_net::PairedPeer) {
    let Ok(store) = shared.store.lock() else {
        return;
    };
    let now = now_unix();
    let mut device = TrustedDevice::new(
        peer.device_id,
        peer.name.clone(),
        platform_str(peer.platform),
        peer.fingerprint,
        now,
    );
    if let Ok(Some(existing)) = store.get(peer.device_id) {
        device.paired_at = existing.paired_at;
        device.auto_accept = existing.auto_accept;
    }
    device.last_seen = Some(now);
    if let Err(error) = store.upsert(&device) {
        shared.push_warning(format!("trust store: {error}"));
    }
    drop(store);
    shared.update(|live| {
        if let Some(view) = live
            .peers
            .iter_mut()
            .find(|item| item.id == bytes_hex(&peer.device_id))
        {
            view.trusted = true;
        }
    });
}

fn spawn_discovery(shared: Arc<Shared>, identity: Identity) {
    let name = shared
        .settings
        .lock()
        .expect("settings")
        .device_name
        .clone();
    let port = shared.live.lock().expect("live").actual_port;
    std::thread::Builder::new()
        .name("sparkdrop-discovery".to_owned())
        .spawn(move || {
            let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            else {
                return;
            };
            runtime.block_on(async move {
                let announcement = Announcement::new(&identity, name, platform_from_os(), port);
                let mut session = DiscoverySession::start(Some(announcement)).await;
                loop {
                    if !shared.running.load(Ordering::Relaxed) {
                        break;
                    }
                    session.poll();
                    let peers = session.peers();
                    refresh_from_discovery(&shared, &peers);
                    tokio::time::sleep(Duration::from_secs(1)).await;
                }
            });
        })
        .ok();
}

fn refresh_from_discovery(shared: &Shared, discovered: &[DiscoveredPeer]) {
    let trusted = shared
        .store
        .lock()
        .map(|store| store.list().unwrap_or_default())
        .unwrap_or_default();
    let now = now_unix();
    let mut peers: Vec<PeerView> = discovered
        .iter()
        .map(|peer| {
            let record = trusted.iter().find(|item| item.device_id == peer.device_id);
            PeerView {
                id: bytes_hex(&peer.device_id),
                name: record.map_or_else(|| peer.name.clone(), |item| item.name.clone()),
                platform: platform_str(
                    record.map_or(peer.platform, |item| platform_from_str(&item.platform)),
                ),
                address: peer.addr().map(|addr| addr.to_string()),
                fingerprint: peer
                    .fingerprint
                    .map(hex_fingerprint)
                    .or_else(|| record.map(|item| hex_fingerprint(item.fingerprint))),
                trusted: record.is_some(),
                online: true,
                last_seen: Some(now),
                source: source_str(peer.sources),
            }
        })
        .collect();
    for record in trusted {
        if peers
            .iter()
            .any(|peer| peer.id == bytes_hex(&record.device_id))
        {
            continue;
        }
        peers.push(PeerView {
            id: bytes_hex(&record.device_id),
            name: record.name,
            platform: record.platform,
            address: None,
            fingerprint: Some(hex_fingerprint(record.fingerprint)),
            trusted: true,
            online: false,
            last_seen: record.last_seen,
            source: "trusted".to_owned(),
        });
    }
    peers.sort_by(|left, right| {
        right
            .online
            .cmp(&left.online)
            .then(right.trusted.cmp(&left.trusted))
            .then(left.name.to_lowercase().cmp(&right.name.to_lowercase()))
    });
    shared.update(|live| live.peers = peers);
}

fn source_str(source: DiscoverySource) -> String {
    let mut parts = Vec::new();
    if source.contains(DiscoverySource::MULTICAST) {
        parts.push("udp");
    }
    if source.contains(DiscoverySource::MDNS) {
        parts.push("mdns");
    }
    if source.contains(DiscoverySource::MANUAL) {
        parts.push("manual");
    }
    if parts.is_empty() {
        "unknown".to_owned()
    } else {
        parts.join("+")
    }
}

async fn receive_loop(shared: Arc<Shared>, listener: TcpListener) {
    // One limiter for the process: `receive_once` returns after every session,
    // so a per-call limiter would reset and never throttle anyone.
    let limiter = Arc::new(ConnectionLimiter::new());
    while shared.running.load(Ordering::Relaxed) {
        let (settings, identity) = {
            let settings = shared.settings.lock().expect("settings").clone();
            (settings, shared.identity.clone())
        };
        let progress = Arc::new(AtomicU64::new(0));
        // The UI transfer is keyed by the session in the offer. Both confirm
        // paths record it here so per-file events can find the view.
        let current_session: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
        let confirm: ConfirmFn = {
            let shared = Arc::clone(&shared);
            let progress = Arc::clone(&progress);
            let slot = Arc::clone(&current_session);
            Box::new(move |offer, fingerprint| {
                if let Ok(mut slot) = slot.lock() {
                    *slot = Some(hex_session(&offer.session_id));
                }
                confirm_offer(&shared, offer, Arc::clone(&progress), fingerprint)
            })
        };
        let auto_confirm: ConfirmFn = {
            let shared = Arc::clone(&shared);
            let progress = Arc::clone(&progress);
            let slot = Arc::clone(&current_session);
            Box::new(move |offer, fingerprint| {
                if let Ok(mut slot) = slot.lock() {
                    *slot = Some(hex_session(&offer.session_id));
                }
                // Auto-accept is a trust-store privilege. A discovered but
                // unpaired sender still gets the normal accept prompt.
                if peer_is_trusted(&shared, fingerprint) {
                    begin_receive(&shared, offer, Arc::clone(&progress));
                    true
                } else {
                    confirm_offer(&shared, offer, Arc::clone(&progress), fingerprint)
                }
            })
        };

        let mut options =
            ReceiveOptions::auto_accept(&settings.device_name, settings.receive_dir.clone());
        options.conflict = settings.conflict;
        options.max_bytes = settings.max_bytes;
        options.progress = Some(progress);
        options.limiter = Some(Arc::clone(&limiter));
        options.on_file = Some({
            let shared = Arc::clone(&shared);
            let slot = Arc::clone(&current_session);
            Arc::new(move |event: FileEvent| {
                let session = slot.lock().ok().and_then(|slot| slot.clone());
                let Some(session) = session else {
                    return;
                };
                let status = file_status_str(event.status).to_owned();
                let file_id = u64::from(event.file_id);
                shared.update_transfer(&session, |view| {
                    if let Some(existing) =
                        view.files.iter_mut().find(|file| file.file_id == file_id)
                    {
                        existing.size = event.size;
                        existing.status = status.clone();
                    } else {
                        // The UI only renders a short tail of the file list.
                        // Keeping every entry would make this scan quadratic
                        // and serialize hundreds of thousands of objects on
                        // each state poll.
                        if view.files.len() >= MAX_TRANSFER_FILES {
                            view.files.remove(0);
                        }
                        view.files.push(FileView {
                            file_id,
                            path: event.path,
                            size: event.size,
                            status,
                        });
                    }
                });
            })
        });
        options.confirm = if settings.auto_accept {
            auto_confirm
        } else {
            confirm
        };

        let result = receive_once(&listener, &identity, options).await;
        if let Ok(mut slot) = current_session.lock() {
            *slot = None;
        }
        match result {
            Ok(report) => {
                let session = hex_session(&report.session_id);
                let peer_id = bytes_hex(&device_id_from_fp(report.peer_fingerprint));
                let peer_name = shared
                    .store
                    .lock()
                    .ok()
                    .and_then(|store| store.get(device_id_from_fp(report.peer_fingerprint)).ok())
                    .flatten()
                    .map_or_else(|| "incoming".to_owned(), |device| device.name);
                shared.update_transfer(&session, |view| {
                    view.state = "completed".to_owned();
                    view.bytes_done = view.bytes_total.max(report.bytes);
                    view.files_done = view.files_total.max(report.files);
                    view.speed_bps = 0;
                    view.eta_seconds = None;
                    view.save_path = Some(report.path.display().to_string());
                    view.peer_id = peer_id.clone();
                    view.peer_name = peer_name.clone();
                });
                let mut record = TransferRecord::new(
                    session,
                    device_id_from_fp(report.peer_fingerprint),
                    TransferDirection::Receive,
                    now_unix(),
                );
                record.state = "completed".to_owned();
                record.total_bytes = report.bytes;
                record.bytes_done = report.bytes;
                record.file_count = report.files;
                record.files_done = report.files;
                record.save_path = Some(report.path.display().to_string());
                record.finished_at = Some(now_unix());
                shared.record(&record);
            }
            Err(error) => {
                // Declined offers, probe teardown and peer-initiated cancels
                // are normal control flow, not diagnostics worth surfacing.
                let expected = matches!(
                    &error,
                    NetError::Rejected {
                        code: ErrorCode::CANCELLED | ErrorCode::REJECTED,
                        ..
                    } | NetError::Peer {
                        code: ErrorCode::CANCELLED,
                        ..
                    }
                );
                if !expected {
                    shared.push_warning(format!("receive: {error}"));
                }
            }
        }
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
}

fn confirm_offer(
    shared: &Arc<Shared>,
    offer: &Offer,
    progress: Progress,
    fingerprint: [u8; 32],
) -> bool {
    let session = hex_session(&offer.session_id);
    let view = OfferView {
        session_id: session.clone(),
        name: offer.session_name.clone(),
        peer_name: peer_display_name(shared, fingerprint),
        bytes: offer.estimated_bytes,
        items: offer.estimated_items,
        scanning: offer.scanning,
    };
    let (sender, receiver) = std_mpsc::channel();
    if let Ok(mut waiters) = shared.offer_waiters.lock() {
        waiters.insert(session.clone(), sender);
    }
    shared.update(|live| live.offers.push(view.clone()));
    let accepted = receiver.recv_timeout(UI_TIMEOUT).unwrap_or(false);
    shared.update(|live| live.offers.retain(|item| item.session_id != session));
    if !accepted {
        return false;
    }
    begin_receive(shared, offer, progress);
    true
}

/// Create the live transfer view and progress monitor for an accepted offer.
fn begin_receive(shared: &Arc<Shared>, offer: &Offer, progress: Progress) {
    let session = hex_session(&offer.session_id);
    shared.upsert_transfer(TransferView {
        session_id: session.clone(),
        direction: "receive".to_owned(),
        peer_id: String::new(),
        peer_name: "incoming".to_owned(),
        state: "active".to_owned(),
        bytes_done: 0,
        bytes_total: offer.estimated_bytes,
        files_done: 0,
        files_total: offer.estimated_items,
        speed_bps: 0,
        eta_seconds: None,
        save_path: None,
        error: None,
        files: Vec::new(),
    });

    let target = offer.estimated_bytes;
    let shared_for_monitor = Arc::clone(shared);
    let session_for_monitor = session;
    tokio::spawn(async move {
        let mut last = 0_u64;
        let mut tick = Instant::now();
        loop {
            let done = progress.load(Ordering::Relaxed);
            let speed = speed_of(&mut last, &mut tick, done);
            let mut finished = false;
            shared_for_monitor.update_transfer(&session_for_monitor, |view| {
                view.bytes_done = done;
                view.speed_bps = speed;
                view.eta_seconds = eta(done, target);
                finished = view.state != "active";
            });
            if finished {
                break;
            }
            tokio::time::sleep(TICK).await;
        }
    });
}

fn estimate_paths(paths: &[PathBuf]) -> (u64, u64) {
    let mut bytes = 0_u64;
    let mut files = 0_u64;
    for path in paths {
        estimate_path(path, &mut bytes, &mut files);
    }
    (bytes, files)
}

fn estimate_path(path: &Path, bytes: &mut u64, files: &mut u64) {
    let Ok(metadata) = std::fs::symlink_metadata(path) else {
        return;
    };
    if metadata.is_file() {
        *bytes = bytes.saturating_add(metadata.len());
        *files = files.saturating_add(1);
        return;
    }
    if !metadata.is_dir() {
        return;
    }
    let Ok(entries) = std::fs::read_dir(path) else {
        return;
    };
    for entry in entries.flatten() {
        estimate_path(&entry.path(), bytes, files);
    }
}

fn speed_of(last_bytes: &mut u64, last_tick: &mut Instant, done: u64) -> u64 {
    let elapsed = last_tick.elapsed();
    if elapsed < Duration::from_millis(200) {
        return 0;
    }
    let delta = done.saturating_sub(*last_bytes);
    *last_bytes = done;
    *last_tick = Instant::now();
    (delta as f64 / elapsed.as_secs_f64()) as u64
}

fn eta(done: u64, total: u64) -> Option<u64> {
    if total == 0 || done >= total {
        return None;
    }
    // The monitor refreshes twice a second; the estimate smooths that out.
    Some((total - done) / 4_000_000)
}

fn platform_from_os() -> Platform {
    match std::env::consts::OS {
        "windows" => Platform::Windows,
        "macos" => Platform::Macos,
        "android" => Platform::Android,
        "ios" => Platform::Ios,
        _ => Platform::Unknown,
    }
}

fn file_status_str(status: FileStatus) -> &'static str {
    match status {
        FileStatus::Pending => "pending",
        FileStatus::Completed => "completed",
        FileStatus::Skipped => "skipped",
    }
}

fn platform_str(platform: Platform) -> String {
    match platform {
        Platform::Windows => "windows",
        Platform::Macos => "macos",
        Platform::Android => "android",
        Platform::Ios => "ios",
        Platform::Unknown => "unknown",
    }
    .to_owned()
}

fn platform_from_str(value: &str) -> Platform {
    match value {
        "windows" => Platform::Windows,
        "macos" => Platform::Macos,
        "android" => Platform::Android,
        "ios" => Platform::Ios,
        _ => Platform::Unknown,
    }
}

fn conflict_from_str(value: &str) -> ConflictPolicy {
    match value {
        "ask" => ConflictPolicy::Ask,
        "overwrite" => ConflictPolicy::Overwrite,
        "skip" => ConflictPolicy::Skip,
        "skip_identical" | "skip-identical" => ConflictPolicy::SkipIdentical,
        _ => ConflictPolicy::Rename,
    }
}

fn conflict_str(policy: ConflictPolicy) -> &'static str {
    match policy {
        ConflictPolicy::Ask => "ask",
        ConflictPolicy::Rename => "rename",
        ConflictPolicy::Overwrite => "overwrite",
        ConflictPolicy::Skip => "skip",
        ConflictPolicy::SkipIdentical => "skip_identical",
    }
}

fn bytes_hex(bytes: &[u8]) -> String {
    let mut text = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write;
        let _ = write!(text, "{byte:02x}");
    }
    text
}

fn parse_device_id(input: &str) -> Result<[u8; 16], String> {
    let cleaned: String = input
        .chars()
        .filter(|character| character.is_ascii_hexdigit())
        .collect();
    if cleaned.len() != 32 {
        return Err("device id must be 32 hex characters".to_owned());
    }
    let mut bytes = [0_u8; 16];
    for (index, chunk) in cleaned.as_bytes().chunks_exact(2).enumerate() {
        let text = std::str::from_utf8(chunk).map_err(|_| "invalid device id".to_owned())?;
        bytes[index] = u8::from_str_radix(text, 16).map_err(|_| "invalid device id".to_owned())?;
    }
    Ok(bytes)
}

fn device_id_from_fp(fingerprint: [u8; 32]) -> [u8; 16] {
    let mut id = [0_u8; 16];
    id.copy_from_slice(&fingerprint[..16]);
    id
}

/// Resolve a one-off send target from the discovery table.
///
/// Discovery records are not trusted identities, but they are enough to pin
/// the TLS handshake to the certificate the device announced. The receiver
/// remains authoritative: it shows the offer dialog before any file is read.
fn resolve_discovered_target(
    peers: &[PeerView],
    peer: &str,
) -> Result<(PeerAddr, [u8; 32], [u8; 16], String), String> {
    let discovered = peers
        .iter()
        .find(|item| item.online && item.id.starts_with(peer))
        .ok_or_else(|| format!("peer {peer} is not trusted and is not on the network"))?;
    let fingerprint = discovered
        .fingerprint
        .as_deref()
        .ok_or_else(|| {
            format!(
                "peer {} did not announce a fingerprint; pair it first",
                discovered.name
            )
        })
        .and_then(|text| parse_fingerprint(text).map_err(|error| error.to_string()))?;
    let peer_id = device_id_from_fp(fingerprint);
    if bytes_hex(&peer_id) != discovered.id {
        return Err(format!(
            "peer {} announced a fingerprint that does not match its device id",
            discovered.name
        ));
    }
    let address = discovered
        .address
        .as_deref()
        .ok_or_else(|| format!("peer {} has no address", discovered.name))?;
    let addr = PeerAddr::parse(address).map_err(|error| error.to_string())?;
    Ok((addr, fingerprint, peer_id, discovered.name.clone()))
}

fn reachable_host() -> String {
    sparkdrop_net::local_addresses()
        .into_iter()
        .find(|addr| !addr.is_loopback() && matches!(addr, IpAddr::V4(_)))
        .unwrap_or(IpAddr::V4(Ipv4Addr::LOCALHOST))
        .to_string()
}

fn default_device_name() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .unwrap_or_else(|_| "SparkDrop".to_owned())
}

fn default_identity_path() -> PathBuf {
    let root = std::env::var_os("APPDATA")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("XDG_DATA_HOME").map(PathBuf::from))
        .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/share")))
        .unwrap_or_else(|| PathBuf::from("."));
    root.join("SparkDrop").join("identity.bin")
}

fn default_store_path(identity_path: &Path) -> PathBuf {
    identity_path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .map_or_else(
            || PathBuf::from("sparkdrop.sqlite3"),
            |parent| parent.join("sparkdrop.sqlite3"),
        )
}

fn default_receive_dir() -> PathBuf {
    std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(PathBuf::from))
        .map_or_else(
            || PathBuf::from("."),
            |home| home.join("Downloads").join("SparkDrop"),
        )
}

/// Protocol version exposed to the shell for compatibility messaging.
#[must_use]
pub fn protocol_version() -> u16 {
    PROTOCOL_VERSION
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn start_poll_and_stop_keep_the_node_handle() {
        let dir = tempfile::tempdir().expect("tempdir");
        let service = NodeService::new().expect("runtime");
        let start = json!({
            "cmd": "start",
            "config": {
                "identity": dir.path().join("identity.bin"),
                "store": dir.path().join("sparkdrop.sqlite3"),
                "receive_dir": dir.path().join("received"),
                "name": "test-node",
                "port": 0,
            }
        });
        let reply: Value =
            serde_json::from_str(&service.call(&start.to_string())).expect("start json");
        assert_eq!(reply["ok"], true, "{reply}");
        assert_eq!(reply["data"]["running"], true);
        let port = reply["data"]["status"]["port"]
            .as_u64()
            .expect("ephemeral port");
        assert!(port > 0);

        let poll: Value =
            serde_json::from_str(&service.call(r#"{"cmd":"poll"}"#)).expect("poll json");
        assert_eq!(poll["ok"], true, "{poll}");
        assert_eq!(poll["data"]["status"]["name"], "test-node");
        assert_eq!(poll["data"]["status"]["port"], port);

        let stop: Value =
            serde_json::from_str(&service.call(r#"{"cmd":"stop"}"#)).expect("stop json");
        assert_eq!(stop["ok"], true, "{stop}");
        assert_eq!(stop["data"]["running"], false);
    }

    #[test]
    fn discovered_peer_is_usable_for_a_one_off_send() {
        let fingerprint = [0xAB_u8; 32];
        let id = bytes_hex(&device_id_from_fp(fingerprint));
        let peers = vec![PeerView {
            id: id.clone(),
            name: "laptop".to_owned(),
            platform: "windows".to_owned(),
            address: Some("192.168.1.9:47200".to_owned()),
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted: false,
            online: true,
            last_seen: Some(now_unix()),
            source: "udp".to_owned(),
        }];

        let (addr, resolved, peer_id, name) =
            resolve_discovered_target(&peers, &id[..8]).expect("one-off target");
        assert_eq!(addr.host, "192.168.1.9");
        assert_eq!(addr.port, 47_200);
        assert_eq!(resolved, fingerprint);
        assert_eq!(peer_id, device_id_from_fp(fingerprint));
        assert_eq!(name, "laptop");
    }

    #[test]
    fn one_off_send_requires_an_online_peer_with_fingerprint() {
        let fingerprint = [0xCD_u8; 32];
        let id = bytes_hex(&device_id_from_fp(fingerprint));
        let mut peer = PeerView {
            id: id.clone(),
            name: "phone".to_owned(),
            platform: "android".to_owned(),
            address: Some("192.168.1.8:47200".to_owned()),
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted: false,
            online: true,
            last_seen: Some(now_unix()),
            source: "mdns".to_owned(),
        };

        peer.online = false;
        assert!(resolve_discovered_target(&[peer.clone()], &id[..8]).is_err());

        peer.online = true;
        peer.fingerprint = None;
        assert!(resolve_discovered_target(&[peer.clone()], &id[..8]).is_err());

        peer.fingerprint = Some("00".repeat(32));
        assert!(resolve_discovered_target(&[peer], &id[..8]).is_err());
    }
}
