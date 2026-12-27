//! Long-running SparkDrop node: discovery, trust, pairing and transfers.
//!
//! The FFI bridge and future platform shells share this service. Commands and
//! snapshots use JSON so the Dart layer can evolve independently from the
//! bridge plumbing; the wire protocol stays typed in `sparkdrop-proto`.
//!
//! Every command is handled on the caller thread and long-running work moves to
//! the Tokio runtime owned by [`NodeService`]. `poll` returns a complete
//! snapshot, so a UI that misses a tick still converges.

mod log;
mod routes;
mod speed;

use std::{
    collections::{HashMap, HashSet},
    net::{IpAddr, Ipv4Addr},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
        mpsc as std_mpsc,
    },
    time::{Duration, Instant, UNIX_EPOCH},
};

use routes::{MAX_PROBE_ROUTES, PROBE_BUDGET, PROBE_BYTES, RouteBook};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sparkdrop_net::{
    AcceptSessionFn, AcceptedSession, Announcement, ChatCallback, ConnectionLimiter,
    DEFAULT_MAX_BYTES, DEFAULT_MAX_ITEMS, DEFAULT_PORT, DEFAULT_PROBE_BYTES, DiscoveredPeer,
    DiscoverySession, DiscoverySource, Identity, InboundOptions, InboundOutcome, InboundOutcomeFn,
    LinkKind, LocalLink, MAX_PROBE_BYTES, NetError, PairClientOptions, PairServerOptions,
    PairTrust, PairingTicket, PeerAddr, Progress, RouteCandidate, RouteSet, SCORE_PROBE_TIMEOUT,
    SendOptions, SessionCommand, TrustLookup, format_sas, hex_fingerprint, hex_session,
    local_addresses, local_links, pair_connect_timeout, pair_listen_timeout, parse_fingerprint,
    parse_session, probe_route_with_timeout, probe_timeout_for, random_pairing_secret,
    random_session, send_chat, send_path, serve_incoming, verify_peer_identity,
};
use sparkdrop_net::{FileEvent, FileStatus, diag_error, diag_info, diag_warn};
use sparkdrop_proto::{
    ChatAttachment, ChatMessage, ConflictPolicy, ErrorCode, Offer, PROTOCOL_VERSION, Platform,
};
use sparkdrop_store::{
    ChatAttachmentRecord, ChatDirection, ChatRecord, StoredAddress, TransferDirection,
    TransferRecord, TrustStore, TrustVerdict, TrustedDevice, now_unix,
};
use speed::SpeedMeter;
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
    sync::{broadcast, mpsc as tokio_mpsc},
};

/// How long the UI has to answer an incoming offer or SAS prompt.
const UI_TIMEOUT: Duration = Duration::from_secs(120);
/// Snapshot cadence while a transfer is running.
const TICK: Duration = Duration::from_millis(500);
/// Local network self-test payload. Large enough to hide socket start-up on a
/// gigabit link, small enough that a slow machine finishes in a few seconds.
const DEFAULT_BENCH_BYTES: u64 = 64 * 1024 * 1024;
const MAX_BENCH_BYTES: u64 = 512 * 1024 * 1024;
/// A self-test must never leave the UI spinning forever.
const BENCH_TIMEOUT: Duration = Duration::from_secs(30);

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
    /// Ignore the persisted `receive_dir` setting and always use the folder
    /// supplied by the shell. Android passes the currently reachable visible
    /// path (or staging fallback) on every launch.
    #[serde(default)]
    pub force_receive_dir: bool,
    #[serde(default)]
    pub identity: Option<String>,
    #[serde(default)]
    pub store: Option<String>,
    #[serde(default)]
    pub auto_accept: Option<bool>,
    #[serde(default)]
    pub max_threads: Option<usize>,
    #[serde(default)]
    pub transfer_profile: Option<String>,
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
    transfer_profile: String,
    conflict: ConflictPolicy,
    max_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
struct PeerAddressView {
    host: String,
    port: u16,
    kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    interface: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    rtt_ms: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    mbps: Option<f64>,
    source: String,
    /// Composite route score (0–100). Cold-start routes use the link prior.
    score: f64,
    /// At least one successful measurement exists.
    measured: bool,
    recommended: bool,
    fastest: bool,
    most_stable: bool,
    /// Recently failed; kept as a last-resort path.
    cooling: bool,
    pinned: bool,
    /// `unreachable` or `slower` when the UI should explain the path.
    #[serde(skip_serializing_if = "Option::is_none")]
    note: Option<String>,
}

impl PeerAddressView {
    fn address(&self) -> String {
        PeerAddr::new(self.host.clone(), self.port).to_string()
    }

    fn base(route: &RouteCandidate, links: &[LocalLink], source: String) -> Self {
        Self {
            host: route.peer.host.clone(),
            port: route.peer.port,
            kind: route.kind.as_str().to_owned(),
            interface: links
                .iter()
                .find(|link| link.address == route.local_ip)
                .map(|link| link.interface.clone()),
            rtt_ms: None,
            mbps: None,
            source,
            score: 100.0 * route.kind.prior(),
            measured: false,
            recommended: false,
            fastest: false,
            most_stable: false,
            cooling: false,
            pinned: false,
            note: None,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
struct PeerView {
    id: String,
    name: String,
    platform: String,
    /// Application version the peer advertises, if it sent one.
    version: String,
    /// Best route, kept for clients that predate `addresses`.
    address: Option<String>,
    /// Every path currently known for this peer, best first.
    addresses: Vec<PeerAddressView>,
    fingerprint: Option<String>,
    trusted: bool,
    online: bool,
    /// Unix seconds. Online peers are "seen now"; offline peers keep the value
    /// persisted by the trust store so the UI can say "seen 2 h ago".
    last_seen: Option<i64>,
    source: String,
    /// Only present when the peer has at least two possible paths.
    #[serde(skip_serializing_if = "Option::is_none")]
    recommendation: Option<routes::RecommendationView>,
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

/// Cap on the distinct top-level entries published after a receive. A folder
/// transfer has one entry; only a session with thousands of loose files can
/// reach this bound.
const MAX_TRANSFER_ROOTS: usize = 512;

/// One top-level item a receive wrote, persisted with its size and mtime so the
/// Media tab can later tell the user the file was deleted or changed.
#[derive(Debug, Clone, Serialize, Deserialize)]
struct MediaItemRecord {
    name: String,
    path: String,
    size: u64,
    modified_at: Option<i64>,
    dir: bool,
    /// True when [path] is a content URI or other destination the Rust process
    /// cannot stat (for example an Android SAF folder). Such items are kept
    /// visible and valid instead of being reported as deleted.
    #[serde(default)]
    external: bool,
}

/// One source-to-destination update reported after Android publishes a
/// completed receive out of app-private staging.
#[derive(Debug, Deserialize)]
struct PublishedItemUpdate {
    source: String,
    path: String,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    size: Option<u64>,
    #[serde(default)]
    modified_at: Option<i64>,
    #[serde(default)]
    dir: Option<bool>,
    #[serde(default)]
    external: bool,
}

#[derive(Debug, Clone, Serialize)]
struct RouteView {
    kind: String,
    address: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    interface: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    mbps: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    rtt_ms: Option<u32>,
}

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
    /// No byte progress for longer than the meter's stall threshold.
    stalled: bool,
    /// Unix milliseconds of the last byte increase; lets the UI show a stable
    /// "waiting" state without flickering between polls.
    last_progress_at: u64,
    /// Unix milliseconds when the transfer became active.
    started_at: u64,
    save_path: Option<String>,
    error: Option<String>,
    /// Stable code for a non-fatal note the UI localises, for example
    /// `resume_unavailable` when "Continue" had to restart from byte zero.
    #[serde(skip_serializing_if = "Option::is_none")]
    notice: Option<String>,
    files: Vec<FileView>,
    /// Top-level names this receive wrote under `save_path`.
    ///
    /// Android publishes a completed session into the folder the user chose;
    /// copying `save_path` itself would duplicate earlier sessions, so the
    /// publisher needs the entries that belong to this one. Bounded because a
    /// pathological session can contain thousands of loose files.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    roots: Vec<String>,
    /// Route that actually carried the connection once it is known.
    #[serde(skip_serializing_if = "Option::is_none")]
    route: Option<RouteView>,
}

#[derive(Debug, Clone, Serialize)]
struct OfferView {
    session_id: String,
    name: String,
    peer_id: String,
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
    #[serde(skip_serializing_if = "Option::is_none")]
    route_kind: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    route_address: Option<String>,
    /// True when the pass measured every candidate instead of stopping at the
    /// first success (route scoring).
    #[serde(default)]
    scored: bool,
}

/// Local network self-test result. This never involves a peer: the node moves
/// bytes through a loopback TCP socket bound to the selected local link, so the
/// diagnostics screen works even with a single device.
#[derive(Debug, Clone, Serialize)]
struct BenchView {
    state: String,
    host: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    kind: Option<String>,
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
    bench: Option<BenchView>,
    warnings: Vec<String>,
    actual_port: u16,
    started_at: i64,
}

/// Concurrent top-level paths a single `send` command may run at once.
const MAX_CONCURRENT_PATHS: usize = 4;
/// Per-path data connections when several paths/files are sent together.
const MULTI_PATH_STREAMS: usize = 2;
/// Chat text and attachment limits validated on both sides.
const MAX_CHAT_TEXT_BYTES: usize = 16 * 1024;
const MAX_CHAT_ATTACHMENTS: usize = 16;
/// Silence after which a peer is actively verified with a pinned TLS identity
/// probe instead of being trusted to the (possibly lossy) multicast stream.
///
/// Discovery drops a peer at `PRESENCE_TTL` (~5 s), so the check normally
/// starts right when the announce stream stops. A device that is still up but
/// on a Wi-Fi link that dropped a few multicasts answers the probe and stays
/// online; a device that was shut down, or an address that was reassigned to a
/// different host, fails the probe and goes offline promptly instead of
/// lingering.
const PRESENCE_VERIFY_AFTER_SECS: i64 = 3;
/// Hard cutoff: without any evidence of life (a fresh announce or a successful
/// identity probe) for this long, the row is shown offline.
///
/// Also applied when building the snapshot, so a stalled discovery thread can
/// never leave a device stuck on "online" forever.
const PRESENCE_OFFLINE_SECS: i64 = 8;
/// How long one identity presence check may take across all candidate addresses.
const PRESENCE_CHECK_TIMEOUT: Duration = Duration::from_millis(1200);
/// Keep failed-probe markers longer than the discovery table TTL so a stale
/// discovery record cannot revive a guest after its offline row was dropped.
const PRESENCE_FAILURE_RETENTION: Duration = Duration::from_secs(60);
/// Persist `last_seen` at most this often while a paired peer stays online.
const LAST_SEEN_PERSIST_SECS: i64 = 30;
/// Smallest chat/layout limits shared with the node tests.
const CHAT_HISTORY_LIMIT: u32 = 500;

struct Shared {
    identity: Identity,
    store: Mutex<TrustStore>,
    settings: Mutex<Settings>,
    live: Mutex<Live>,
    offer_waiters: Mutex<HashMap<String, std_mpsc::Sender<bool>>>,
    sas_waiter: Mutex<Option<std_mpsc::Sender<bool>>>,
    send_commands: Mutex<HashMap<String, broadcast::Sender<SessionCommand>>>,
    inbound_commands: Mutex<HashMap<String, tokio_mpsc::UnboundedSender<SessionCommand>>>,
    chat_revision: AtomicU64,
    routes: Mutex<RouteBook>,
    /// Serializes row rebuilds so the 1 s discovery tick and event-driven
    /// refreshes (trust changes, probe completion) cannot lose each other's
    /// updates.
    refresh_lock: Mutex<()>,
    /// Peers with an in-flight presence check, at most one per device.
    presence_checks: Mutex<HashSet<String>>,
    /// Monotonic instant of the last evidence of life for each peer id: a
    /// discovery announcement or a successful identity-checked TLS probe.
    /// Keeping sub-second monotonic evidence avoids the timestamp rounding and
    /// stale-update races that made online/offline state flap.
    presence_evidence: Mutex<HashMap<String, Instant>>,
    /// Monotonic instant when the last identity-checked probe for a peer
    /// failed. Discovery entries received at or before that instant are stale
    /// and must not flip the row back online until a genuinely new announce.
    presence_failures: Mutex<HashMap<String, Instant>>,
    /// Handle used to run route probes without blocking the UI thread.
    runtime: tokio::runtime::Handle,
    probe_running: AtomicBool,
    bench_running: AtomicBool,
    running: Arc<AtomicBool>,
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

    /// Read one field of a live transfer without holding the lock afterwards.
    fn transfer_value<T>(
        &self,
        session_id: &str,
        read: impl FnOnce(&TransferView) -> T,
    ) -> Option<T> {
        self.live
            .lock()
            .ok()?
            .transfers
            .iter()
            .find(|view| view.session_id == session_id)
            .map(read)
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

    /// Signal that persisted chat state changed so every polling UI reloads.
    fn bump_chat(&self) -> u64 {
        self.chat_revision.fetch_add(1, Ordering::Relaxed) + 1
    }

    /// Close a receive row that was opened when the offer was accepted.
    fn finish_receive(&self, session: &str, state: &str, error_code: Option<&str>) {
        let (bytes, files) = self
            .live
            .lock()
            .ok()
            .and_then(|live| {
                live.transfers
                    .iter()
                    .find(|view| view.session_id == session)
                    .map(|view| (view.bytes_done, view.files_done))
            })
            .unwrap_or((0, 0));
        if let Ok(store) = self.store.lock() {
            if let Err(error) =
                store.finish_transfer(session, state, bytes, files, now_unix(), error_code)
            {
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
            "chat_send" => self.chat_send(shared, &value),
            "chat_list" => self.chat_list(shared, &value),
            "chat_unread" => self.chat_unread(shared),
            "chat_mark_read" => self.chat_mark_read(shared, &value),
            "chat_clear" => self.chat_clear(shared, &value),
            "chat_remove" => self.chat_remove(shared, &value),
            "trusted_list" => self.trusted_list(shared),
            "trusted_remove" => self.trusted_remove(shared, &value),
            "trusted_auto" => self.trusted_auto(shared, &value),
            "route_set" => self.route_set(shared, &value),
            "settings_get" => Ok(self.settings_json(shared)),
            "settings_set" => self.settings_set(shared, &value),
            "history" => self.history(shared),
            "history_clear" => self.history_clear(shared, &value),
            "history_remove" => self.history_remove(shared, &value),
            "media_list" => self.media_list(shared),
            "receive_relocate" => self.receive_relocate(shared, &value),
            "net_test" => self.net_test(shared, &value),
            "net_bench" => self.net_bench(shared, &value),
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
            transfer_profile: config
                .transfer_profile
                .clone()
                .unwrap_or_else(|| "auto".to_owned()),
            conflict: ConflictPolicy::Rename,
            max_bytes: DEFAULT_MAX_BYTES,
        };
        if let Some(value) = store.setting("device_name").ok().flatten() {
            if !value.trim().is_empty() {
                settings.device_name = value;
            }
        }
        if !config.force_receive_dir {
            if let Some(value) = store.setting("receive_dir").ok().flatten() {
                let path = PathBuf::from(value);
                if !path.as_os_str().is_empty() {
                    settings.receive_dir = path;
                }
            }
        }
        if let Some(value) = store.setting("auto_accept").ok().flatten() {
            settings.auto_accept = value == "true";
        }
        if let Some(value) = store.setting("max_threads").ok().flatten() {
            settings.max_threads = value.parse().unwrap_or(settings.max_threads);
            // Migration: the old slider (0 = auto, 2–8 = manual) maps onto the
            // 0.2.0 profile model without losing the user's intent.
            if settings.transfer_profile == "auto" && (2..=8).contains(&settings.max_threads) {
                settings.transfer_profile = "custom".to_owned();
            }
        }
        if let Some(value) = store.setting("transfer_profile").ok().flatten() {
            if normalize_profile(&value).is_some() {
                settings.transfer_profile = normalize_profile(&value).unwrap_or(value);
            }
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

        // Diagnostics: everything below can fail in a way a user will report,
        // so the rolling log opens before the listener accepts traffic.
        if let Some(parent) = settings.store_path.parent() {
            log::init(&parent.join("logs"));
        }
        diag_info!(
            "node {} starting as {:?} on port {}",
            env!("CARGO_PKG_VERSION"),
            settings.device_name,
            settings.port
        );

        let listener = self
            .runtime
            .block_on(TcpListener::bind(("0.0.0.0", settings.port)))
            .map_err(|error| format!("bind port {}: {error}", settings.port))?;
        let actual_port = listener
            .local_addr()
            .map_err(|error| format!("local addr: {error}"))?
            .port();

        let mut book = RouteBook::default();
        if let Some(value) = store.setting("route_auto_select").ok().flatten() {
            book.set_auto_select(value != "false");
        }
        if let Ok(devices) = store.list() {
            for device in devices {
                let key = format!("route_pin:{}", bytes_hex(&device.device_id));
                if let Some(pin) = store.setting(&key).ok().flatten() {
                    book.set_pin(&bytes_hex(&device.device_id), Some(&pin));
                }
            }
        }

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
            inbound_commands: Mutex::new(HashMap::new()),
            chat_revision: AtomicU64::new(0),
            routes: Mutex::new(book),
            refresh_lock: Mutex::new(()),
            presence_checks: Mutex::new(HashSet::new()),
            presence_evidence: Mutex::new(HashMap::new()),
            presence_failures: Mutex::new(HashMap::new()),
            runtime: self.runtime.handle().clone(),
            probe_running: AtomicBool::new(false),
            bench_running: AtomicBool::new(false),
            running: Arc::new(AtomicBool::new(true)),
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
        refresh_from_discovery(&shared, None);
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
            "receive" => self.pair_receive(shared, value),
            "send" => self.pair_send(shared, value),
            other => Err(format!("unknown pairing mode: {other}")),
        }
    }

    fn pair_receive(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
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
        let requested = value
            .get("kind")
            .or_else(|| value.get("link"))
            .and_then(Value::as_str)
            .map(LinkKind::parse)
            .filter(|kind| *kind != LinkKind::Unknown);
        let (host, link_kind) = reachable_link(requested);
        let ticket = PairingTicket::new(
            PeerAddr::new(host.clone(), port),
            shared.identity.fingerprint(),
            token,
        )
        .with_kind(link_kind.map(LinkKind::as_str));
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
                // Manual entry may omit the port; the QR path always carries
                // one. Accept IPv4, host:port and [IPv6]:port here as well.
                PeerAddr::parse_default_port(address, DEFAULT_PORT)
                    .map_err(|error| error.to_string())?,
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
        let target = self.resolve_target(shared, value)?;
        let peer_id = target.peer_id;
        let peer_name = target.name;
        let peer_key = bytes_hex(&peer_id);
        let routes = match shared.routes.lock() {
            Ok(book) => book.ordered(&peer_key, &target.routes, Instant::now()),
            Err(_) => return Err("route state poisoned".to_owned()),
        };
        let addr = routes
            .first()
            .map(|route| route.peer.clone())
            .unwrap_or(target.addr);
        let fingerprint = target.fingerprint;
        let resume_id = value
            .get("resume")
            .and_then(Value::as_str)
            .map(parse_session)
            .transpose()?;
        if resume_id.is_some() && paths.len() != 1 {
            return Err("resume needs exactly one path".to_owned());
        }

        // Walk each path once: the totals drive the UI/history card, and the
        // per-path numbers travel with each wire session's OFFER so the
        // receiver sees a real size for folders instead of 0 B.
        let path_estimates: Vec<(u64, u64)> = paths
            .iter()
            .map(|path| estimate_paths(std::slice::from_ref(path)))
            .collect();
        let total_bytes = path_estimates.iter().map(|(bytes, _)| *bytes).sum();
        let total_files = path_estimates.iter().map(|(_, files)| *files).sum();
        let ui_session = match resume_id {
            Some(id) => id,
            None => random_session().map_err(|(_, message)| message)?,
        };
        let session_text = hex_session(&ui_session);
        let wire_sessions: Vec<[u8; 16]> = if resume_id.is_some() {
            vec![ui_session; paths.len()]
        } else if paths.len() == 1 {
            vec![ui_session]
        } else {
            let mut sessions = Vec::with_capacity(paths.len());
            for _ in &paths {
                sessions.push(random_session().map_err(|(_, message)| message)?);
            }
            sessions
        };
        let started_at = now_unix_ms();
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
            stalled: false,
            last_progress_at: started_at,
            started_at,
            save_path: None,
            error: None,
            notice: None,
            files: Vec::new(),
            roots: Vec::new(),
            route: None,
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
        let (name, default_profile, default_threads) = {
            let settings = shared.settings.lock().expect("settings");
            (
                settings.device_name.clone(),
                settings.transfer_profile.clone(),
                settings.max_threads,
            )
        };
        let profile = value
            .get("profile")
            .and_then(Value::as_str)
            .and_then(normalize_profile)
            .unwrap_or(default_profile);
        let (profile_streams, profile_chunk) = profile_tuning(&profile, default_threads);
        let streams = value
            .get("streams")
            .and_then(Value::as_u64)
            .and_then(|streams| usize::try_from(streams).ok())
            .or(profile_streams);
        let chunk_size = value
            .get("chunk_size")
            .and_then(Value::as_u64)
            .and_then(|chunk| usize::try_from(chunk).ok())
            .or(profile_chunk);
        let single_path = paths.len() == 1;
        let path_count = paths.len();

        self.runtime.spawn(async move {
            let bytes_target = total_bytes;
            let path_progress: Vec<Progress> = (0..path_count)
                .map(|_| Arc::new(AtomicU64::new(0)))
                .collect();
            let skipped = Arc::new(AtomicU64::new(0));
            let done_files = Arc::new(AtomicU64::new(0));
            let failures: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
            let restarted = Arc::new(AtomicBool::new(false));
            let cancelled = Arc::new(AtomicBool::new(false));
            let started = Instant::now();

            let mut cancel_rx = command_tx.subscribe();
            let cancel_task = tokio::spawn({
                let cancelled = Arc::clone(&cancelled);
                async move {
                    while let Ok(command) = cancel_rx.recv().await {
                        if command == SessionCommand::Cancel {
                            cancelled.store(true, Ordering::Relaxed);
                            break;
                        }
                    }
                }
            });

            let monitor = {
                let shared = Arc::clone(&shared_task);
                let session_text = session_text.clone();
                let progresses = path_progress.clone();
                let skipped = Arc::clone(&skipped);
                let done_files = Arc::clone(&done_files);
                tokio::spawn(async move {
                    let mut meter = SpeedMeter::new(Instant::now());
                    let mut last_bytes = 0_u64;
                    let mut last_progress_at = now_unix_ms();
                    loop {
                        let bytes = progress_total(&progresses, skipped.load(Ordering::Relaxed))
                            .min(bytes_target);
                        let sample = meter.observe(Instant::now(), bytes);
                        if bytes > last_bytes {
                            last_bytes = bytes;
                            last_progress_at = now_unix_ms();
                        }
                        shared.update_transfer(&session_text, |view| {
                            view.bytes_done = bytes;
                            view.files_done = done_files.load(Ordering::Relaxed);
                            view.speed_bps = sample.bps;
                            view.stalled = sample.stalled;
                            view.last_progress_at = last_progress_at;
                            view.eta_seconds = eta(bytes, bytes_target, sample.bps, sample.stalled);
                        });
                        tokio::time::sleep(TICK).await;
                    }
                })
            };

            let semaphore = Arc::new(tokio::sync::Semaphore::new(MAX_CONCURRENT_PATHS));
            let mut tasks = tokio::task::JoinSet::new();
            for (path_index, path) in paths.into_iter().enumerate() {
                let (path_tx, path_rx) = tokio_mpsc::unbounded_channel();
                let mut commands = command_tx.subscribe();
                let forward = tokio::spawn(async move {
                    while let Ok(command) = commands.recv().await {
                        if path_tx.send(command).is_err() {
                            break;
                        }
                    }
                });

                // Each wire session carries its own path estimate so a folder
                // OFFER tells the receiver the real size before the scan ends.
                let (path_bytes, path_files) = path_estimates[path_index];
                let path_progress = Arc::clone(&path_progress[path_index]);
                let mut options = SendOptions::new(name.clone());
                options.expected_fingerprint = Some(fingerprint);
                options.estimated_bytes = Some(path_bytes);
                options.estimated_items = Some(path_files);
                options.progress = Some(Arc::clone(&path_progress));
                if single_path {
                    options.streams = streams;
                } else {
                    // Several sessions run at once: keep the per-file stream
                    // count modest so the total connection count stays sane on
                    // phones and 2.4 GHz hotspots.
                    options.streams = Some(streams.unwrap_or(MULTI_PATH_STREAMS));
                }
                options.chunk_size = chunk_size;
                options.commands = Some(path_rx);
                // Every path retries the same ordered route list. The session
                // keeps the local bind address that won the control connection.
                options.routes = routes.clone();
                options.local_ip = routes.first().and_then(RouteCandidate::bind_addr);
                let route_trace: Arc<Mutex<Option<sparkdrop_net::RouteCandidate>>> =
                    Arc::new(Mutex::new(None));
                options.route_trace = Some(Arc::clone(&route_trace));
                if let Some(session) = resume_id {
                    options.resume = Some(session);
                } else {
                    // Multi-path sends reuse one UI transfer but each wire
                    // session needs its own id so receivers run them together.
                    options.session_id = Some(wire_sessions[path_index]);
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

                let permit = Arc::clone(&semaphore);
                let shared_task_path = Arc::clone(&shared_task);
                let identity = identity.clone();
                let addr = addr.clone();
                let routes = routes.clone();
                let skipped = Arc::clone(&skipped);
                let done_files = Arc::clone(&done_files);
                let failures = Arc::clone(&failures);
                let restarted = Arc::clone(&restarted);
                let session_text_path = session_text.clone();
                tasks.spawn(async move {
                    let _permit = match permit.acquire_owned().await {
                        Ok(permit) => permit,
                        Err(_) => return,
                    };
                    if let Ok(mut slot) = route_trace.lock() {
                        *slot = None;
                    }
                    let progress_before = path_progress.load(Ordering::Relaxed);
                    diag_info!(
                        "send {} -> {addr} ({} B, {} items)",
                        path.display(),
                        path_bytes,
                        path_files
                    );
                    let result = send_path(&addr, &path, &identity, options).await;
                    forward.abort();
                    match result {
                        Ok(report) => {
                            // Sent bytes are already in this path's counter;
                            // only skipped bytes need the extra counter.
                            skipped.fetch_add(report.skipped_bytes, Ordering::Relaxed);
                            done_files
                                .fetch_add(report.files + report.skipped_files, Ordering::Relaxed);
                            if report.restarted_from_scratch {
                                restarted.store(true, Ordering::Relaxed);
                            }
                            let seconds = report.elapsed.as_secs_f64();
                            let throughput = (seconds > 0.0)
                                .then(|| (report.bytes as f64 / seconds).round() as u64);
                            if let Some(route) = report.route.as_ref() {
                                if let Ok(mut book) = shared_task_path.routes.lock() {
                                    book.observe(
                                        route,
                                        report.connect_rtt_ms.unwrap_or(0),
                                        throughput,
                                        Instant::now(),
                                    );
                                }
                                let view = route_view(
                                    route,
                                    throughput.map(|bps| bps as f64 / 1_000_000.0),
                                    report.connect_rtt_ms,
                                );
                                shared_task_path.update_transfer(&session_text_path, |state| {
                                    state.route = Some(view);
                                });
                            }
                        }
                        Err(error) => {
                            // Only connectivity failures are evidence about a
                            // route. A cancel, rejection, digest mismatch or a
                            // local disk error must not cool down a healthy path.
                            if error.is_retryable() {
                                let attempted =
                                    route_trace.lock().ok().and_then(|mut slot| slot.take());
                                if let Ok(mut book) = shared_task_path.routes.lock() {
                                    let now = Instant::now();
                                    match attempted {
                                        Some(route) => {
                                            book.fail(&route, now);
                                            if path_progress.load(Ordering::Relaxed)
                                                > progress_before
                                            {
                                                book.dropped(&route, now);
                                            }
                                        }
                                        // Nothing connected: every candidate
                                        // was tried, so charge all of them.
                                        None => {
                                            for route in &routes {
                                                book.fail(route, now);
                                            }
                                        }
                                    }
                                }
                            }
                            if let Ok(mut list) = failures.lock() {
                                list.push(error.to_string());
                            }
                            diag_warn!("send {} failed: {error}", path.display());
                        }
                    }
                    shared_task_path.update_transfer(&session_text_path, |view| {
                        view.files_done = done_files.load(Ordering::Relaxed);
                    });
                });
            }
            while let Some(joined) = tasks.join_next().await {
                if let Err(error) = joined {
                    if let Ok(mut list) = failures.lock() {
                        list.push(format!("send task failed: {error}"));
                    }
                }
            }
            cancel_task.abort();
            monitor.abort();

            let failure_list = failures.lock().map(|list| list.clone()).unwrap_or_default();
            let done_bytes =
                progress_total(&path_progress, skipped.load(Ordering::Relaxed)).min(bytes_target);
            let finished_files = done_files.load(Ordering::Relaxed);
            let was_cancelled = cancelled.load(Ordering::Relaxed);
            let state = if was_cancelled {
                "cancelled"
            } else if failure_list.is_empty() {
                "completed"
            } else {
                "failed"
            };
            let error = if state == "failed" {
                Some(failure_list.join("; "))
            } else {
                None
            };
            shared_task.update_transfer(&session_text, |view| {
                view.state = state.to_owned();
                view.bytes_done = if state == "completed" {
                    view.bytes_total.max(done_bytes)
                } else {
                    done_bytes
                };
                view.files_done = if state == "completed" {
                    view.files_total.max(finished_files)
                } else {
                    finished_files
                };
                view.speed_bps = if state == "completed" {
                    let seconds = started.elapsed().as_secs_f64();
                    if seconds > 0.0 {
                        (done_bytes as f64 / seconds) as u64
                    } else {
                        0
                    }
                } else {
                    0
                };
                view.eta_seconds = None;
                view.stalled = false;
                view.error = error.clone();
                if restarted.load(Ordering::Relaxed) && error.is_none() {
                    view.notice = Some("resume_unavailable".to_owned());
                }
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
            record.files_done = finished_files;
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
    ) -> Result<ResolvedTarget, String> {
        let trusted = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .list()
            .unwrap_or_default();

        if let Some(address) = value.get("address").and_then(Value::as_str) {
            let addr = PeerAddr::parse_default_port(address, DEFAULT_PORT)
                .map_err(|error| error.to_string())?;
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
            let routes = routes_for_address(&addr, &local_links(), DiscoverySource::MANUAL);
            return resolved_target(routes, fingerprint, peer_id, name);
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
            let record_id = bytes_hex(&record.device_id);
            let live_row = {
                let live = shared.live.lock().map_err(|_| "live state".to_owned())?;
                live.peers.iter().find(|item| item.id == record_id).cloned()
            };
            let Some(live_row) = live_row else {
                return Err(format!("peer {} is offline", record.name));
            };
            if !live_row.online {
                return Err(format!("peer {} is offline", record.name));
            }
            let links = local_links();
            // While a peer is online, discovery (validated by identity probes)
            // is the address authority. Remembered store addresses are only a
            // fallback when the live row has no addresses at all; merging them
            // unconditionally kept sending to stale DHCP leases after a
            // leave/rejoin instead of reporting the fresh live path.
            let routes = if !live_row.addresses.is_empty() {
                routes_from_views(&live_row.addresses, &links)
            } else {
                let base: Vec<PeerAddressView> =
                    record.addresses.iter().map(stored_address_view).collect();
                routes_from_views(&base, &links)
            };
            if routes.is_empty() {
                return Err(format!("peer {} has no usable address", record.name));
            }
            return resolved_target(
                routes,
                record.fingerprint,
                record.device_id,
                record.name.clone(),
            );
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
        let delivered = {
            let outbound = shared
                .send_commands
                .lock()
                .map_err(|_| "send state poisoned".to_owned())?;
            if let Some(sender) = outbound.get(session) {
                sender
                    .send(command)
                    .map_err(|_| "session ended".to_owned())?;
                true
            } else {
                false
            }
        };
        if !delivered {
            let inbound = shared
                .inbound_commands
                .lock()
                .map_err(|_| "receive state poisoned".to_owned())?;
            let Some(sender) = inbound.get(session) else {
                return Err("session is not running".to_owned());
            };
            sender
                .send(command)
                .map_err(|_| "session ended".to_owned())?;
        }
        if command == SessionCommand::Pause {
            shared.update_transfer(session, |view| view.state = "paused".to_owned());
        } else if command == SessionCommand::Resume {
            shared.update_transfer(session, |view| view.state = "active".to_owned());
        } else {
            shared.update_transfer(session, |view| view.state = "cancelled".to_owned());
        }
        Ok(Value::Null)
    }

    fn chat_send(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let target = self.resolve_target(shared, value)?;
        if !peer_is_trusted(shared, target.fingerprint) {
            return Err("pair this device before sending messages".to_owned());
        }
        let text = value
            .get("text")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim_end()
            .to_owned();
        let raw_attachments = value
            .get("attachments")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let mut attachments = Vec::with_capacity(raw_attachments.len());
        let mut records = Vec::with_capacity(raw_attachments.len());
        for item in &raw_attachments {
            let attachment = ChatAttachment {
                name: item
                    .get("name")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_owned(),
                size: item.get("size").and_then(Value::as_u64).unwrap_or(0),
                kind: item
                    .get("kind")
                    .and_then(Value::as_str)
                    .unwrap_or("file")
                    .to_owned(),
                transfer_id: item
                    .get("transfer_id")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_owned(),
            };
            let record = chat_attachment_record(attachment)?;
            attachments.push(ChatAttachment {
                name: record.name.clone(),
                size: record.size,
                kind: record.kind.clone(),
                transfer_id: record.transfer_id.clone(),
            });
            records.push(record);
        }
        validate_chat_content(&text, records.len())?;
        let message_id = match value.get("message_id").and_then(Value::as_str) {
            Some(text) => parse_device_id(text)
                .map_err(|_| "message id must be 32 hex characters".to_owned())?,
            None => random_session().map_err(|(_, message)| message)?,
        };
        let sent_at = i64::try_from(now_unix_ms()).unwrap_or(i64::MAX);
        let record = ChatRecord {
            message_id,
            peer_id: target.peer_id,
            direction: ChatDirection::Outgoing,
            sent_at,
            received_at: now_unix(),
            local_at: sent_at,
            text: text.clone(),
            status: "sending".to_owned(),
            attachments: records.clone(),
        };
        {
            let store = shared
                .store
                .lock()
                .map_err(|_| "trust store poisoned".to_owned())?;
            store
                .record_message(&record)
                .map_err(|error| error.to_string())?;
        }
        shared.bump_chat();

        let routes = match shared.routes.lock() {
            Ok(book) => book.ordered(&bytes_hex(&target.peer_id), &target.routes, Instant::now()),
            Err(_) => return Err("route state poisoned".to_owned()),
        };
        let addr = routes
            .first()
            .map(|route| route.peer.clone())
            .unwrap_or(target.addr);
        let local_ip = routes.first().and_then(RouteCandidate::bind_addr);
        let identity = shared.identity.clone();
        let device_name = shared
            .settings
            .lock()
            .map(|settings| settings.device_name.clone())
            .unwrap_or_default();
        let fingerprint = Some(target.fingerprint);
        let shared_task = Arc::clone(shared);
        let message = ChatMessage {
            message_id,
            sent_at,
            text,
            attachments,
        };
        self.runtime.spawn(async move {
            let mut last_error = None;
            let mut delivered = false;
            for attempt in 0..2 {
                match send_chat(
                    &addr,
                    &identity,
                    &device_name,
                    fingerprint,
                    routes.clone(),
                    local_ip,
                    message.clone(),
                )
                .await
                {
                    Ok(()) => {
                        delivered = true;
                        break;
                    }
                    Err(error) => {
                        let retryable = error.is_retryable();
                        last_error = Some(error);
                        if !retryable || attempt == 1 {
                            break;
                        }
                        tokio::time::sleep(Duration::from_millis(400)).await;
                    }
                }
            }
            let status = if delivered { "delivered" } else { "failed" };
            if !delivered {
                if let Some(error) = last_error {
                    diag_warn!("chat {} failed: {error}", bytes_hex(&message_id));
                }
            }
            if let Ok(store) = shared_task.store.lock() {
                let _ = store.set_message_status(message_id, status);
            }
            shared_task.bump_chat();
        });

        Ok(chat_record_json(&record))
    }

    fn chat_list(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let peer = chat_peer_filter(value)?;
        let limit = value
            .get("limit")
            .and_then(Value::as_u64)
            .and_then(|limit| u32::try_from(limit).ok())
            .unwrap_or(CHAT_HISTORY_LIMIT)
            .clamp(1, CHAT_HISTORY_LIMIT);
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        let records = store
            .list_messages(peer, limit)
            .map_err(|error| error.to_string())?;
        drop(store);
        Ok(json!({
            "messages": records.iter().map(chat_record_json).collect::<Vec<_>>(),
            "revision": shared.chat_revision.load(Ordering::Relaxed),
        }))
    }

    fn chat_unread(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let counts = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .unread_counts()
            .map_err(|error| error.to_string())?;
        let mut map = serde_json::Map::new();
        for (peer, count) in counts {
            map.insert(bytes_hex(&peer), json!(count));
        }
        Ok(Value::Object(map))
    }

    fn chat_mark_read(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let peer = chat_peer_filter(value)?.ok_or_else(|| "missing peer".to_owned())?;
        let changed = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .mark_messages_read(peer)
            .map_err(|error| error.to_string())?;
        if changed > 0 {
            shared.bump_chat();
        }
        Ok(json!({ "changed": changed }))
    }

    fn chat_clear(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let peer = chat_peer_filter(value)?;
        let cleared = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .clear_messages(peer)
            .map_err(|error| error.to_string())?;
        if cleared > 0 {
            shared.bump_chat();
        }
        Ok(json!({ "cleared": cleared }))
    }

    fn chat_remove(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let id = value
            .get("message_id")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing message_id".to_owned())?;
        let id =
            parse_device_id(id).map_err(|_| "message_id must be 32 hex characters".to_owned())?;
        let removed = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .remove_message(id)
            .map_err(|error| error.to_string())?;
        if removed {
            shared.bump_chat();
        }
        Ok(json!({ "removed": removed }))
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
        refresh_from_discovery(shared, None);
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

    fn route_set(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        if let Some(enabled) = value.get("auto_select").and_then(Value::as_bool) {
            if let Ok(mut book) = shared.routes.lock() {
                book.set_auto_select(enabled);
            }
            store
                .set_setting("route_auto_select", if enabled { "true" } else { "false" })
                .map_err(|error| error.to_string())?;
        }
        let mut changed_peer = None;
        if let Some(peer) = value.get("peer").and_then(Value::as_str) {
            let id = parse_device_id(peer)?;
            let id_text = bytes_hex(&id);
            let pin = value.get("pin").and_then(Value::as_str);
            if let Ok(mut book) = shared.routes.lock() {
                book.set_pin(&id_text, pin);
            }
            store
                .set_setting(
                    &format!("route_pin:{id_text}"),
                    pin.map(str::trim)
                        .filter(|pin| !pin.is_empty())
                        .unwrap_or("auto"),
                )
                .map_err(|error| error.to_string())?;
            changed_peer = Some(id_text);
        }
        drop(store);
        if let Some(id) = changed_peer {
            rerank_peer(shared, &id);
        }
        Ok(self.settings_json(shared))
    }

    fn settings_json(&self, shared: &Arc<Shared>) -> Value {
        // Clone the fields first: holding `settings` while locking `live` or
        // `routes` inverts the order used elsewhere and can deadlock.
        let (
            device_name,
            configured_port,
            receive_dir,
            auto_accept,
            max_threads,
            transfer_profile,
            conflict,
            identity,
            store_path,
        ) = {
            let settings = shared.settings.lock().expect("settings");
            (
                settings.device_name.clone(),
                settings.port,
                settings.receive_dir.display().to_string(),
                settings.auto_accept,
                settings.max_threads,
                settings.transfer_profile.clone(),
                conflict_str(settings.conflict),
                settings.identity_path.display().to_string(),
                settings.store_path.display().to_string(),
            )
        };
        let actual_port = shared
            .live
            .lock()
            .map(|live| live.actual_port)
            .unwrap_or(configured_port);
        let auto_select_routes = shared
            .routes
            .lock()
            .map(|book| book.auto_select())
            .unwrap_or(true);
        json!({
            "device_name": device_name,
            "port": actual_port,
            "receive_dir": receive_dir,
            "auto_accept": auto_accept,
            "max_threads": max_threads,
            "transfer_profile": transfer_profile,
            "auto_select_routes": auto_select_routes,
            "conflict": conflict,
            "identity": identity,
            "store": store_path,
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
        if let Some(profile) = value.get("transfer_profile").and_then(Value::as_str) {
            let profile = normalize_profile(profile).ok_or_else(|| {
                "transfer_profile must be auto, weak_wifi, fast_lan or custom".to_owned()
            })?;
            settings.transfer_profile = profile.clone();
            store
                .set_setting("transfer_profile", &profile)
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
        let mut snapshot = snapshot_value(shared)?;
        // Ship the recent log with the snapshot: one file a user can attach to
        // a report instead of "it failed and there was nothing to send".
        let log_path = log::path();
        if let Value::Object(map) = &mut snapshot {
            map.insert(
                "log_file".to_owned(),
                log_path
                    .as_ref()
                    .map(|path| json!(path.display().to_string()))
                    .unwrap_or(Value::Null),
            );
            map.insert("log_tail".to_owned(), json!(log::tail(2_000)));
        }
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
        Ok(json!({
            "path": path.display().to_string(),
            "log": log_path.map(|path| path.display().to_string()),
        }))
    }

    fn net_test(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let target = self.resolve_target(shared, value)?;
        let fingerprint = target.fingerprint;
        let peer_id = bytes_hex(&target.peer_id);
        let peer_name = target.name;
        let bytes = value
            .get("bytes")
            .and_then(Value::as_u64)
            .unwrap_or(DEFAULT_PROBE_BYTES)
            .clamp(1, MAX_PROBE_BYTES);
        let now = Instant::now();
        let routes = match shared.routes.lock() {
            Ok(book) => book.ordered(&peer_id, &target.routes, now),
            Err(_) => return Err("route state poisoned".to_owned()),
        };
        let routes: Vec<RouteCandidate> = routes.into_iter().take(MAX_PROBE_ROUTES).collect();
        if shared.probe_running.swap(true, Ordering::AcqRel) {
            return Err("a route measurement is already running".to_owned());
        }
        shared.update(|live| {
            live.probe = Some(ProbeView {
                state: "running".to_owned(),
                peer_id: peer_id.clone(),
                peer_name: peer_name.clone(),
                bytes,
                elapsed_ms: 0,
                bytes_per_second: 0,
                error: None,
                route_kind: None,
                route_address: None,
                scored: true,
            });
        });
        let shared_task = Arc::clone(shared);
        shared.runtime.spawn(async move {
            let budget = probe_timeout_for(bytes);
            probe_pass(
                &shared_task,
                peer_id,
                peer_name,
                fingerprint,
                routes,
                bytes,
                budget,
                budget,
            )
            .await;
            shared_task.probe_running.store(false, Ordering::Release);
            // Refresh the peer rows immediately so the new labels show up
            // without waiting for the next discovery tick.
            refresh_from_discovery(&shared_task, None);
        });
        Ok(json!({ "started": true, "bytes": bytes }))
    }

    /// Run a local throughput self-test on the selected interface.
    ///
    /// No peer is needed: the node binds a TCP listener to `host` (default
    /// loopback) and moves `bytes` through it. The result is exposed as
    /// `snapshot.bench`, so the diagnostics screen works on a single device and
    /// can be repeated for each link kind.
    fn net_bench(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let host = value
            .get("host")
            .and_then(Value::as_str)
            .unwrap_or("127.0.0.1")
            .to_owned();
        let bind = host
            .parse::<IpAddr>()
            .unwrap_or(IpAddr::V4(Ipv4Addr::LOCALHOST));
        let bytes = value
            .get("bytes")
            .and_then(Value::as_u64)
            .unwrap_or(DEFAULT_BENCH_BYTES)
            .clamp(1, MAX_BENCH_BYTES);
        if shared.bench_running.swap(true, Ordering::AcqRel) {
            return Err("a network self-test is already running".to_owned());
        }
        let kind = local_links()
            .into_iter()
            .find(|link| link.address == bind)
            .map(|link| link.kind.as_str().to_owned());
        shared.update(|live| {
            live.bench = Some(BenchView {
                state: "running".to_owned(),
                host: host.clone(),
                kind: kind.clone(),
                bytes,
                elapsed_ms: 0,
                bytes_per_second: 0,
                error: None,
            });
        });
        let shared_task = Arc::clone(shared);
        shared.runtime.spawn(async move {
            let result =
                match tokio::time::timeout(BENCH_TIMEOUT, bench_loopback(bind, bytes)).await {
                    Ok(result) => result,
                    Err(_) => Err("network self-test timed out".to_owned()),
                };
            shared_task.update(|live| {
                live.bench = Some(match result {
                    Ok((elapsed, rate)) => BenchView {
                        state: "done".to_owned(),
                        host: host.clone(),
                        kind: kind.clone(),
                        bytes,
                        elapsed_ms: u64::try_from(elapsed.as_millis()).unwrap_or(u64::MAX),
                        bytes_per_second: rate,
                        error: None,
                    },
                    Err(error) => BenchView {
                        state: "failed".to_owned(),
                        host: host.clone(),
                        kind: kind.clone(),
                        bytes,
                        elapsed_ms: 0,
                        bytes_per_second: 0,
                        error: Some(error),
                    },
                });
            });
            shared_task.bench_running.store(false, Ordering::Release);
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
                let items: Vec<MediaItemRecord> = record
                    .items
                    .as_deref()
                    .and_then(|text| serde_json::from_str(text).ok())
                    .unwrap_or_default();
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
                    "items": items.iter().map(|item| json!({
                        "name": item.name,
                        "path": item.path,
                        "size": item.size,
                        "modified_at": item.modified_at,
                        "dir": item.dir,
                        "external": item.external,
                    })).collect::<Vec<_>>(),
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

    /// Received media with the on-disk status of every saved item.
    ///
    /// Only completed receives are listed. `status` is `ok`, `missing`,
    /// `modified` or `unknown` when a legacy row predates item metadata.
    fn media_list(&self, shared: &Arc<Shared>) -> Result<Value, String> {
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        let records = store
            .list_transfers(200)
            .map_err(|error| error.to_string())?;
        let trusted = store.list().unwrap_or_default();
        let values: Vec<Value> = records
            .into_iter()
            .filter(|record| {
                record.direction == TransferDirection::Receive && record.state == "completed"
            })
            .map(|record| {
                let peer_name = trusted
                    .iter()
                    .find(|device| device.device_id == record.peer_id)
                    .map_or_else(|| bytes_hex(&record.peer_id), |device| device.name.clone());
                let parsed: Vec<MediaItemRecord> = record
                    .items
                    .as_deref()
                    .and_then(|text| serde_json::from_str(text).ok())
                    .unwrap_or_default();
                let mut missing = 0_usize;
                let mut changed = 0_usize;
                let items: Vec<Value> = parsed
                    .iter()
                    .map(|item| {
                        let status = media_item_status(item);
                        if status == "missing" {
                            missing += 1;
                        } else if status == "modified" {
                            changed += 1;
                        }
                        json!({
                            "name": item.name,
                            "path": item.path,
                            "size": item.size,
                            "modified_at": item.modified_at,
                            "dir": item.dir,
                            "external": item.external,
                            "status": status,
                        })
                    })
                    .collect();
                let status = if parsed.is_empty() {
                    "unknown"
                } else if missing > 0 {
                    "missing"
                } else if changed > 0 {
                    "modified"
                } else {
                    "ok"
                };
                json!({
                    "session_id": record.session_id,
                    "peer_id": bytes_hex(&record.peer_id),
                    "peer_name": peer_name,
                    "started_at": record.started_at,
                    "finished_at": record.finished_at,
                    "save_path": record.save_path,
                    "bytes": record.total_bytes,
                    "file_count": record.file_count,
                    "status": status,
                    "missing_count": missing,
                    "changed_count": changed,
                    "items": items,
                })
            })
            .collect();
        Ok(Value::Array(values))
    }

    /// Point a completed receive at the visible files it was published to.
    ///
    /// Android publishes completed receives from app-private staging into the
    /// chosen folder and then removes the staging copies. Updating the stored
    /// item paths (and the sizes/mtimes of filesystem destinations) before the
    /// cleanup keeps history, media status and open actions accurate.
    fn receive_relocate(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let session = value
            .get("session")
            .and_then(Value::as_str)
            .filter(|text| !text.trim().is_empty())
            .ok_or_else(|| "missing session".to_owned())?;
        let updates: Vec<PublishedItemUpdate> = value
            .get("items")
            .cloned()
            .map(serde_json::from_value)
            .transpose()
            .map_err(|error| format!("invalid publish items: {error}"))?
            .unwrap_or_default();
        if updates.is_empty() {
            return Ok(json!({ "updated": false, "changed": 0, "sources": [] }));
        }
        let target = value
            .get("target")
            .and_then(Value::as_str)
            .filter(|text| !text.trim().is_empty())
            .map(str::to_owned);
        let store = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?;
        let Some(record) = store
            .get_transfer(session)
            .map_err(|error| error.to_string())?
        else {
            return Ok(json!({ "updated": false, "changed": 0, "sources": [] }));
        };
        let mut items: Vec<MediaItemRecord> = record
            .items
            .as_deref()
            .and_then(|text| serde_json::from_str(text).ok())
            .unwrap_or_default();
        let mut used = vec![false; updates.len()];
        let mut changed = 0_usize;
        let mut relocated = Vec::new();
        for item in &mut items {
            let matched = updates
                .iter()
                .enumerate()
                .position(|(index, update)| {
                    !used[index] && Path::new(&update.source) == Path::new(&item.path)
                })
                .or_else(|| {
                    updates.iter().enumerate().position(|(index, update)| {
                        !used[index]
                            && update
                                .name
                                .as_deref()
                                .is_some_and(|name| !name.is_empty() && name == item.name)
                    })
                });
            let Some(index) = matched else {
                continue;
            };
            used[index] = true;
            let update = &updates[index];
            item.path = update.path.clone();
            if let Some(name) = update.name.as_deref().filter(|name| !name.is_empty()) {
                item.name = name.to_owned();
            }
            if let Some(size) = update.size {
                item.size = size;
            }
            if update.modified_at.is_some() {
                item.modified_at = update.modified_at;
            }
            if let Some(dir) = update.dir {
                item.dir = dir;
            }
            item.external = update.external;
            relocated.push(update.source.clone());
            changed += 1;
        }
        // Legacy rows without item metadata still need every published mapping
        // represented so the media list keeps the complete session.
        let fill_missing = items.is_empty();
        for (index, update) in updates.iter().enumerate() {
            if used[index] || !fill_missing {
                continue;
            }
            let name = update
                .name
                .clone()
                .filter(|name| !name.is_empty())
                .or_else(|| {
                    Path::new(&update.path)
                        .file_name()
                        .map(|name| name.to_string_lossy().into_owned())
                })
                .unwrap_or_else(|| update.path.clone());
            items.push(MediaItemRecord {
                name,
                path: update.path.clone(),
                size: update.size.unwrap_or(0),
                modified_at: update.modified_at,
                dir: update.dir.unwrap_or(false),
                external: update.external,
            });
            relocated.push(update.source.clone());
            changed += 1;
        }
        if changed == 0 {
            return Ok(json!({ "updated": false, "changed": 0, "sources": [] }));
        }
        let save_path = target.or_else(|| {
            if items.len() == 1 {
                Some(items[0].path.clone())
            } else {
                record.save_path.clone()
            }
        });
        let items_json = serde_json::to_string(&items)
            .map_err(|error| format!("serialize published items: {error}"))?;
        let updated = store
            .relocate_transfer(session, save_path.as_deref(), Some(&items_json))
            .map_err(|error| error.to_string())?;
        Ok(json!({ "updated": updated, "changed": changed, "sources": relocated }))
    }

    /// Remove one history row. Files on disk are never touched.
    fn history_remove(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let session = value
            .get("session")
            .and_then(Value::as_str)
            .filter(|text| !text.trim().is_empty())
            .ok_or_else(|| "missing session".to_owned())?;
        let removed = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .remove_transfer(session)
            .map_err(|error| error.to_string())?;
        Ok(json!({ "removed": removed }))
    }

    /// End an ephemeral conversation: cancel its live sends, reject offers
    /// still waiting for consent, and delete its persisted history rows.
    /// Omitting `peer` clears every conversation.
    fn history_clear(&self, shared: &Arc<Shared>, value: &Value) -> Result<Value, String> {
        let peer = match value.get("peer").and_then(Value::as_str) {
            Some(text) if !text.trim().is_empty() => Some(parse_device_id(text)?),
            _ => None,
        };
        let peer_text = peer.as_ref().map(|id| bytes_hex(id));

        // Reject pending offers belonging to this conversation. Collect the
        // session ids first so the live lock never nests the waiter lock.
        let rejected: Vec<String> = shared.update_collect_offers(peer_text.as_deref());
        if !rejected.is_empty() {
            if let Ok(mut waiters) = shared.offer_waiters.lock() {
                for session in &rejected {
                    if let Some(waiter) = waiters.remove(session) {
                        let _ = waiter.send(false);
                    }
                }
            }
        }

        // Cancel live outbound sessions for this peer.
        let cancels: Vec<String> = shared
            .live
            .lock()
            .map_err(|_| "live state".to_owned())?
            .transfers
            .iter()
            .filter(|view| {
                view.direction == "send"
                    && (view.state == "active" || view.state == "paused")
                    && peer_text.as_deref().is_none_or(|peer| view.peer_id == peer)
            })
            .map(|view| view.session_id.clone())
            .collect();
        for session in &cancels {
            let command = shared
                .send_commands
                .lock()
                .map_err(|_| "send state poisoned".to_owned())?
                .get(session)
                .cloned();
            if let Some(sender) = command {
                let _ = sender.send(SessionCommand::Cancel);
            }
            shared.update_transfer(session, |view| view.state = "cancelled".to_owned());
        }
        if let Some(peer_text) = peer_text.as_deref() {
            // Drop terminal rows from the live list so a cleared conversation
            // does not surface them again until a new transfer starts.
            shared.update(|live| {
                live.transfers
                    .retain(|view| view.peer_id != peer_text || view.state == "active");
            });
        } else {
            shared.update(|live| live.transfers.clear());
        }

        let cleared = shared
            .store
            .lock()
            .map_err(|_| "trust store poisoned".to_owned())?
            .clear_transfers(peer)
            .map_err(|error| error.to_string())?;
        Ok(json!({ "cleared": cleared, "rejected": rejected.len() }))
    }
}

impl Shared {
    /// Remove and return pending offer session ids for a peer (or all).
    fn update_collect_offers(&self, peer: Option<&str>) -> Vec<String> {
        let Ok(mut live) = self.live.lock() else {
            return Vec::new();
        };
        let mut removed = Vec::new();
        live.offers.retain(|offer| {
            let matches = peer.is_none_or(|peer| offer.peer_id == peer);
            if matches {
                removed.push(offer.session_id.clone());
                false
            } else {
                true
            }
        });
        removed
    }
}

fn snapshot_value(shared: &Arc<Shared>) -> Result<Value, String> {
    // Take the settings snapshot before the live lock so the order stays
    // settings -> live, matching the rest of the node.
    let (name, receive_dir, auto_accept, max_threads, transfer_profile, conflict) = {
        let settings = shared.settings.lock().map_err(|_| "settings".to_owned())?;
        (
            settings.device_name.clone(),
            settings.receive_dir.display().to_string(),
            settings.auto_accept,
            settings.max_threads,
            settings.transfer_profile.clone(),
            conflict_str(settings.conflict),
        )
    };
    let auto_select_routes = shared
        .routes
        .lock()
        .map(|book| book.auto_select())
        .unwrap_or(true);
    let chat_revision = shared.chat_revision.load(Ordering::Relaxed);
    let mut chat_unread = serde_json::Map::new();
    if let Ok(store) = shared.store.lock() {
        if let Ok(counts) = store.unread_counts() {
            for (peer, count) in counts {
                chat_unread.insert(bytes_hex(&peer), json!(count));
            }
        }
    }
    let live = shared.live.lock().map_err(|_| "live state".to_owned())?;
    let fingerprint = hex_fingerprint(shared.identity.fingerprint());
    let device_id = bytes_hex(&shared.identity.device_id());
    // Never report a stale row as online: if the discovery thread stalls or a
    // peer goes quiet, the snapshot itself enforces the presence cutoff.
    let snapshot_now = now_unix();
    let peers: Vec<PeerView> = live
        .peers
        .iter()
        .cloned()
        .map(|mut peer| {
            if peer.online
                && peer
                    .last_seen
                    .is_some_and(|seen| snapshot_now.saturating_sub(seen) > PRESENCE_OFFLINE_SECS)
            {
                peer.online = false;
            }
            peer
        })
        .collect();
    Ok(json!({
        "running": shared.running.load(Ordering::Relaxed),
        "status": {
            "device_id": device_id,
            "fingerprint": fingerprint,
            "name": name,
            "platform": platform_str(platform_from_os()),
            "port": live.actual_port,
            "receive_dir": receive_dir,
            "auto_accept": auto_accept,
            "max_threads": max_threads,
            "transfer_profile": transfer_profile,
            "auto_select_routes": auto_select_routes,
            "conflict": conflict,
            "started_at": live.started_at,
            "interfaces": local_addresses()
                .into_iter()
                .filter(|addr| !addr.is_loopback())
                .map(|addr| addr.to_string())
                .collect::<Vec<_>>(),
            // Interface names, link kinds and metadata for the connection
            // centre. Kept beside `interfaces` so older clients still work.
            "links": sparkdrop_net::local_links(),
        },
        "peers": &peers,
        "transfers": &live.transfers,
        "offers": &live.offers,
        "pairing": &live.pairing,
        "probe": &live.probe,
        "bench": &live.bench,
        "warnings": &live.warnings,
        "chat_revision": chat_revision,
        "chat_unread": chat_unread,
    }))
}

fn chat_record_json(record: &ChatRecord) -> Value {
    json!({
        "message_id": bytes_hex(&record.message_id),
        "peer_id": bytes_hex(&record.peer_id),
        "direction": record.direction.as_str(),
        "sent_at": record.sent_at,
        "received_at": record.received_at,
        "local_at": record.local_at,
        "text": record.text,
        "status": record.status,
        "attachments": record.attachments.iter().map(|attachment| json!({
            "name": attachment.name,
            "size": attachment.size,
            "kind": attachment.kind,
            "transfer_id": attachment.transfer_id,
        })).collect::<Vec<_>>(),
    })
}

fn chat_peer_filter(value: &Value) -> Result<Option<[u8; 16]>, String> {
    match value.get("peer").and_then(Value::as_str) {
        Some(peer) if !peer.trim().is_empty() => parse_device_id(peer)
            .map(Some)
            .map_err(|_| "peer must be 32 hex characters".to_owned()),
        _ => Ok(None),
    }
}

fn progress_total(progresses: &[Progress], skipped: u64) -> u64 {
    progresses
        .iter()
        .map(|progress| progress.load(Ordering::Relaxed))
        .sum::<u64>()
        .saturating_add(skipped)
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
    // Serialize the whole trust + address + row update with discovery ticks so
    // a tick cannot rebuild rows from the old store between the two steps.
    let Ok(_refresh_guard) = shared.refresh_lock.lock() else {
        return;
    };
    save_paired_locked(shared, peer);
}

/// Inner pairing save; the caller holds `Shared::refresh_lock`.
fn save_paired_locked(shared: &Arc<Shared>, peer: &sparkdrop_net::PairedPeer) {
    let id = bytes_hex(&peer.device_id);
    // If discovery already sees the peer, keep its current addresses and mark
    // the live row trusted in the same step. Pairing itself runs on an
    // ephemeral port, so discovery is the source of transfer addresses; doing
    // this immediately (and refreshing rows before returning) avoids a window
    // where the trusted row exists without a usable address.
    let live_row = shared
        .live
        .lock()
        .ok()
        .and_then(|live| live.peers.iter().find(|item| item.id == id).cloned());
    let live_addresses: Vec<StoredAddress> = live_row
        .as_ref()
        .filter(|row| row.online)
        .map(|row| row.addresses.iter().map(stored_from_view).collect())
        .unwrap_or_default();
    let now = now_unix();
    {
        let Ok(store) = shared.store.lock() else {
            return;
        };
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
        if !live_addresses.is_empty() {
            device.addresses = live_addresses.clone();
        }
        if let Err(error) = store.upsert(&device) {
            shared.push_warning(format!("trust store: {error}"));
        }
        if !live_addresses.is_empty() {
            if let Err(error) = store.set_addresses(peer.device_id, &live_addresses) {
                shared.push_warning(format!("trust store addresses: {error}"));
            }
        }
    }
    shared.update(|live| {
        if let Some(view) = live.peers.iter_mut().find(|item| item.id == id) {
            view.trusted = true;
            view.name = peer.name.clone();
            view.platform = platform_str(peer.platform).to_owned();
            view.fingerprint = Some(hex_fingerprint(peer.fingerprint));
        }
    });
    // Rebuild rows from the updated trust store immediately so the UI and
    // send resolution see the paired state without waiting for the next tick.
    refresh_from_discovery_locked(shared, None);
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
                    session.tick().await;
                    let peers = session.peers();
                    refresh_from_discovery(&shared, Some(&peers));
                    tokio::time::sleep(Duration::from_millis(500)).await;
                }
            });
        })
        .ok();
}

/// Resolve the monotonic instant of the last evidence of life for `id`.
///
/// Discovery/probe code records real evidence in `presence_evidence`. Rows
/// restored from persisted state or placed by tests may only have a unix
/// timestamp; derive a monotonic fallback from it without caching it.
fn evidence_for(
    shared: &Shared,
    id: &str,
    row_last_seen: Option<i64>,
    now: i64,
    now_instant: Instant,
) -> Option<Instant> {
    if let Ok(map) = shared.presence_evidence.lock() {
        if let Some(instant) = map.get(id) {
            return Some(*instant);
        }
    }
    row_last_seen.map(|seen| {
        let age = u64::try_from(now.saturating_sub(seen)).unwrap_or(0);
        now_instant
            .checked_sub(Duration::from_secs(age))
            .unwrap_or(now_instant)
    })
}

fn evidence_age_secs(evidence: Option<Instant>, now_instant: Instant) -> i64 {
    evidence.map_or(i64::MAX, |instant| {
        i64::try_from(now_instant.saturating_duration_since(instant).as_secs()).unwrap_or(i64::MAX)
    })
}

fn unix_from_age(now: i64, age: i64) -> i64 {
    now.saturating_sub(age)
}

/// Rebuild the peer rows from a discovery snapshot.
///
/// `discovered == None` means "refresh without a snapshot" (startup, trust
/// changes, probe completion). Existing rows are preserved so devices do not
/// blink offline until the next discovery tick.
///
/// Presence is driven by the *actual* last announce time of each peer, not by
/// when the row was last refreshed:
///
/// * heard within `PRESENCE_TTL` -> `online`, `last_seen` = last announce;
/// * silent for `PRESENCE_VERIFY_AFTER_SECS` -> a pinned TLS + PING/PONG probe
///   confirms the exact device is still alive (multicast loss and stale IPs no
///   longer flip it online or offline incorrectly);
/// * silent for `PRESENCE_OFFLINE_SECS` (or a failed probe) -> offline.
///
/// Unpaired guests are never persisted; once they fail the cutoff they are
/// dropped from the list.
fn refresh_from_discovery(shared: &Arc<Shared>, discovered: Option<&[DiscoveredPeer]>) {
    let Ok(_refresh_guard) = shared.refresh_lock.lock() else {
        return;
    };
    refresh_from_discovery_locked(shared, discovered);
}

/// Inner row rebuild; the caller holds `Shared::refresh_lock`.
fn refresh_from_discovery_locked(shared: &Arc<Shared>, discovered: Option<&[DiscoveredPeer]>) {
    let previous_peers: Vec<PeerView> = shared
        .live
        .lock()
        .map(|live| live.peers.clone())
        .unwrap_or_default();
    let snapshot_provided = discovered.is_some();
    let discovered = discovered.unwrap_or(&[]);
    let trusted = shared
        .store
        .lock()
        .map(|store| store.list().unwrap_or_default())
        .unwrap_or_default();
    let now_instant = Instant::now();
    let now = now_unix();
    let links = local_links();
    let clock = now_instant;
    let mut persist: Vec<([u8; 16], Vec<StoredAddress>)> = Vec::new();
    let mut seen_updates: Vec<([u8; 16], i64)> = Vec::new();
    let mut peers: Vec<PeerView> = Vec::new();
    {
        let Ok(mut book) = shared.routes.lock() else {
            return;
        };
        for peer in discovered {
            let record = trusted.iter().find(|item| item.device_id == peer.device_id);
            let id = bytes_hex(&peer.device_id);
            // A failed identity probe taints every discovery record that was
            // observed up to the start of that probe. Without this, the
            // discovery table's 5 s freshness window could revive the row for
            // a second or two after the device already left.
            let failed_at = shared
                .presence_failures
                .lock()
                .ok()
                .and_then(|map| map.get(&id).copied());
            if let Some(failed_at) = failed_at {
                if peer.last_seen <= failed_at {
                    continue;
                }
                if let Ok(mut map) = shared.presence_failures.lock() {
                    map.remove(&id);
                }
            }
            let base = peer_address_views(peer, &links);
            let route_list = routes_from_views(&base, &links);
            let existing = previous_peers.iter().find(|item| item.id == id);
            // A fresh announcement whose primary address changed means the
            // peer may have re-joined on a new DHCP lease (or restarted its
            // listener). Measurements for the old address must not outrank
            // the newly announced route and send to a stale host.
            if let Some(existing) = existing {
                let old_primary = existing
                    .addresses
                    .first()
                    .map(|address| (address.host.as_str(), address.port));
                let new_primary = base
                    .first()
                    .map(|address| (address.host.as_str(), address.port));
                if old_primary.is_some() && old_primary != new_primary {
                    book.forget(&routes_from_views(&existing.addresses, &links));
                }
            }
            let addresses = apply_ranked(base, &book.ranked(&id, &route_list, clock));
            let recommendation = book.recommendation(&id, &route_list, clock);
            // Record monotonic evidence and never move it backwards when a
            // delayed duplicate announce or mDNS resolve arrives after a probe.
            let evidence = if let Ok(mut map) = shared.presence_evidence.lock() {
                let entry = map.entry(id.clone()).or_insert(peer.last_seen);
                if peer.last_seen > *entry {
                    *entry = peer.last_seen;
                }
                *entry
            } else {
                peer.last_seen
            };
            // Report the real last-announce time instead of "now" on every
            // tick, so "seen X ago" stays truthful even for online rows.
            let age = evidence_age_secs(Some(evidence), now_instant);
            let seen = unix_from_age(now, age);
            if let Some(record) = record {
                let stored = addresses.iter().map(stored_from_view).collect::<Vec<_>>();
                if !stored.is_empty() && stored != record.addresses {
                    persist.push((peer.device_id, stored));
                }
                let stale = record
                    .last_seen
                    .is_none_or(|value| now.saturating_sub(value) >= LAST_SEEN_PERSIST_SECS);
                if stale {
                    seen_updates.push((peer.device_id, seen));
                }
            }
            let address = addresses.first().map(PeerAddressView::address);
            peers.push(PeerView {
                id,
                name: record.map_or_else(|| peer.name.clone(), |item| item.name.clone()),
                platform: platform_str(
                    record.map_or(peer.platform, |item| platform_from_str(&item.platform)),
                ),
                version: peer.app_version.clone(),
                address,
                addresses,
                fingerprint: peer
                    .fingerprint
                    .map(hex_fingerprint)
                    .or_else(|| record.map(|item| hex_fingerprint(item.fingerprint))),
                trusted: record.is_some(),
                online: true,
                last_seen: Some(seen),
                source: source_str(peer.sources),
                recommendation,
            });
        }
        for record in &trusted {
            let id = bytes_hex(&record.device_id);
            if peers.iter().any(|peer| peer.id == id) {
                continue;
            }
            let existing = previous_peers.iter().find(|peer| peer.id == id);
            if let Some(existing) = existing {
                let evidence = evidence_for(shared, &id, existing.last_seen, now, now_instant);
                let age = evidence_age_secs(evidence, now_instant);
                let alive = existing.online && age <= PRESENCE_OFFLINE_SECS;
                if !snapshot_provided {
                    let mut kept = existing.clone();
                    kept.trusted = true;
                    kept.name = record.name.clone();
                    peers.push(kept);
                    continue;
                }
                if alive {
                    let mut kept = existing.clone();
                    kept.trusted = true;
                    kept.name = record.name.clone();
                    if evidence.is_some() {
                        kept.last_seen = Some(unix_from_age(now, age));
                    }
                    if age >= PRESENCE_VERIFY_AFTER_SECS {
                        schedule_presence_check(shared, &kept);
                    }
                    peers.push(kept);
                    continue;
                }
                let evidence_unix = evidence.map(|_| unix_from_age(now, age));
                let offline_last = match (evidence_unix.or(existing.last_seen), record.last_seen) {
                    (Some(left), Some(right)) => Some(left.max(right)),
                    (Some(left), None) => Some(left),
                    (None, right) => right,
                };
                if existing.online {
                    // Report the moment the device was really last heard,
                    // and persist it so "last seen" survives a restart.
                    seen_updates.push((record.device_id, offline_last.unwrap_or(now)));
                    // Old measurements belong to a connection that is gone;
                    // keep them from pulling a re-joined peer back to a stale
                    // (possibly reassigned) address.
                    book.forget(&routes_from_views(&existing.addresses, &links));
                }
                let mut offline = existing.clone();
                offline.trusted = true;
                offline.name = record.name.clone();
                offline.online = false;
                offline.last_seen = offline_last;
                // Keep the stored address list usable even while offline.
                if offline.addresses.is_empty() {
                    let base: Vec<PeerAddressView> =
                        record.addresses.iter().map(stored_address_view).collect();
                    let route_list = routes_from_views(&base, &links);
                    offline.addresses = apply_ranked(base, &book.ranked(&id, &route_list, clock));
                    offline.address = offline.addresses.first().map(PeerAddressView::address);
                }
                peers.push(offline);
                continue;
            }
            let base: Vec<PeerAddressView> =
                record.addresses.iter().map(stored_address_view).collect();
            let route_list = routes_from_views(&base, &links);
            let addresses = apply_ranked(base, &book.ranked(&id, &route_list, clock));
            let recommendation = book.recommendation(&id, &route_list, clock);
            let address = addresses.first().map(PeerAddressView::address);
            peers.push(PeerView {
                id,
                name: record.name.clone(),
                platform: record.platform.clone(),
                version: String::new(),
                address,
                addresses,
                fingerprint: Some(hex_fingerprint(record.fingerprint)),
                trusted: true,
                online: false,
                last_seen: record.last_seen,
                source: "trusted".to_owned(),
                recommendation,
            });
        }
        // Preserve unpaired guests through discovery gaps while they still
        // answer a presence check. They are never persisted; once the cutoff
        // expires or the check fails they disappear.
        for peer in &previous_peers {
            if peers.iter().any(|item| item.id == peer.id) {
                continue;
            }
            if !peer.online {
                continue;
            }
            if !snapshot_provided {
                peers.push(peer.clone());
                continue;
            }
            let evidence = evidence_for(shared, &peer.id, peer.last_seen, now, now_instant);
            let age = evidence_age_secs(evidence, now_instant);
            if age <= PRESENCE_OFFLINE_SECS {
                let mut kept = peer.clone();
                if evidence.is_some() {
                    kept.last_seen = Some(unix_from_age(now, age));
                }
                if age >= PRESENCE_VERIFY_AFTER_SECS {
                    schedule_presence_check(shared, &kept);
                }
                peers.push(kept);
            } else {
                book.forget(&routes_from_views(&peer.addresses, &links));
            }
        }
    }
    peers.sort_by(|left, right| {
        right
            .online
            .cmp(&left.online)
            .then(right.trusted.cmp(&left.trusted))
            .then(left.name.to_lowercase().cmp(&right.name.to_lowercase()))
    });
    // Bound the monotonic evidence maps: drop evidence for rows that no longer
    // exist, and expire failed-probe markers once every stale discovery record
    // they suppressed must already have aged out of the discovery table.
    let active_ids: HashSet<&str> = peers.iter().map(|peer| peer.id.as_str()).collect();
    if let Ok(mut evidence) = shared.presence_evidence.lock() {
        evidence.retain(|id, _| active_ids.contains(id.as_str()));
    }
    if let Ok(mut failures) = shared.presence_failures.lock() {
        failures.retain(|_, failed_at| {
            now_instant.saturating_duration_since(*failed_at) <= PRESENCE_FAILURE_RETENTION
        });
    }
    shared.update(|live| live.peers = peers);
    if !persist.is_empty() {
        if let Ok(store) = shared.store.lock() {
            for (device_id, addresses) in persist {
                let _ = store.set_addresses(device_id, &addresses);
            }
        }
    }
    if !seen_updates.is_empty() {
        if let Ok(store) = shared.store.lock() {
            for (device_id, seen) in seen_updates {
                let _ = store.mark_seen(device_id, seen);
            }
        }
    }
    maybe_probe(shared);
}

/// Confirm that a peer that stopped announcing is still the same live device.
///
/// Probes run concurrently against every candidate address within one shared
/// budget. Each probe completes a mutual TLS handshake pinned to the expected
/// fingerprint and a `PING`/`PONG` round trip: a stale IP reassigned to another
/// host fails the fingerprint check instead of keeping a departed device online.
fn schedule_presence_check(shared: &Arc<Shared>, peer: &PeerView) {
    if peer.addresses.is_empty() {
        return;
    }
    let Some(expected) = peer
        .fingerprint
        .as_deref()
        .and_then(|text| parse_fingerprint(text).ok())
    else {
        // Without a pinned identity a reachable port proves nothing about
        // which device is listening. Let the row age out honestly.
        return;
    };
    let Ok(mut checks) = shared.presence_checks.lock() else {
        return;
    };
    if !checks.insert(peer.id.clone()) {
        return;
    }
    drop(checks);
    let runtime = shared.runtime.clone();
    let shared = Arc::clone(shared);
    let id = peer.id.clone();
    let identity = shared.identity.clone();
    let addresses: Vec<(String, u16)> = peer
        .addresses
        .iter()
        .map(|address| (address.host.clone(), address.port))
        .collect();
    let address_views = peer.addresses.clone();
    let started = Instant::now();
    runtime.spawn(async move {
        let reachable = any_address_verified(&addresses, &identity, expected).await;
        let finished = Instant::now();
        let now = now_unix();
        if reachable {
            if let Ok(mut map) = shared.presence_evidence.lock() {
                let entry = map.entry(id.clone()).or_insert(finished);
                if finished > *entry {
                    *entry = finished;
                }
            }
            if let Ok(mut failures) = shared.presence_failures.lock() {
                failures.remove(&id);
            }
        }
        let mut evidence = None;
        let mut became_offline = false;
        shared.update(|live| {
            // Re-check evidence under the same update so a discovery announce
            // that landed while the probe was finishing cannot be overwritten
            // by a stale failure result.
            let newer_evidence = shared
                .presence_evidence
                .lock()
                .ok()
                .and_then(|map| map.get(&id).copied())
                .is_some_and(|instant| instant > started);
            if let Some(row) = live.peers.iter_mut().find(|item| item.id == id) {
                if reachable {
                    row.online = true;
                    row.last_seen = Some(row.last_seen.map_or(now, |seen| seen.max(now)));
                    evidence = row.last_seen;
                } else if !newer_evidence {
                    if let Ok(mut failures) = shared.presence_failures.lock() {
                        failures.insert(id.clone(), started);
                    }
                    if row.online {
                        // No announce or successful probe arrived while this
                        // check was running: the device is gone.
                        row.online = false;
                        became_offline = true;
                        evidence = row.last_seen;
                    }
                }
            } else if !reachable && !newer_evidence {
                if let Ok(mut failures) = shared.presence_failures.lock() {
                    failures.insert(id.clone(), started);
                }
            }
        });
        if became_offline {
            forget_route_learning(&shared, &address_views);
        }
        // Keep "last seen" accurate across restarts even when the last
        // evidence came from the probe instead of an announce.
        if let (Some(seen), Ok(device_id)) = (evidence, parse_device_id(&id)) {
            if let Ok(store) = shared.store.lock() {
                let _ = store.mark_seen(device_id, seen);
            }
        }
        if let Ok(mut checks) = shared.presence_checks.lock() {
            checks.remove(&id);
        }
    });
}

/// Forget route measurements for addresses that are no longer live.
fn forget_route_learning(shared: &Arc<Shared>, addresses: &[PeerAddressView]) {
    if addresses.is_empty() {
        return;
    }
    let routes = routes_from_views(addresses, &local_links());
    if let Ok(mut book) = shared.routes.lock() {
        book.forget(&routes);
    }
}

/// Probe every candidate address concurrently within one shared budget.
async fn any_address_verified(
    addresses: &[(String, u16)],
    identity: &Identity,
    expected: [u8; 32],
) -> bool {
    if addresses.is_empty() {
        return false;
    }
    let mut probes = tokio::task::JoinSet::new();
    for (host, port) in addresses.iter().cloned() {
        let identity = identity.clone();
        probes.spawn(async move {
            verify_peer_identity(&host, port, &identity, expected, PRESENCE_CHECK_TIMEOUT).await
        });
    }
    let deadline = tokio::time::Instant::now() + PRESENCE_CHECK_TIMEOUT;
    loop {
        let remaining = deadline.saturating_duration_since(tokio::time::Instant::now());
        if remaining.is_zero() {
            break;
        }
        match tokio::time::timeout(remaining, probes.join_next()).await {
            Ok(Some(Ok(true))) => {
                probes.abort_all();
                return true;
            }
            Ok(Some(_)) => {}
            Ok(None) | Err(_) => break,
        }
    }
    false
}
/// Recompute one peer's rows after a user override without waiting for the
/// next discovery tick.
fn rerank_peer(shared: &Arc<Shared>, id: &str) {
    let addresses = shared
        .live
        .lock()
        .ok()
        .and_then(|live| {
            live.peers
                .iter()
                .find(|peer| peer.id == id)
                .map(|peer| peer.addresses.clone())
        })
        .unwrap_or_default();
    if addresses.is_empty() {
        return;
    }
    let links = local_links();
    let routes = routes_from_views(&addresses, &links);
    let clock = Instant::now();
    let (ranked, recommendation) = match shared.routes.lock() {
        Ok(book) => (
            apply_ranked(addresses, &book.ranked(id, &routes, clock)),
            book.recommendation(id, &routes, clock),
        ),
        Err(_) => return,
    };
    shared.update(|live| {
        if let Some(peer) = live.peers.iter_mut().find(|peer| peer.id == id) {
            peer.address = ranked.first().map(PeerAddressView::address);
            peer.addresses = ranked;
            peer.recommendation = recommendation;
        }
    });
}

fn route_view(route: &RouteCandidate, mbps: Option<f64>, rtt_ms: Option<u32>) -> RouteView {
    let links = local_links();
    RouteView {
        kind: route.kind.as_str().to_owned(),
        address: route.peer.to_string(),
        interface: links
            .iter()
            .find(|link| link.address == route.local_ip)
            .map(|link| link.interface.clone()),
        mbps,
        rtt_ms,
    }
}

/// Copy ranking measurements onto the UI rows and order them like the routes.
fn apply_ranked(base: Vec<PeerAddressView>, ranked: &[routes::RankedView]) -> Vec<PeerAddressView> {
    let mut result = Vec::with_capacity(base.len());
    for view in ranked {
        let Some(mut address) = base
            .iter()
            .find(|address| {
                format!("{}|{}|{}", address.kind, address.host, address.port) == view.key
            })
            .cloned()
        else {
            continue;
        };
        address.score = view.score;
        address.measured = view.measured;
        address.recommended = view.recommended;
        address.fastest = view.fastest;
        address.most_stable = view.most_stable;
        address.cooling = view.cooling;
        address.pinned = view.pinned;
        address.rtt_ms = view.stats.rtt_ms;
        address.mbps = view
            .stats
            .throughput_bps
            .map(|bps| bps as f64 / 1_000_000.0);
        address.note = view.cooling.then(|| "unreachable".to_owned());
        result.push(address);
    }
    for address in base {
        if !result
            .iter()
            .any(|item| item.host == address.host && item.port == address.port)
        {
            result.push(address);
        }
    }
    result
}

/// Run a scoring probe in the background when a peer has several paths and the
/// last measurement is stale. The UI never waits for this; it only changes the
/// next recommendation.
fn maybe_probe(shared: &Arc<Shared>) {
    if shared.probe_running.swap(true, Ordering::AcqRel) {
        return;
    }
    let busy = shared
        .live
        .lock()
        .map(|live| {
            live.transfers
                .iter()
                .any(|view| matches!(view.state.as_str(), "active" | "paused"))
        })
        .unwrap_or(true);
    if busy {
        shared.probe_running.store(false, Ordering::Release);
        return;
    }

    let peer = shared.live.lock().ok().and_then(|live| {
        live.peers
            .iter()
            .find(|peer| peer.online && peer.addresses.len() >= 2 && peer.fingerprint.is_some())
            .map(|peer| {
                (
                    peer.id.clone(),
                    peer.name.clone(),
                    peer.fingerprint.clone().unwrap_or_default(),
                    peer.addresses.clone(),
                )
            })
    });
    let Some((peer_id, peer_name, fingerprint_text, addresses)) = peer else {
        shared.probe_running.store(false, Ordering::Release);
        return;
    };
    let Ok(fingerprint) = parse_fingerprint(&fingerprint_text) else {
        shared.probe_running.store(false, Ordering::Release);
        return;
    };
    let links = local_links();
    let routes = routes_from_views(&addresses, &links);
    let now = Instant::now();
    let needs = shared
        .routes
        .lock()
        .map(|book| book.needs_probe(&routes, now))
        .unwrap_or(false);
    if !needs {
        shared.probe_running.store(false, Ordering::Release);
        return;
    }
    let routes: Vec<RouteCandidate> = routes.into_iter().take(MAX_PROBE_ROUTES).collect();
    shared.update(|live| {
        live.probe = Some(ProbeView {
            state: "running".to_owned(),
            peer_id: peer_id.clone(),
            peer_name: peer_name.clone(),
            bytes: PROBE_BYTES,
            elapsed_ms: 0,
            bytes_per_second: 0,
            error: None,
            route_kind: None,
            route_address: None,
            scored: true,
        });
    });
    let shared_task = Arc::clone(shared);
    shared.runtime.spawn(async move {
        probe_pass(
            &shared_task,
            peer_id,
            peer_name,
            fingerprint,
            routes,
            PROBE_BYTES,
            PROBE_BUDGET,
            SCORE_PROBE_TIMEOUT,
        )
        .await;
        shared_task.probe_running.store(false, Ordering::Release);
    });
}

/// Probe candidates sequentially and attribute each result to its route.
#[allow(clippy::too_many_arguments)]
async fn probe_pass(
    shared: &Arc<Shared>,
    peer_id: String,
    peer_name: String,
    fingerprint: [u8; 32],
    routes: Vec<RouteCandidate>,
    bytes: u64,
    budget: Duration,
    route_timeout: Duration,
) {
    let identity = shared.identity.clone();
    let started = Instant::now();
    let mut best: Option<(sparkdrop_net::ProbeReport, RouteCandidate)> = None;
    let mut last_error: Option<String> = None;
    for route in routes {
        let remaining = budget.saturating_sub(started.elapsed());
        if remaining.is_zero() {
            break;
        }
        let limit = route_timeout.min(remaining);
        let result =
            probe_route_with_timeout(&route, &identity, Some(fingerprint), bytes, limit).await;
        let finished = Instant::now();
        if let Ok(mut book) = shared.routes.lock() {
            book.mark_probed(&route, finished);
            match &result {
                Ok(report) => {
                    let rtt = u32::try_from(report.elapsed.as_millis()).unwrap_or(u32::MAX);
                    book.observe(&route, rtt, Some(report.bytes_per_second()), finished);
                }
                Err(_) => book.fail(&route, finished),
            }
        }
        match result {
            Ok(report) => {
                if best.as_ref().is_none_or(|(current, _)| {
                    report.bytes_per_second() > current.bytes_per_second()
                }) {
                    best = Some((report, route));
                }
            }
            Err(error) => {
                last_error = Some(error.to_string());
                if !error.is_retryable() {
                    break;
                }
            }
        }
    }
    let elapsed_ms = u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX);
    shared.update(|live| {
        live.probe = Some(match best {
            Some((report, route)) => ProbeView {
                state: "done".to_owned(),
                peer_id,
                peer_name,
                bytes: report.bytes,
                elapsed_ms,
                bytes_per_second: report.bytes_per_second(),
                error: None,
                route_kind: Some(route.kind.as_str().to_owned()),
                route_address: Some(route.peer.to_string()),
                scored: true,
            },
            None => ProbeView {
                state: "failed".to_owned(),
                peer_id,
                peer_name,
                bytes,
                elapsed_ms,
                bytes_per_second: 0,
                error: last_error.or_else(|| Some("no route answered".to_owned())),
                route_kind: None,
                route_address: None,
                scored: true,
            },
        });
    });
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
    if source.contains(DiscoverySource::UNICAST) {
        parts.push("unicast");
    }
    if parts.is_empty() {
        "unknown".to_owned()
    } else {
        parts.join("+")
    }
}

async fn receive_loop(shared: Arc<Shared>, listener: TcpListener) {
    let (settings, identity) = {
        let settings = shared.settings.lock().expect("settings").clone();
        (settings, shared.identity.clone())
    };
    let limiter = Arc::new(ConnectionLimiter::new());
    let accept: AcceptSessionFn = {
        let shared = Arc::clone(&shared);
        Arc::new(move |offer, fingerprint| accept_inbound(&shared, offer, fingerprint))
    };
    let on_outcome: InboundOutcomeFn = {
        let shared = Arc::clone(&shared);
        Arc::new(move |outcome| handle_inbound_outcome(&shared, outcome))
    };
    let on_chat: ChatCallback = {
        let shared = Arc::clone(&shared);
        Arc::new(move |fingerprint, message| handle_inbound_chat(&shared, fingerprint, message))
    };
    let live_settings = Arc::clone(&shared);
    let out_dir_provider: Arc<dyn Fn() -> PathBuf + Send + Sync> = Arc::new(move || {
        live_settings
            .settings
            .lock()
            .map(|settings| settings.receive_dir.clone())
            .unwrap_or_else(|_| default_receive_dir())
    });
    let options = Arc::new(InboundOptions {
        device_name: settings.device_name,
        out_dir: settings.receive_dir,
        out_dir_provider: Some(out_dir_provider),
        conflict: settings.conflict,
        max_bytes: settings.max_bytes,
        max_items: DEFAULT_MAX_ITEMS,
        limiter: Some(limiter),
        accept,
        on_outcome,
        on_chat: Some(on_chat),
    });
    serve_incoming(&listener, &identity, options, Arc::clone(&shared.running)).await;
}

/// Decide whether an inbound offer is accepted and build its per-session
/// callbacks. Runs on a blocking thread because the user prompt may wait.
fn accept_inbound(
    shared: &Arc<Shared>,
    offer: &Offer,
    fingerprint: [u8; 32],
) -> Option<AcceptedSession> {
    let auto_accept = shared
        .settings
        .lock()
        .map(|settings| settings.auto_accept)
        .unwrap_or(false);
    let trusted = peer_is_trusted(shared, fingerprint);
    // Auto-accept is a trust-store privilege. A discovered but unpaired sender
    // still gets the normal accept prompt.
    if !(auto_accept && trusted) && !confirm_offer(shared, offer, fingerprint) {
        return None;
    }
    let session = hex_session(&offer.session_id);
    let progress: Progress = Arc::new(AtomicU64::new(0));
    let (command_tx, command_rx) = tokio_mpsc::unbounded_channel::<SessionCommand>();
    if let Ok(mut commands) = shared.inbound_commands.lock() {
        commands.insert(session.clone(), command_tx);
    }
    begin_receive(shared, offer, Arc::clone(&progress), fingerprint);

    let on_file: sparkdrop_net::FileCallback = {
        let shared = Arc::clone(shared);
        let session = session.clone();
        Arc::new(move |event: FileEvent| {
            let status = file_status_str(event.status).to_owned();
            let file_id = u64::from(event.file_id);
            let root = event
                .path
                .split(['/', '\\'])
                .find(|segment| !segment.is_empty())
                .map(str::to_owned);
            shared.update_transfer(&session, |view| {
                if let Some(existing) = view.files.iter_mut().find(|file| file.file_id == file_id) {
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
                if let Some(root) = root {
                    if view.roots.len() < MAX_TRANSFER_ROOTS && !view.roots.contains(&root) {
                        view.roots.push(root);
                    }
                }
            });
        })
    };
    Some(AcceptedSession {
        progress,
        on_file: Some(on_file),
        commands: Some(Arc::new(tokio::sync::Mutex::new(command_rx))),
    })
}

/// Deliver the final outcome of an inbound session back into the live view,
/// history and media records.
fn handle_inbound_outcome(shared: &Arc<Shared>, outcome: InboundOutcome) {
    let session = hex_session(&outcome.session_id);
    if let Ok(mut commands) = shared.inbound_commands.lock() {
        commands.remove(&session);
    }
    match outcome.result {
        Ok(report) => {
            let peer_id = bytes_hex(&device_id_from_fp(report.peer_fingerprint));
            let peer_name = peer_display_name(shared, report.peer_fingerprint);
            shared.update_transfer(&session, |view| {
                view.state = "completed".to_owned();
                view.bytes_total = view.bytes_total.max(report.bytes);
                view.bytes_done = view.bytes_total;
                view.files_total = view.files_total.max(report.files);
                view.files_done = view.files_total;
                let seconds = now_unix_ms().saturating_sub(view.started_at) as f64 / 1000.0;
                view.speed_bps = if seconds > 0.0 {
                    (report.bytes as f64 / seconds) as u64
                } else {
                    view.speed_bps
                };
                view.eta_seconds = None;
                view.stalled = false;
                // One top-level entry means "Open location" can jump
                // straight to the file or folder this session produced;
                // otherwise the shared receive root is the honest answer.
                let base = report.path.display().to_string();
                view.save_path = Some(match view.roots.as_slice() {
                    [root] => Path::new(&base).join(root).display().to_string(),
                    _ => base,
                });
                view.peer_id = peer_id.clone();
                view.peer_name = peer_name.clone();
            });
            let save_path = shared
                .transfer_value(&session, |view| view.save_path.clone())
                .flatten()
                .unwrap_or_else(|| report.path.display().to_string());
            let roots = shared
                .transfer_value(&session, |view| view.roots.clone())
                .unwrap_or_default();
            let mut media_items = collect_media_items(&report.path, &roots);
            if media_items.is_empty() {
                media_items.extend(media_item_from_path(Path::new(&save_path)));
            }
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
            record.save_path = Some(save_path);
            record.finished_at = Some(now_unix());
            record.items = serde_json::to_string(&media_items).ok();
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
            let state = if expected { "cancelled" } else { "failed" };
            let message = error.to_string();
            shared.update_transfer(&session, |view| {
                view.state = state.to_owned();
                view.error = Some(message);
                view.stalled = false;
                view.eta_seconds = None;
            });
            shared.finish_receive(&session, state, Some(state));
            if expected {
                diag_info!("receive session ended without a transfer: {error}");
            } else {
                diag_error!("receive session failed: {error}");
                shared.push_warning(format!("receive: {error}"));
            }
        }
    }
}

/// Validate and persist one incoming authenticated chat message. Only paired
/// devices may send chat.
fn handle_inbound_chat(
    shared: &Arc<Shared>,
    fingerprint: [u8; 32],
    message: ChatMessage,
) -> Result<(), (ErrorCode, String)> {
    if !peer_is_trusted(shared, fingerprint) {
        return Err((
            ErrorCode::REJECTED,
            "pair this device before sending messages".to_owned(),
        ));
    }
    validate_chat_content(&message.text, message.attachments.len())
        .map_err(|reason| (ErrorCode::REJECTED, reason))?;
    let attachments = message
        .attachments
        .into_iter()
        .map(chat_attachment_record)
        .collect::<Result<Vec<_>, String>>()
        .map_err(|reason| (ErrorCode::REJECTED, reason))?;
    let now_ms = i64::try_from(now_unix_ms()).unwrap_or(i64::MAX);
    let sent_at = if message.sent_at > 0 {
        message.sent_at
    } else {
        now_ms
    };
    let record = ChatRecord {
        message_id: message.message_id,
        peer_id: device_id_from_fp(fingerprint),
        direction: ChatDirection::Incoming,
        sent_at,
        received_at: now_unix(),
        local_at: now_ms,
        text: message.text.trim_end().to_owned(),
        status: "delivered".to_owned(),
        attachments,
    };
    let inserted = shared
        .store
        .lock()
        .map_err(|_| (ErrorCode::IO_ERROR, "trust store unavailable".to_owned()))?
        .record_message(&record)
        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
    if inserted {
        shared.bump_chat();
    }
    Ok(())
}

fn validate_chat_content(text: &str, attachment_count: usize) -> Result<(), String> {
    if text.len() > MAX_CHAT_TEXT_BYTES {
        return Err(format!(
            "message is longer than {MAX_CHAT_TEXT_BYTES} bytes"
        ));
    }
    if text.contains('\0') {
        return Err("message contains invalid characters".to_owned());
    }
    if attachment_count > MAX_CHAT_ATTACHMENTS {
        return Err(format!(
            "message has more than {MAX_CHAT_ATTACHMENTS} attachments"
        ));
    }
    if text.trim().is_empty() && attachment_count == 0 {
        return Err("message is empty".to_owned());
    }
    Ok(())
}

fn chat_attachment_record(attachment: ChatAttachment) -> Result<ChatAttachmentRecord, String> {
    let name = attachment.name.trim().to_owned();
    if name.is_empty() || name.len() > 255 || name.chars().any(char::is_control) {
        return Err("attachment name is invalid".to_owned());
    }
    let kind = attachment.kind.trim().to_ascii_lowercase();
    let kind = if matches!(kind.as_str(), "image" | "video" | "audio" | "file") {
        kind
    } else {
        "file".to_owned()
    };
    let transfer_id = attachment.transfer_id.trim().to_owned();
    if transfer_id.len() > 64 || transfer_id.chars().any(char::is_control) {
        return Err("attachment transfer id is invalid".to_owned());
    }
    Ok(ChatAttachmentRecord {
        name,
        size: attachment.size,
        kind,
        transfer_id,
    })
}

/// Pure consent prompt for an inbound offer; the accept callback handles
/// setting up the transfer once the user agrees.
fn confirm_offer(shared: &Arc<Shared>, offer: &Offer, fingerprint: [u8; 32]) -> bool {
    let session = hex_session(&offer.session_id);
    let peer_id = bytes_hex(&device_id_from_fp(fingerprint));
    let view = OfferView {
        session_id: session.clone(),
        name: offer.session_name.clone(),
        peer_id,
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
    accepted
}

/// Create the live transfer view and progress monitor for an accepted offer.
fn begin_receive(shared: &Arc<Shared>, offer: &Offer, progress: Progress, fingerprint: [u8; 32]) {
    let session = hex_session(&offer.session_id);
    let started_at = now_unix_ms();
    let peer_id = bytes_hex(&device_id_from_fp(fingerprint));
    let peer_name = peer_display_name(shared, fingerprint);
    shared.upsert_transfer(TransferView {
        session_id: session.clone(),
        direction: "receive".to_owned(),
        peer_id: peer_id.clone(),
        peer_name: peer_name.clone(),
        state: "active".to_owned(),
        bytes_done: 0,
        bytes_total: offer.estimated_bytes,
        files_done: 0,
        files_total: offer.estimated_items,
        speed_bps: 0,
        eta_seconds: None,
        stalled: false,
        last_progress_at: started_at,
        started_at,
        save_path: None,
        error: None,
        notice: None,
        files: Vec::new(),
        roots: Vec::new(),
        route: None,
    });

    // Open the history row at accept time. A completed receive updates this
    // same row; a dropped or cancelled session closes it as incomplete instead
    // of leaving no history at all (the old completion-only write did exactly
    // that on Android when the process died mid-session).
    let mut record = TransferRecord::new(
        session.clone(),
        device_id_from_fp(fingerprint),
        TransferDirection::Receive,
        now_unix(),
    );
    record.total_bytes = offer.estimated_bytes;
    record.file_count = offer.estimated_items;
    shared.record(&record);
    shared.update(|live| {
        if let Some(view) = live
            .transfers
            .iter_mut()
            .find(|view| view.session_id == session)
        {
            view.peer_id = peer_id;
            view.peer_name = peer_name;
        }
    });

    let shared_for_monitor = Arc::clone(shared);
    let session_for_monitor = session;
    shared.runtime.spawn(async move {
        let mut meter = SpeedMeter::new(Instant::now());
        let mut last_bytes = 0_u64;
        let mut last_progress_at = now_unix_ms();
        loop {
            let done = progress.load(Ordering::Relaxed);
            let sample = meter.observe(Instant::now(), done);
            if done > last_bytes {
                last_bytes = done;
                last_progress_at = now_unix_ms();
            }
            let mut finished = false;
            shared_for_monitor.update_transfer(&session_for_monitor, |view| {
                view.bytes_done = done;
                // A sender that only knew an estimate (or none at all) must not
                // leave the card at "0 KB / 0%": grow the total as bytes land.
                view.bytes_total = view.bytes_total.max(done);
                view.speed_bps = sample.bps;
                view.stalled = sample.stalled;
                view.last_progress_at = last_progress_at;
                view.eta_seconds = eta(done, view.bytes_total, sample.bps, sample.stalled);
                finished = matches!(view.state.as_str(), "completed" | "failed" | "cancelled");
            });
            if finished {
                break;
            }
            tokio::time::sleep(TICK).await;
        }
    });
}
/// Move `bytes` through a local TCP socket bound to `bind`.
///
/// The server acknowledges after draining the payload, so the measured span
/// includes delivery instead of stopping when the last write is enqueued.
async fn bench_loopback(bind: IpAddr, bytes: u64) -> Result<(Duration, u64), String> {
    let listener = TcpListener::bind((bind, 0))
        .await
        .map_err(|error| format!("bind {bind}: {error}"))?;
    let addr = listener
        .local_addr()
        .map_err(|error| format!("local address: {error}"))?;
    let server = tokio::spawn(async move {
        let (mut socket, _) = listener
            .accept()
            .await
            .map_err(|error| format!("accept: {error}"))?;
        let _ = socket.set_nodelay(true);
        let mut buffer = vec![0_u8; 256 * 1024];
        let mut total = 0_u64;
        loop {
            let read = socket
                .read(&mut buffer)
                .await
                .map_err(|error| format!("read: {error}"))?;
            if read == 0 {
                break;
            }
            total = total.saturating_add(read as u64);
        }
        socket
            .write_all(&[1])
            .await
            .map_err(|error| format!("ack: {error}"))?;
        Ok::<u64, String>(total)
    });

    let mut client = TcpStream::connect(addr)
        .await
        .map_err(|error| format!("connect {addr}: {error}"))?;
    let _ = client.set_nodelay(true);
    let chunk = vec![0_u8; 256 * 1024];
    let started = Instant::now();
    let mut remaining = bytes;
    while remaining > 0 {
        let len = remaining.min(chunk.len() as u64) as usize;
        client
            .write_all(&chunk[..len])
            .await
            .map_err(|error| format!("write: {error}"))?;
        remaining -= len as u64;
    }
    client
        .flush()
        .await
        .map_err(|error| format!("flush: {error}"))?;
    // Half-close so the reader sees EOF; the ack still travels back on the
    // same socket.
    client
        .shutdown()
        .await
        .map_err(|error| format!("shutdown: {error}"))?;
    let mut ack = [0_u8; 1];
    client
        .read_exact(&mut ack)
        .await
        .map_err(|error| format!("ack: {error}"))?;
    let elapsed = started.elapsed();
    let received = server
        .await
        .map_err(|error| format!("server task: {error}"))??;
    if received != bytes {
        return Err(format!("loopback delivered {received} of {bytes} bytes"));
    }
    let seconds = elapsed.as_secs_f64().max(0.001);
    let rate = (bytes as f64 / seconds).round() as u64;
    Ok((elapsed, rate))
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

fn eta(done: u64, total: u64, bps: u64, stalled: bool) -> Option<u64> {
    if stalled || total == 0 || done >= total || bps < 100_000 {
        return None;
    }
    let remaining = total - done;
    Some(remaining.saturating_add(bps - 1) / bps)
}

/// Unix time in milliseconds for UI-facing timestamps.
fn now_unix_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_millis() as u64)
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

fn normalize_profile(value: &str) -> Option<String> {
    match value.trim().to_ascii_lowercase().as_str() {
        "" | "auto" => Some("auto".to_owned()),
        "weak_wifi" | "weak-wifi" | "wifi_weak" | "weak" => Some("weak_wifi".to_owned()),
        "fast_lan" | "fast-lan" | "lan" | "fast" => Some("fast_lan".to_owned()),
        "custom" => Some("custom".to_owned()),
        _ => None,
    }
}

/// Stream count and chunk override for a transfer profile.
///
/// `auto` leaves both to the existing adaptive controller. The fixed profiles
/// are deliberately conservative: a weak 2.4 GHz link benefits more from four
/// steady streams than from eight streams fighting for airtime.
fn profile_tuning(profile: &str, max_threads: usize) -> (Option<usize>, Option<usize>) {
    match profile {
        "weak_wifi" => (Some(4), Some(1024 * 1024)),
        "fast_lan" => (Some(8), Some(4 * 1024 * 1024)),
        "custom" => ((2..=8).contains(&max_threads).then_some(max_threads), None),
        _ => (None, None),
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

fn modified_millis(metadata: &std::fs::Metadata) -> Option<i64> {
    metadata
        .modified()
        .ok()
        .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
        .map(|duration| duration.as_millis().min(i64::MAX as u128) as i64)
}

fn media_item_from_path(path: &Path) -> Option<MediaItemRecord> {
    let metadata = std::fs::metadata(path).ok()?;
    let dir = metadata.is_dir();
    Some(MediaItemRecord {
        name: path
            .file_name()
            .map(|name| name.to_string_lossy().into_owned())
            .unwrap_or_else(|| path.display().to_string()),
        path: path.display().to_string(),
        size: if dir { 0 } else { metadata.len() },
        modified_at: modified_millis(&metadata),
        dir,
        external: false,
    })
}

/// Capture the top-level items a receive produced. Only roots are stored so a
/// folder with 100 000 files stays one row; the folder itself is the item.
fn collect_media_items(root: &Path, roots: &[String]) -> Vec<MediaItemRecord> {
    roots
        .iter()
        .take(MAX_TRANSFER_ROOTS)
        .filter_map(|name| media_item_from_path(&root.join(name)))
        .collect()
}

/// Compare a persisted item with what is on disk now.
fn media_item_status(item: &MediaItemRecord) -> &'static str {
    if item.external {
        // SAF/MediaStore destinations cannot be stat'ed from Rust. Keep them
        // treated as available instead of falsely reporting them missing after
        // the app-private staging copy was removed.
        return "ok";
    }
    let Ok(metadata) = std::fs::metadata(&item.path) else {
        return "missing";
    };
    if metadata.is_dir() != item.dir {
        return "modified";
    }
    if item.dir {
        return "ok";
    }
    let time_changed = match (item.modified_at, modified_millis(&metadata)) {
        (Some(before), Some(after)) => before != after,
        _ => false,
    };
    if metadata.len() != item.size || time_changed {
        "modified"
    } else {
        "ok"
    }
}

/// A resolved send/probe target: the preferred address plus every candidate
/// route in preference order.
struct ResolvedTarget {
    addr: PeerAddr,
    routes: Vec<RouteCandidate>,
    fingerprint: [u8; 32],
    peer_id: [u8; 16],
    name: String,
}

fn resolved_target(
    routes: Vec<RouteCandidate>,
    fingerprint: [u8; 32],
    peer_id: [u8; 16],
    name: String,
) -> Result<ResolvedTarget, String> {
    let addr = routes
        .first()
        .ok_or_else(|| format!("no route to {name}"))?
        .peer
        .clone();
    Ok(ResolvedTarget {
        addr,
        routes,
        fingerprint,
        peer_id,
        name,
    })
}

/// Build the UI-facing address list from discovery, deduplicated by host:port
/// and ordered by cold-start preference.
fn peer_address_views(peer: &DiscoveredPeer, links: &[LocalLink]) -> Vec<PeerAddressView> {
    let set = RouteSet::from_addresses(
        peer.addresses.iter().copied(),
        peer.port,
        links,
        peer.sources,
    );
    set.routes()
        .iter()
        .map(|route| peer_address_view(route, links))
        .collect()
}

fn peer_address_view(route: &RouteCandidate, links: &[LocalLink]) -> PeerAddressView {
    PeerAddressView::base(route, links, source_str(route.source))
}

fn stored_address_view(address: &StoredAddress) -> PeerAddressView {
    let host = address.host.clone();
    let port = address.port;
    let kind = address
        .kind
        .clone()
        .unwrap_or_else(|| LinkKind::Unknown.as_str().to_owned());
    let kind_enum = LinkKind::parse(&kind);
    PeerAddressView {
        host,
        port,
        kind,
        interface: address.interface.clone(),
        rtt_ms: address.rtt_ms,
        mbps: address.mbps,
        source: "stored".to_owned(),
        score: 100.0 * kind_enum.prior(),
        measured: address.mbps.is_some() || address.rtt_ms.is_some(),
        recommended: false,
        fastest: false,
        most_stable: false,
        cooling: false,
        pinned: false,
        note: None,
    }
}

fn stored_from_view(address: &PeerAddressView) -> StoredAddress {
    StoredAddress {
        host: address.host.clone(),
        port: address.port,
        kind: Some(address.kind.clone()),
        interface: address.interface.clone(),
        rtt_ms: address.rtt_ms,
        mbps: address.mbps,
    }
}

/// Convert saved/UI address records back into routes, matching each peer
/// address to the local link that can reach it. Saved interface names win when
/// the adapter still exists; otherwise the highest-priority subnet match does.
fn routes_from_views(addresses: &[PeerAddressView], links: &[LocalLink]) -> Vec<RouteCandidate> {
    let mut routes: Vec<RouteCandidate> = Vec::new();
    for address in addresses {
        if routes
            .iter()
            .any(|route| route.peer.host == address.host && route.peer.port == address.port)
        {
            continue;
        }
        let ip = address.host.parse::<IpAddr>().ok();
        let matched = ip.and_then(|ip| {
            let subnet: Vec<&LocalLink> = links
                .iter()
                .filter(|link| link.address.is_ipv4() == ip.is_ipv4() && link.contains(ip))
                .collect();
            address
                .interface
                .as_deref()
                .and_then(|name| subnet.iter().copied().find(|link| link.interface == name))
                .or_else(|| {
                    subnet
                        .into_iter()
                        .max_by(|left, right| left.kind.prior().total_cmp(&right.kind.prior()))
                })
        });
        let local_ip = matched.map_or_else(|| unspecified_for(ip), |link| link.address);
        routes.push(RouteCandidate::new(
            PeerAddr::new(address.host.clone(), address.port),
            local_ip,
            LinkKind::parse(&address.kind),
            DiscoverySource::MANUAL,
        ));
    }
    routes
}

fn routes_for_address(
    addr: &PeerAddr,
    links: &[LocalLink],
    source: DiscoverySource,
) -> Vec<RouteCandidate> {
    match addr.host.parse::<IpAddr>() {
        Ok(ip) => RouteSet::from_addresses([ip], addr.port, links, source)
            .routes()
            .to_vec(),
        Err(_) => vec![RouteCandidate::new(
            addr.clone(),
            IpAddr::V4(Ipv4Addr::UNSPECIFIED),
            LinkKind::Manual,
            source,
        )],
    }
}

fn unspecified_for(address: Option<IpAddr>) -> IpAddr {
    match address {
        Some(IpAddr::V6(_)) => IpAddr::V6(std::net::Ipv6Addr::UNSPECIFIED),
        _ => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
    }
}

/// Resolve a one-off send target from the discovery table.
///
/// Discovery records are not trusted identities, but they are enough to pin
/// the TLS handshake to the certificate the device announced. The receiver
/// remains authoritative: it shows the offer dialog before any file is read.
fn resolve_discovered_target(peers: &[PeerView], peer: &str) -> Result<ResolvedTarget, String> {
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
    let links = local_links();
    let routes = if discovered.addresses.is_empty() {
        let address = discovered
            .address
            .as_deref()
            .ok_or_else(|| format!("peer {} has no address", discovered.name))?;
        let addr = PeerAddr::parse(address).map_err(|error| error.to_string())?;
        routes_for_address(&addr, &links, DiscoverySource::MANUAL)
    } else {
        routes_from_views(&discovered.addresses, &links)
    };
    resolved_target(routes, fingerprint, peer_id, discovered.name.clone())
}

/// Pick the link a QR/manual address should advertise.
///
/// `requested` is the user's "share via" choice; without it the highest-ranked
/// active IPv4 link wins (Ethernet → USB → Wi-Fi Direct → Wi-Fi → hotspot).
fn reachable_link(requested: Option<LinkKind>) -> (String, Option<LinkKind>) {
    let links = local_links();
    let chosen = requested
        .and_then(|kind| {
            links
                .iter()
                .filter(|link| link.kind == kind)
                .max_by(|left, right| {
                    left.address
                        .is_ipv4()
                        .cmp(&right.address.is_ipv4())
                        .then_with(|| left.interface.cmp(&right.interface))
                })
        })
        .or_else(|| links.iter().find(|link| link.address.is_ipv4()))
        .or_else(|| links.first());
    match chosen {
        Some(link) => (link.address.to_string(), Some(link.kind)),
        None => (
            local_addresses()
                .into_iter()
                .find(|addr| !addr.is_loopback() && matches!(addr, IpAddr::V4(_)))
                .unwrap_or(IpAddr::V4(Ipv4Addr::LOCALHOST))
                .to_string(),
            None,
        ),
    }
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
    fn exported_diagnostics_carry_the_log_tail() {
        // The app used to have no log file at all, so a bug report could only
        // say "it failed". The exported bundle must always carry the recent log.
        let dir = tempfile::tempdir().expect("tempdir");
        let service = NodeService::new().expect("runtime");
        let start = json!({
            "cmd": "start",
            "config": {
                "identity": dir.path().join("identity.bin"),
                "store": dir.path().join("sparkdrop.sqlite3"),
                "receive_dir": dir.path().join("received"),
                "name": "log-node",
                "port": 0,
            }
        });
        let reply: Value =
            serde_json::from_str(&service.call(&start.to_string())).expect("start json");
        assert_eq!(reply["ok"], true, "{reply}");

        let export: Value =
            serde_json::from_str(&service.call(r#"{"cmd":"export_logs"}"#)).expect("export json");
        assert_eq!(export["ok"], true, "{export}");
        let path = export["data"]["path"].as_str().expect("diagnostics path");
        let body = std::fs::read_to_string(path).expect("read diagnostics");
        let parsed: Value = serde_json::from_str(&body).expect("diagnostics json");
        assert!(parsed["log_tail"].is_array(), "{parsed}");
        assert!(dir.path().join("logs").join("sparkdrop.log").is_file());
    }

    #[test]
    fn discovered_peer_is_usable_for_a_one_off_send() {
        let fingerprint = [0xAB_u8; 32];
        let id = bytes_hex(&device_id_from_fp(fingerprint));
        let peers = vec![PeerView {
            id: id.clone(),
            name: "laptop".to_owned(),
            platform: "windows".to_owned(),
            version: "0.3.1".to_owned(),
            address: Some("192.168.1.9:47200".to_owned()),
            addresses: vec![PeerAddressView {
                host: "192.168.1.9".to_owned(),
                port: 47_200,
                kind: "wifi".to_owned(),
                interface: Some("wlan0".to_owned()),
                rtt_ms: None,
                mbps: None,
                source: "udp".to_owned(),
                score: 80.0,
                measured: false,
                recommended: false,
                fastest: false,
                most_stable: false,
                cooling: false,
                pinned: false,
                note: None,
            }],
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted: false,
            online: true,
            last_seen: Some(now_unix()),
            source: "udp".to_owned(),
            recommendation: None,
        }];

        let target = resolve_discovered_target(&peers, &id[..8]).expect("one-off target");
        assert_eq!(target.addr.host, "192.168.1.9");
        assert_eq!(target.addr.port, 47_200);
        assert_eq!(target.routes.len(), 1);
        assert_eq!(target.fingerprint, fingerprint);
        assert_eq!(target.peer_id, device_id_from_fp(fingerprint));
        assert_eq!(target.name, "laptop");
    }

    #[test]
    fn discovered_peer_keeps_every_known_route() {
        let fingerprint = [0xEF_u8; 32];
        let id = bytes_hex(&device_id_from_fp(fingerprint));
        let peer = PeerView {
            id: id.clone(),
            name: "phone".to_owned(),
            platform: "android".to_owned(),
            version: String::new(),
            address: Some("192.168.42.129:47200".to_owned()),
            addresses: vec![
                PeerAddressView {
                    host: "192.168.42.129".to_owned(),
                    port: 47_200,
                    kind: "usb".to_owned(),
                    interface: Some("rndis0".to_owned()),
                    rtt_ms: None,
                    mbps: None,
                    source: "udp+unicast".to_owned(),
                    score: 95.0,
                    measured: false,
                    recommended: true,
                    fastest: false,
                    most_stable: false,
                    cooling: false,
                    pinned: false,
                    note: None,
                },
                PeerAddressView {
                    host: "192.168.1.8".to_owned(),
                    port: 47_200,
                    kind: "wifi".to_owned(),
                    interface: Some("wlan0".to_owned()),
                    rtt_ms: None,
                    mbps: None,
                    source: "udp".to_owned(),
                    score: 80.0,
                    measured: false,
                    recommended: false,
                    fastest: false,
                    most_stable: false,
                    cooling: false,
                    pinned: false,
                    note: None,
                },
            ],
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted: false,
            online: true,
            last_seen: Some(now_unix()),
            source: "udp+unicast".to_owned(),
            recommendation: None,
        };

        let target = resolve_discovered_target(&[peer], &id[..8]).expect("multi-route target");
        assert_eq!(target.routes.len(), 2);
        assert_eq!(target.addr.host, "192.168.42.129");
        assert_eq!(target.routes[0].kind, LinkKind::Usb);
        assert_eq!(target.routes[1].kind, LinkKind::WifiLan);
    }

    #[test]
    fn address_views_follow_link_priority_and_deduplicate() {
        let fingerprint = [0x11_u8; 32];
        let peer = DiscoveredPeer {
            device_id: device_id_from_fp(fingerprint),
            name: "desktop".to_owned(),
            platform: Platform::Windows,
            version: PROTOCOL_VERSION,
            app_version: "0.3.1".to_owned(),
            port: 47_200,
            fingerprint: Some(fingerprint),
            addresses: vec![
                "192.168.1.20".parse().expect("wifi ip"),
                "192.168.42.129".parse().expect("usb ip"),
                "192.168.1.20".parse().expect("duplicate"),
            ],
            sources: DiscoverySource::MULTICAST | DiscoverySource::UNICAST,
            last_seen: Instant::now(),
        };
        let links = vec![
            LocalLink::new("wlan0", "192.168.1.5".parse().expect("ip"), 24),
            LocalLink::new("rndis0", "192.168.42.5".parse().expect("ip"), 24),
        ];

        let addresses = peer_address_views(&peer, &links);
        assert_eq!(addresses.len(), 2, "duplicate host:port is dropped");
        assert_eq!(addresses[0].kind, "usb");
        assert_eq!(addresses[0].interface.as_deref(), Some("rndis0"));
        assert_eq!(addresses[1].kind, "wifi");
        assert_eq!(addresses[1].interface.as_deref(), Some("wlan0"));
    }

    #[test]
    fn stored_addresses_become_routes_with_the_saved_interface() {
        let stored = [
            StoredAddress {
                host: "192.168.42.129".to_owned(),
                port: 47_200,
                kind: Some("usb".to_owned()),
                interface: Some("rndis0".to_owned()),
                rtt_ms: Some(1),
                mbps: Some(38.4),
            },
            StoredAddress {
                host: "192.168.42.129".to_owned(),
                port: 47_200,
                kind: Some("usb".to_owned()),
                interface: Some("rndis0".to_owned()),
                rtt_ms: None,
                mbps: None,
            },
        ];
        let views = stored.iter().map(stored_address_view).collect::<Vec<_>>();
        let links = vec![
            LocalLink::new("wlan0", "192.168.1.5".parse().expect("ip"), 24),
            LocalLink::new("rndis0", "192.168.42.5".parse().expect("ip"), 24),
        ];

        let routes = routes_from_views(&views, &links);
        assert_eq!(routes.len(), 1, "duplicate saved paths are dropped");
        assert_eq!(routes[0].kind, LinkKind::Usb);
        assert_eq!(
            routes[0].local_ip,
            "192.168.42.5".parse::<IpAddr>().expect("ip")
        );
        assert_eq!(routes[0].peer, PeerAddr::new("192.168.42.129", 47_200));
    }

    #[test]
    fn one_off_send_requires_an_online_peer_with_fingerprint() {
        let fingerprint = [0xCD_u8; 32];
        let id = bytes_hex(&device_id_from_fp(fingerprint));
        let mut peer = PeerView {
            id: id.clone(),
            name: "phone".to_owned(),
            platform: "android".to_owned(),
            version: String::new(),
            address: Some("192.168.1.8:47200".to_owned()),
            addresses: vec![PeerAddressView {
                host: "192.168.1.8".to_owned(),
                port: 47_200,
                kind: "wifi".to_owned(),
                interface: None,
                rtt_ms: None,
                mbps: None,
                source: "mdns".to_owned(),
                score: 80.0,
                measured: false,
                recommended: false,
                fastest: false,
                most_stable: false,
                cooling: false,
                pinned: false,
                note: None,
            }],
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted: false,
            online: true,
            last_seen: Some(now_unix()),
            source: "mdns".to_owned(),
            recommendation: None,
        };

        peer.online = false;
        assert!(resolve_discovered_target(&[peer.clone()], &id[..8]).is_err());

        peer.online = true;
        peer.fingerprint = None;
        assert!(resolve_discovered_target(&[peer.clone()], &id[..8]).is_err());

        peer.fingerprint = Some("00".repeat(32));
        assert!(resolve_discovered_target(&[peer], &id[..8]).is_err());
    }

    #[tokio::test]
    async fn loopback_bench_moves_every_byte() {
        let bytes = 1024 * 1024;
        let (elapsed, rate) = bench_loopback(IpAddr::V4(Ipv4Addr::LOCALHOST), bytes)
            .await
            .expect("loopback bench");
        assert!(elapsed.as_nanos() > 0);
        // Even a loaded CI loopback moves 1 MiB well above 1 MB/s.
        assert!(rate > 1_000_000, "rate {rate} B/s");
    }

    fn start_test_node(dir: &tempfile::TempDir, name: &str) -> (NodeService, Arc<Shared>, Value) {
        let service = NodeService::new().expect("runtime");
        let start = json!({
            "cmd": "start",
            "config": {
                "identity": dir.path().join("identity.bin"),
                "store": dir.path().join("sparkdrop.sqlite3"),
                "receive_dir": dir.path().join("received"),
                "name": name,
                "port": 0,
            }
        });
        let reply: Value =
            serde_json::from_str(&service.call(&start.to_string())).expect("start json");
        assert_eq!(reply["ok"], true, "{reply}");
        let shared = service
            .shared
            .lock()
            .expect("shared")
            .clone()
            .expect("running shared");
        (service, shared, reply)
    }

    #[test]
    fn receive_relocate_updates_paths_and_reports_only_matched_sources() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "relocate-node");

        let stage_a = dir.path().join("stage").join("a.txt");
        let stage_b = dir.path().join("stage").join("b.txt");
        std::fs::create_dir_all(stage_a.parent().expect("stage parent")).expect("stage dir");
        std::fs::write(&stage_a, b"old").expect("stage a");
        std::fs::write(&stage_b, b"keep").expect("stage b");
        let dest_a = dir.path().join("dest").join("a.txt");
        std::fs::create_dir_all(dest_a.parent().expect("dest parent")).expect("dest dir");
        std::fs::write(&dest_a, b"moved").expect("dest a");
        let dest_meta = std::fs::metadata(&dest_a).expect("dest metadata");
        let dest = media_item_from_path(&dest_a).expect("dest item");

        let mut record = TransferRecord::new(
            "s-relocate",
            [4; 16],
            TransferDirection::Receive,
            now_unix(),
        );
        record.state = "completed".into();
        record.save_path = Some(dir.path().join("stage").display().to_string());
        record.total_bytes = 9;
        record.bytes_done = 9;
        record.file_count = 2;
        record.files_done = 2;
        record.items = Some(
            json!([
                {
                    "name": "a.txt",
                    "path": stage_a.display().to_string(),
                    "size": 3,
                    "modified_at": 1,
                    "dir": false
                },
                {
                    "name": "b.txt",
                    "path": stage_b.display().to_string(),
                    "size": 4,
                    "modified_at": 1,
                    "dir": false
                }
            ])
            .to_string(),
        );
        shared
            .store
            .lock()
            .expect("store")
            .record_transfer(&record)
            .expect("record transfer");

        let target = dir.path().join("dest").display().to_string();
        let reply = call_ok(
            &service,
            json!({
                "cmd": "receive_relocate",
                "session": "s-relocate",
                "target": target,
                "items": [
                    {
                        "source": stage_a.display().to_string(),
                        "path": dest_a.display().to_string(),
                        "name": "a.txt",
                        "size": dest_meta.len(),
                        "modified_at": dest.modified_at,
                        "dir": false,
                        "external": false
                    },
                    {
                        "source": dir.path().join("stage").join("ghost.txt").display().to_string(),
                        "path": dir.path().join("dest").join("ghost.txt").display().to_string(),
                        "name": "ghost.txt",
                        "size": 1,
                        "dir": false,
                        "external": false
                    }
                ]
            }),
        );
        assert_eq!(reply["changed"], 1, "{reply}");
        assert_eq!(reply["updated"], true, "{reply}");
        assert_eq!(
            reply["sources"],
            json!([stage_a.display().to_string()]),
            "{reply}"
        );

        let stored = shared
            .store
            .lock()
            .expect("store")
            .get_transfer("s-relocate")
            .expect("get")
            .expect("record");
        assert_eq!(stored.save_path.as_deref(), Some(target.as_str()));
        let items: Vec<MediaItemRecord> =
            serde_json::from_str(stored.items.as_deref().expect("items")).expect("items json");
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].path, dest_a.display().to_string());
        assert_eq!(items[0].size, dest_meta.len());
        assert!(!items[0].external);
        assert_eq!(items[0].modified_at, dest.modified_at);
        assert_eq!(items[1].path, stage_b.display().to_string());

        let media = call_ok(&service, json!({ "cmd": "media_list" }));
        let entry = media
            .as_array()
            .expect("media list")
            .iter()
            .find(|entry| entry["session_id"] == "s-relocate")
            .expect("media entry");
        assert_eq!(entry["items"][0]["status"], "ok");
        assert_eq!(entry["items"][0]["external"], false);
        assert_eq!(entry["items"][1]["path"], stage_b.display().to_string());
        assert_eq!(entry["items"][1]["status"], "modified");

        let history = call_ok(&service, json!({ "cmd": "history" }));
        let row = history
            .as_array()
            .expect("history list")
            .iter()
            .find(|entry| entry["session_id"] == "s-relocate")
            .expect("history row");
        assert_eq!(row["save_path"], target.as_str());
        assert_eq!(row["items"][0]["path"], dest_a.display().to_string());
    }

    #[test]
    fn receive_relocate_marks_external_destinations_available_for_legacy_rows() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "external-node");
        let mut record = TransferRecord::new(
            "s-external",
            [5; 16],
            TransferDirection::Receive,
            now_unix(),
        );
        record.state = "completed".into();
        record.save_path = Some("/stage/photo.jpg".into());
        record.file_count = 1;
        record.files_done = 1;
        shared
            .store
            .lock()
            .expect("store")
            .record_transfer(&record)
            .expect("record transfer");

        let uri = "content://com.android.externalstorage.documents/tree/primary%3APictures/document/primary%3APictures%2Fphoto.jpg";
        let reply = call_ok(
            &service,
            json!({
                "cmd": "receive_relocate",
                "session": "s-external",
                "items": [{
                    "source": "/stage/photo.jpg",
                    "path": uri,
                    "name": "photo.jpg",
                    "size": 42,
                    "modified_at": 1234,
                    "dir": false,
                    "external": true
                }]
            }),
        );
        assert_eq!(reply["changed"], 1, "{reply}");
        assert_eq!(reply["sources"], json!(["/stage/photo.jpg"]), "{reply}");

        let media = call_ok(&service, json!({ "cmd": "media_list" }));
        let entry = media
            .as_array()
            .expect("media list")
            .iter()
            .find(|entry| entry["session_id"] == "s-external")
            .expect("media entry");
        assert_eq!(entry["status"], "ok");
        assert_eq!(entry["missing_count"], 0);
        assert_eq!(entry["save_path"], uri);
        assert_eq!(entry["items"][0]["path"], uri);
        assert_eq!(entry["items"][0]["external"], true);
        assert_eq!(entry["items"][0]["status"], "ok");
    }

    #[test]
    fn receive_relocate_prefers_published_target_for_single_item() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "target-node");
        let mut record =
            TransferRecord::new("s-target", [6; 16], TransferDirection::Receive, now_unix());
        record.state = "completed".into();
        record.save_path = Some("/stage/photo.jpg".into());
        record.file_count = 1;
        record.files_done = 1;
        record.items = Some(
            json!([{
                "name": "photo.jpg",
                "path": "/stage/photo.jpg",
                "size": 4,
                "modified_at": 1,
                "dir": false
            }])
            .to_string(),
        );
        shared
            .store
            .lock()
            .expect("store")
            .record_transfer(&record)
            .expect("record transfer");

        let uri = "content://com.android.externalstorage.documents/tree/primary%3APictures/document/primary%3APictures%2Fphoto.jpg";
        let tree = "content://com.android.externalstorage.documents/tree/primary%3APictures";
        let reply = call_ok(
            &service,
            json!({
                "cmd": "receive_relocate",
                "session": "s-target",
                "target": tree,
                "items": [{
                    "source": "/stage/photo.jpg",
                    "path": uri,
                    "name": "photo.jpg",
                    "size": 4,
                    "modified_at": 1234,
                    "dir": false,
                    "external": true
                }]
            }),
        );
        assert_eq!(reply["changed"], 1, "{reply}");

        let stored = shared
            .store
            .lock()
            .expect("store")
            .get_transfer("s-target")
            .expect("get")
            .expect("record");
        assert_eq!(stored.save_path.as_deref(), Some(tree));
        let items: Vec<MediaItemRecord> =
            serde_json::from_str(stored.items.as_deref().expect("items")).expect("items json");
        assert_eq!(items[0].path, uri);
        assert!(items[0].external);
    }

    #[test]
    fn chat_content_limits_and_attachment_normalization() {
        assert!(validate_chat_content("hello", 0).is_ok());
        assert!(validate_chat_content("", 1).is_ok());
        assert!(validate_chat_content("   ", 0).is_err());
        assert!(validate_chat_content("a\0b", 0).is_err());
        assert!(validate_chat_content(&"a".repeat(MAX_CHAT_TEXT_BYTES), 0).is_ok());
        assert!(validate_chat_content(&"a".repeat(MAX_CHAT_TEXT_BYTES + 1), 0).is_err());
        assert!(validate_chat_content("x", MAX_CHAT_ATTACHMENTS + 1).is_err());

        let record = chat_attachment_record(ChatAttachment {
            name: "  photo.JPG ".into(),
            size: 42,
            kind: "IMAGE".into(),
            transfer_id: " t-1 ".into(),
        })
        .expect("attachment");
        assert_eq!(record.name, "photo.JPG");
        assert_eq!(record.kind, "image");
        assert_eq!(record.transfer_id, "t-1");
        assert_eq!(record.size, 42);

        let unknown = chat_attachment_record(ChatAttachment {
            name: "file.bin".into(),
            size: 1,
            kind: "executable".into(),
            transfer_id: String::new(),
        })
        .expect("fallback kind");
        assert_eq!(unknown.kind, "file");
        assert!(
            chat_attachment_record(ChatAttachment {
                name: "  ".into(),
                size: 1,
                kind: "file".into(),
                transfer_id: String::new(),
            })
            .is_err()
        );
        assert!(
            chat_attachment_record(ChatAttachment {
                name: "bad\nname".into(),
                size: 1,
                kind: "file".into(),
                transfer_id: String::new(),
            })
            .is_err()
        );
    }

    fn call_ok(service: &NodeService, request: Value) -> Value {
        let reply: Value =
            serde_json::from_str(&service.call(&request.to_string())).expect("reply json");
        assert_eq!(reply["ok"], true, "{reply}");
        reply["data"].clone()
    }

    #[test]
    fn inbound_chat_is_stored_once_only_for_trusted_peers() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "chat-node");
        let peer_fp = [0x5A; 32];
        let peer_id = device_id_from_fp(peer_fp);
        let peer_key = bytes_hex(&peer_id);
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&TrustedDevice::new(
                peer_id,
                "Pixel 8",
                "android",
                peer_fp,
                now_unix(),
            ))
            .expect("trust");
        let untrusted_fp = [0x6B; 32];
        let message = |id: [u8; 16], text: &str| ChatMessage {
            message_id: id,
            sent_at: 1_700_000_000_123,
            text: text.to_owned(),
            attachments: vec![ChatAttachment {
                name: "clip.mp4".into(),
                size: 1024,
                kind: "VIDEO".into(),
                transfer_id: "tr-1".into(),
            }],
        };

        assert_eq!(shared.chat_revision.load(Ordering::Relaxed), 0);
        assert!(handle_inbound_chat(&shared, peer_fp, message([1; 16], "Xin chào  ")).is_ok());
        let revision = shared.chat_revision.load(Ordering::Relaxed);
        assert_eq!(revision, 1);
        // Retried delivery keeps one row and does not bump the UI revision.
        assert!(handle_inbound_chat(&shared, peer_fp, message([1; 16], "Xin chào  ")).is_ok());
        assert_eq!(shared.chat_revision.load(Ordering::Relaxed), revision);
        assert!(matches!(
            handle_inbound_chat(&shared, untrusted_fp, message([2; 16], "hi")),
            Err((ErrorCode::REJECTED, _))
        ));
        assert!(matches!(
            handle_inbound_chat(
                &shared,
                peer_fp,
                ChatMessage {
                    message_id: [3; 16],
                    sent_at: 0,
                    text: "   ".into(),
                    attachments: Vec::new(),
                }
            ),
            Err((ErrorCode::REJECTED, _))
        ));
        assert_eq!(shared.chat_revision.load(Ordering::Relaxed), revision);

        let list = call_ok(&service, json!({"cmd": "chat_list", "peer": peer_key}));
        let messages = list["messages"].as_array().expect("messages");
        assert_eq!(messages.len(), 1);
        assert_eq!(messages[0]["text"], "Xin chào");
        assert_eq!(messages[0]["direction"], "incoming");
        assert_eq!(messages[0]["status"], "delivered");
        assert_eq!(messages[0]["sent_at"], 1_700_000_000_123i64);
        assert_eq!(messages[0]["attachments"][0]["name"], "clip.mp4");
        assert_eq!(messages[0]["attachments"][0]["kind"], "video");
        assert_eq!(messages[0]["attachments"][0]["transfer_id"], "tr-1");
        assert_eq!(list["revision"].as_u64(), Some(revision));

        let unread = call_ok(&service, json!({"cmd": "chat_unread"}));
        assert_eq!(unread.get(&peer_key), Some(&json!(1)));
        let marked = call_ok(&service, json!({"cmd": "chat_mark_read", "peer": peer_key}));
        assert_eq!(marked["changed"], 1);
        let marked_revision = shared.chat_revision.load(Ordering::Relaxed);
        assert_eq!(marked_revision, revision + 1);
        let unread = call_ok(&service, json!({"cmd": "chat_unread"}));
        assert_eq!(unread.get(&peer_key), None);

        let removed = call_ok(
            &service,
            json!({"cmd": "chat_remove", "message_id": bytes_hex(&[1; 16])}),
        );
        assert_eq!(removed["removed"], true);
        let list = call_ok(&service, json!({"cmd": "chat_list", "peer": peer_key}));
        assert!(list["messages"].as_array().expect("messages").is_empty());
        assert_eq!(
            shared.chat_revision.load(Ordering::Relaxed),
            marked_revision + 1
        );

        let rejected: Value = serde_json::from_str(
            &service.call(
                &json!({
                    "cmd": "chat_send",
                    "address": "127.0.0.1:47200",
                    "fingerprint": hex_fingerprint(untrusted_fp),
                    "text": "hello",
                })
                .to_string(),
            ),
        )
        .expect("chat_send reply");
        assert_eq!(rejected["ok"], false, "{rejected}");
        assert!(
            rejected["error"]
                .as_str()
                .unwrap_or_default()
                .contains("pair"),
            "{rejected}"
        );
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    fn grace_peer(id: [u8; 16], fingerprint: [u8; 32], trusted: bool, seen: i64) -> PeerView {
        PeerView {
            id: bytes_hex(&id),
            name: if trusted { "Paired" } else { "Guest" }.to_owned(),
            platform: "android".to_owned(),
            version: "0.5.0".to_owned(),
            address: Some("192.168.1.50:47200".to_owned()),
            addresses: vec![PeerAddressView {
                host: "192.168.1.50".to_owned(),
                port: 47_200,
                kind: "wifi".to_owned(),
                interface: Some("wlan0".to_owned()),
                rtt_ms: None,
                mbps: None,
                source: "udp".to_owned(),
                score: 80.0,
                measured: false,
                recommended: false,
                fastest: false,
                most_stable: false,
                cooling: false,
                pinned: false,
                note: None,
            }],
            fingerprint: Some(hex_fingerprint(fingerprint)),
            trusted,
            online: true,
            last_seen: Some(seen),
            source: "udp".to_owned(),
            recommendation: None,
        }
    }

    #[test]
    fn discovery_grace_keeps_peers_alive_through_short_gaps() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "discovery-node");
        // Freeze row rebuilds so the background discovery tick cannot race
        // the direct row injection below.
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let trusted_fp = [0x11; 32];
        let trusted_id = device_id_from_fp(trusted_fp);
        let trusted_key = bytes_hex(&trusted_id);
        let guest_fp = [0x22; 32];
        let guest_id = device_id_from_fp(guest_fp);
        let guest_key = bytes_hex(&guest_id);
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&TrustedDevice::new(
                trusted_id,
                "Paired",
                "android",
                trusted_fp,
                now_unix(),
            ))
            .expect("trust");

        let now = now_unix();
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![
                grace_peer(trusted_id, trusted_fp, true, now),
                grace_peer(guest_id, guest_fp, false, now),
            ];
        });

        // A refresh without a snapshot (startup, trust change, probe done)
        // must not blank the device list.
        refresh_from_discovery_locked(&shared, None);
        let live = shared.live.lock().expect("live").peers.clone();
        assert_eq!(live.len(), 2);
        assert!(live.iter().all(|peer| peer.online));

        // A real but empty discovery snapshot keeps rows online within grace.
        refresh_from_discovery_locked(&shared, Some(&[]));
        let live = shared.live.lock().expect("live").peers.clone();
        assert_eq!(live.len(), 2);
        let trusted_row = live
            .iter()
            .find(|peer| peer.id == trusted_key)
            .expect("trusted row");
        assert!(trusted_row.online, "paired peer vanished on a brief gap");
        assert!(
            live.iter().any(|peer| peer.id == guest_key && peer.online),
            "guest row vanished inside the grace window"
        );

        // Once the grace window expires with no new snapshot, a paired peer
        // stays listed as offline with its remembered address and the guest
        // disappears instead of lingering forever.
        let old = now - PRESENCE_OFFLINE_SECS - 5;
        shared.update(|live| {
            for peer in &mut live.peers {
                peer.last_seen = Some(old);
            }
        });
        refresh_from_discovery_locked(&shared, Some(&[]));
        let live = shared.live.lock().expect("live").peers.clone();
        let trusted_row = live
            .iter()
            .find(|peer| peer.id == trusted_key)
            .expect("offline trusted row");
        assert!(!trusted_row.online);
        assert!(trusted_row.trusted);
        assert_eq!(trusted_row.addresses.len(), 1);
        assert!(trusted_row.address.is_some());
        assert!(live.iter().all(|peer| peer.id != guest_key));
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn failed_identity_probe_marks_peer_offline_and_blocks_stale_snapshot() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "probe-failure");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        // Grab a free loopback port, then close it so the pinned identity
        // probe is refused immediately.
        let listener =
            std::net::TcpListener::bind(("127.0.0.1", 0)).expect("bind unused loopback port");
        let port = listener.local_addr().expect("addr").port();
        drop(listener);
        let fingerprint = [0x55_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        let mut row = grace_peer(id, fingerprint, false, now);
        row.address = Some(format!("127.0.0.1:{port}"));
        row.addresses[0].host = "127.0.0.1".to_owned();
        row.addresses[0].port = port;
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row.clone()];
        });

        schedule_presence_check(&shared, &row);
        let deadline = Instant::now() + Duration::from_secs(3);
        let failed_at = loop {
            let failed_at = shared
                .presence_failures
                .lock()
                .expect("failures")
                .get(&key)
                .copied();
            let offline = shared
                .live
                .lock()
                .expect("live")
                .peers
                .iter()
                .find(|peer| peer.id == key)
                .is_some_and(|peer| !peer.online);
            if let Some(failed_at) = failed_at {
                if offline {
                    break failed_at;
                }
            }
            assert!(Instant::now() < deadline, "probe did not fail promptly");
            std::thread::sleep(Duration::from_millis(10));
        };

        let peer_at = |seen: Instant| DiscoveredPeer {
            device_id: id,
            name: "Phone".to_owned(),
            platform: Platform::Android,
            version: PROTOCOL_VERSION,
            app_version: "0.5.3".to_owned(),
            port: 47_200,
            fingerprint: Some(fingerprint),
            addresses: vec!["192.168.1.50".parse().expect("ip")],
            sources: DiscoverySource::MULTICAST,
            last_seen: seen,
        };

        // The discovery table retains a record for 20 s, so a packet observed
        // shortly *before* the failed probe must not revive the offline row.
        refresh_from_discovery_locked(
            &shared,
            Some(&[peer_at(failed_at - Duration::from_millis(200))]),
        );
        assert!(
            !shared
                .live
                .lock()
                .expect("live")
                .peers
                .iter()
                .find(|peer| peer.id == key)
                .is_some_and(|peer| peer.online),
            "stale discovery record revived a peer after probe failure"
        );

        // A genuinely newer announce lifts the suppression.
        refresh_from_discovery_locked(
            &shared,
            Some(&[peer_at(failed_at + Duration::from_millis(50))]),
        );
        assert!(
            shared
                .live
                .lock()
                .expect("live")
                .peers
                .iter()
                .find(|peer| peer.id == key)
                .is_some_and(|peer| peer.online),
            "fresh announce should bring the peer back online"
        );
        assert!(
            !shared
                .presence_failures
                .lock()
                .expect("failures")
                .contains_key(&key)
        );
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn successful_identity_probe_keeps_peer_online_without_announces() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "probe-success");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let server_identity = Identity::generate().expect("server identity");
        let fingerprint = server_identity.fingerprint();
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let out_dir = dir.path().join("probe-received");
        let listener = service.runtime.block_on(async {
            TcpListener::bind(("127.0.0.1", 0))
                .await
                .expect("bind probe target")
        });
        let port = listener.local_addr().expect("probe addr").port();
        let accept: AcceptSessionFn = Arc::new(|_: &Offer, _: [u8; 32]| None);
        let options = Arc::new(InboundOptions {
            device_name: "probe-target".into(),
            out_dir,
            out_dir_provider: None,
            conflict: ConflictPolicy::Rename,
            max_bytes: DEFAULT_MAX_BYTES,
            max_items: DEFAULT_MAX_ITEMS,
            limiter: None,
            accept,
            on_outcome: Arc::new(|_| {}),
            on_chat: None,
        });
        let task = service.runtime.spawn(async move {
            serve_incoming(
                &listener,
                &server_identity,
                options,
                Arc::new(AtomicBool::new(true)),
            )
            .await;
        });

        let now = now_unix();
        let mut row = grace_peer(id, fingerprint, false, now - 4);
        row.address = Some(format!("127.0.0.1:{port}"));
        row.addresses[0].host = "127.0.0.1".to_owned();
        row.addresses[0].port = port;
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row.clone()];
        });

        schedule_presence_check(&shared, &row);
        let deadline = Instant::now() + Duration::from_secs(3);
        loop {
            let evidence = shared
                .presence_evidence
                .lock()
                .expect("evidence")
                .get(&key)
                .copied();
            let state = shared
                .live
                .lock()
                .expect("live")
                .peers
                .iter()
                .find(|peer| peer.id == key)
                .cloned();
            if evidence.is_some()
                && state.as_ref().is_some_and(|peer| {
                    peer.online && peer.last_seen.is_some_and(|seen| seen >= now)
                })
            {
                break;
            }
            assert!(
                Instant::now() < deadline,
                "probe did not verify: evidence={evidence:?} row={state:?}"
            );
            std::thread::sleep(Duration::from_millis(10));
        }
        assert!(
            !shared
                .presence_failures
                .lock()
                .expect("failures")
                .contains_key(&key)
        );
        task.abort();
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn trusted_offline_peer_reports_offline_instead_of_stale_routes() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "offline-target");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x71_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        let mut device = TrustedDevice::new(id, "Phone", "android", fingerprint, now);
        device.addresses = vec![StoredAddress::new(
            "192.168.1.50",
            47_200,
            Some("wifi".into()),
        )];
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&device)
            .expect("trust");
        let mut row = grace_peer(id, fingerprint, true, now);
        row.online = false;
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row];
        });
        let source = dir.path().join("payload.bin");
        std::fs::write(&source, b"offline should not start").expect("write source");

        let reply: Value = serde_json::from_str(
            &service.call(
                &json!({
                    "cmd": "send",
                    "peer": &key[..8],
                    "paths": [source.display().to_string()],
                })
                .to_string(),
            ),
        )
        .expect("send reply");
        assert_eq!(reply["ok"], false, "{reply}");
        assert!(
            reply["error"]
                .as_str()
                .unwrap_or_default()
                .contains("offline"),
            "{reply}"
        );
        let poll = call_ok(&service, json!({"cmd": "poll"}));
        assert!(
            poll["transfers"].as_array().expect("transfers").is_empty(),
            "offline peer must not create a transfer row"
        );
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn trusted_online_peer_uses_live_address_not_stale_stored_path() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "live-address-first");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x72_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        let mut device = TrustedDevice::new(id, "Phone", "android", fingerprint, now);
        device.addresses = vec![StoredAddress::new(
            "192.168.1.50",
            47_200,
            Some("wifi".into()),
        )];
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&device)
            .expect("trust");
        let mut row = grace_peer(id, fingerprint, true, now);
        row.address = Some("192.168.1.77:47200".to_owned());
        let address = &mut row.addresses[0];
        address.host = "192.168.1.77".to_owned();
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row];
        });

        let target = service
            .resolve_target(&shared, &json!({"peer": &key[..8]}))
            .expect("online trusted target");
        assert!(
            target
                .routes
                .iter()
                .all(|route| route.peer.host != "192.168.1.50"),
            "stale stored address leaked into routes: {:?}",
            target.routes
        );
        assert!(
            target
                .routes
                .iter()
                .any(|route| route.peer.host == "192.168.1.77")
        );
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn rejoin_with_new_address_forgets_stale_route_learning() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "rejoin-node");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x73_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        let mut device = TrustedDevice::new(id, "Phone", "android", fingerprint, now);
        device.addresses = vec![StoredAddress::new(
            "192.168.1.50",
            47_200,
            Some("wifi".into()),
        )];
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&device)
            .expect("trust");
        let mut row = grace_peer(id, fingerprint, true, now);
        row.address = Some("192.168.1.50:47200".to_owned());
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row];
        });
        let old_route = RouteCandidate::new(
            PeerAddr::new("192.168.1.50", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        shared.routes.lock().expect("routes").observe(
            &old_route,
            2,
            Some(80_000_000),
            Instant::now(),
        );

        // The peer leaves and ages out. Its successful measurement belongs to
        // the previous session and must not stay ahead of a fresh lease.
        shared.update(|live| {
            live.peers[0].last_seen = Some(now - PRESENCE_OFFLINE_SECS - 5);
        });
        refresh_from_discovery_locked(&shared, Some(&[]));
        let live = shared.live.lock().expect("live").peers.clone();
        let offline = live.iter().find(|peer| peer.id == key).expect("row");
        assert!(!offline.online);
        let fresh_route = RouteCandidate::new(
            PeerAddr::new("192.168.1.77", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        {
            let book = shared.routes.lock().expect("routes");
            let ordered = book.ordered(
                &key,
                &[fresh_route.clone(), old_route.clone()],
                Instant::now(),
            );
            assert_eq!(
                ordered[0].peer.host, "192.168.1.77",
                "offline transition must forget stale measurements"
            );
        }

        // The peer comes back with a new DHCP lease.
        let discovered = DiscoveredPeer {
            device_id: id,
            name: "Phone".to_owned(),
            platform: Platform::Android,
            version: PROTOCOL_VERSION,
            app_version: "0.5.3".to_owned(),
            port: 47_200,
            fingerprint: Some(fingerprint),
            addresses: vec!["192.168.1.77".parse().expect("ip")],
            sources: DiscoverySource::MULTICAST,
            last_seen: Instant::now(),
        };
        refresh_from_discovery_locked(&shared, Some(&[discovered]));
        let live = shared.live.lock().expect("live").peers.clone();
        let online = live.iter().find(|peer| peer.id == key).expect("row");
        assert!(online.online && online.trusted);
        assert_eq!(online.addresses[0].host, "192.168.1.77");
        let stored = shared
            .store
            .lock()
            .expect("store")
            .get(id)
            .expect("get")
            .expect("trusted");
        assert_eq!(stored.addresses.len(), 1);
        assert_eq!(stored.addresses[0].host, "192.168.1.77");
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn fresh_primary_change_drops_stale_learning_without_offline_gap() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "lease-change");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x74_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&TrustedDevice::new(
                id,
                "Phone",
                "android",
                fingerprint,
                now,
            ))
            .expect("trust");
        let mut row = grace_peer(id, fingerprint, true, now);
        row.address = Some("192.168.1.50:47200".to_owned());
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row];
        });
        let old_route = RouteCandidate::new(
            PeerAddr::new("192.168.1.50", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        shared.routes.lock().expect("routes").observe(
            &old_route,
            2,
            Some(80_000_000),
            Instant::now(),
        );

        let discovered = DiscoveredPeer {
            device_id: id,
            name: "Phone".to_owned(),
            platform: Platform::Android,
            version: PROTOCOL_VERSION,
            app_version: "0.5.3".to_owned(),
            port: 47_200,
            fingerprint: Some(fingerprint),
            addresses: vec!["192.168.1.77".parse().expect("ip")],
            sources: DiscoverySource::MULTICAST,
            last_seen: Instant::now(),
        };
        refresh_from_discovery_locked(&shared, Some(&[discovered]));
        let live = shared.live.lock().expect("live").peers.clone();
        let row = live.iter().find(|peer| peer.id == key).expect("row");
        assert!(row.online);
        assert_eq!(row.addresses[0].host, "192.168.1.77");
        let fresh_route = RouteCandidate::new(
            PeerAddr::new("192.168.1.77", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        {
            let book = shared.routes.lock().expect("routes");
            let ordered = book.ordered(&key, &[fresh_route, old_route], Instant::now());
            assert_eq!(
                ordered[0].peer.host, "192.168.1.77",
                "a fresh primary address must outrank stale measured routes"
            );
        }
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn save_paired_updates_trust_and_persists_live_addresses() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "pair-save");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x75_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let now = now_unix();
        let row = grace_peer(id, fingerprint, false, now);
        shared.update(|live| {
            live.transfers.clear();
            live.peers = vec![row];
        });
        let peer = sparkdrop_net::PairedPeer {
            fingerprint,
            device_id: id,
            name: "Phone".to_owned(),
            platform: Platform::Android,
            sas: 123_456,
            trust: PairTrust::New,
        };
        save_paired_locked(&shared, &peer);
        let stored = shared
            .store
            .lock()
            .expect("store")
            .get(id)
            .expect("get")
            .expect("trusted");
        assert_eq!(stored.name, "Phone");
        assert_eq!(stored.addresses.len(), 1);
        assert_eq!(stored.addresses[0].host, "192.168.1.50");
        let live = shared.live.lock().expect("live").peers.clone();
        let row = live.iter().find(|peer| peer.id == key).expect("row");
        assert!(row.trusted);

        // An offline live row is not an address authority: re-pairing must
        // keep the last good stored path rather than overwrite it with a
        // stale row from the previous session.
        let remembered = vec![StoredAddress::new(
            "192.168.1.10",
            47_200,
            Some("wifi".into()),
        )];
        shared
            .store
            .lock()
            .expect("store")
            .set_addresses(id, &remembered)
            .expect("set addresses");
        shared.update(|live| {
            if let Some(row) = live.peers.iter_mut().find(|item| item.id == key) {
                row.online = false;
            }
        });
        save_paired_locked(&shared, &peer);
        let stored = shared
            .store
            .lock()
            .expect("store")
            .get(id)
            .expect("get")
            .expect("trusted");
        assert_eq!(stored.addresses, remembered);
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn snapshot_never_reports_stale_peers_online() {
        // Even if the discovery thread stalls and never refreshes the rows,
        // the snapshot must not keep showing a device as online forever.
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "stale-snapshot");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x33_u8; 32];
        let id = device_id_from_fp(fingerprint);
        let key = bytes_hex(&id);
        let stale = now_unix() - PRESENCE_OFFLINE_SECS - 5;
        shared.update(|live| {
            live.peers = vec![grace_peer(id, fingerprint, true, stale)];
        });
        let snapshot = snapshot_value(&shared).expect("snapshot");
        let peer = snapshot["peers"]
            .as_array()
            .expect("peers array")
            .iter()
            .find(|peer| peer["id"] == key)
            .expect("peer row");
        assert_eq!(peer["online"], false, "{peer}");
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn discovered_peer_reports_real_announce_time_and_persists_last_seen() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "fresh-seen");
        let _guard = shared.refresh_lock.lock().expect("refresh lock");
        let fingerprint = [0x44_u8; 32];
        let id = device_id_from_fp(fingerprint);
        shared
            .store
            .lock()
            .expect("store")
            .upsert(&TrustedDevice::new(
                id,
                "Phone",
                "android",
                fingerprint,
                now_unix() - 500,
            ))
            .expect("trust");

        let now = now_unix();
        let discovered = DiscoveredPeer {
            device_id: id,
            name: "Phone".to_owned(),
            platform: Platform::Android,
            version: PROTOCOL_VERSION,
            app_version: "0.5.1".to_owned(),
            port: 47_200,
            fingerprint: Some(fingerprint),
            addresses: vec!["192.168.1.50".parse().expect("ip")],
            sources: DiscoverySource::MULTICAST,
            last_seen: Instant::now() - Duration::from_secs(3),
        };
        refresh_from_discovery_locked(&shared, Some(&[discovered]));

        let live = shared.live.lock().expect("live").peers.clone();
        let row = live
            .iter()
            .find(|peer| peer.id == bytes_hex(&id))
            .expect("row");
        assert!(row.online, "row: {row:?} now: {now} all: {live:?}");
        let seen = row.last_seen.expect("seen timestamp");
        assert!(
            seen <= now - 2 && seen >= now - 5,
            "expected real announce age, got {} at now {now}",
            now - seen
        );

        // The trust store carries the same evidence forward for "seen X ago"
        // after a restart.
        let stored = shared
            .store
            .lock()
            .expect("store")
            .get(id)
            .expect("get")
            .expect("trusted");
        let stored_seen = stored.last_seen.expect("stored timestamp");
        assert!(
            stored_seen <= now && stored_seen >= now - 5,
            "stale store timestamp {stored_seen} at now {now}"
        );
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn multi_path_send_runs_files_concurrently_as_one_transfer() {
        let dir = tempfile::tempdir().expect("tempdir");
        let (service, shared, _) = start_test_node(&dir, "sender-node");
        let source_dir = dir.path().join("sources");
        std::fs::create_dir_all(&source_dir).expect("source dir");
        let first = source_dir.join("first.bin");
        let second = source_dir.join("second.bin");
        let first_data: Vec<u8> = (0..600 * 1024).map(|index| (index % 251) as u8).collect();
        let second_data: Vec<u8> = (0..450 * 1024 + 17)
            .map(|index| ((index * 7) % 253) as u8)
            .collect();
        std::fs::write(&first, &first_data).expect("write first");
        std::fs::write(&second, &second_data).expect("write second");

        let receiver_identity = Identity::generate().expect("receiver identity");
        let receiver_fp = receiver_identity.fingerprint();
        let out_dir = dir.path().join("received");
        let listener = service.runtime.block_on(async {
            TcpListener::bind(("127.0.0.1", 0))
                .await
                .expect("bind receiver")
        });
        let port = listener.local_addr().expect("receiver addr").port();
        let running = Arc::new(AtomicBool::new(true));
        let accepted = Arc::new(AtomicU64::new(0));
        let (outcome_tx, outcome_rx) = std_mpsc::channel::<InboundOutcome>();
        let options = Arc::new(InboundOptions {
            device_name: "receiver".into(),
            out_dir: out_dir.clone(),
            out_dir_provider: None,
            conflict: ConflictPolicy::Rename,
            max_bytes: DEFAULT_MAX_BYTES,
            max_items: DEFAULT_MAX_ITEMS,
            limiter: None,
            accept: Arc::new({
                let accepted = Arc::clone(&accepted);
                move |_, _| {
                    accepted.fetch_add(1, Ordering::SeqCst);
                    Some(AcceptedSession {
                        progress: Arc::new(AtomicU64::new(0)),
                        on_file: None,
                        commands: None,
                    })
                }
            }),
            on_outcome: Arc::new(move |outcome| {
                let _ = outcome_tx.send(outcome);
            }),
            on_chat: None,
        });
        let receiver_running = Arc::clone(&running);
        let receiver_task = service.runtime.spawn(async move {
            serve_incoming(&listener, &receiver_identity, options, receiver_running).await;
        });

        let request = json!({
            "cmd": "send",
            "paths": [first.display().to_string(), second.display().to_string()],
            "address": format!("127.0.0.1:{port}"),
            "fingerprint": hex_fingerprint(receiver_fp),
            "chunk_size": 64 * 1024,
            "streams": 2,
        });
        let reply: Value =
            serde_json::from_str(&service.call(&request.to_string())).expect("send json");
        assert_eq!(reply["ok"], true, "{reply}");
        let session_id = reply["data"]["session_id"]
            .as_str()
            .expect("session id")
            .to_owned();

        let expected_total = (first_data.len() + second_data.len()) as u64;
        let deadline = Instant::now() + Duration::from_secs(30);
        let mut final_state = String::new();
        let mut bytes_done = 0_u64;
        let mut files_done = 0_u64;
        while Instant::now() < deadline {
            let poll: Value =
                serde_json::from_str(&service.call(r#"{"cmd":"poll"}"#)).expect("poll json");
            if let Some(transfer) = poll["data"]["transfers"].as_array().and_then(|list| {
                list.iter()
                    .find(|item| item["session_id"] == session_id.as_str())
            }) {
                final_state = transfer["state"].as_str().unwrap_or_default().to_owned();
                bytes_done = transfer["bytes_done"].as_u64().unwrap_or(0);
                files_done = transfer["files_done"].as_u64().unwrap_or(0);
                if final_state != "active" && final_state != "paused" {
                    break;
                }
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(final_state, "completed", "reply={reply}");
        assert_eq!(bytes_done, expected_total);
        assert_eq!(files_done, 2);
        assert_eq!(
            accepted.load(Ordering::SeqCst),
            2,
            "each path must run its own wire session"
        );

        let mut outcomes = Vec::new();
        for _ in 0..2 {
            outcomes.push(
                outcome_rx
                    .recv_timeout(Duration::from_secs(10))
                    .expect("receiver outcome"),
            );
        }
        let mut wire_ids = Vec::new();
        for outcome in &outcomes {
            let report = outcome
                .result
                .as_ref()
                .unwrap_or_else(|error| panic!("receiver outcome failed: {error}"));
            assert_eq!(report.peer_fingerprint, shared.identity.fingerprint());
            wire_ids.push(outcome.session_id);
        }
        wire_ids.sort();
        wire_ids.dedup();
        assert_eq!(wire_ids.len(), 2, "wire sessions must be distinct");
        assert_eq!(
            std::fs::read(out_dir.join("first.bin")).expect("read first"),
            first_data
        );
        assert_eq!(
            std::fs::read(out_dir.join("second.bin")).expect("read second"),
            second_data
        );

        let poll: Value =
            serde_json::from_str(&service.call(r#"{"cmd":"poll"}"#)).expect("poll json");
        let rows = poll["data"]["transfers"]
            .as_array()
            .expect("transfers")
            .iter()
            .filter(|item| item["session_id"] == session_id.as_str())
            .count();
        assert_eq!(rows, 1, "multi-path work stays one UI transfer row");

        running.store(false, Ordering::Relaxed);
        receiver_task.abort();
        let _ = service.call(r#"{"cmd":"stop"}"#);
    }

    #[test]
    fn progress_total_sums_paths_and_skipped_bytes() {
        let first = Arc::new(AtomicU64::new(120));
        let second = Arc::new(AtomicU64::new(80));
        assert_eq!(progress_total(&[first, second], 25), 225);
        assert_eq!(progress_total(&[], 0), 0);
    }
}
