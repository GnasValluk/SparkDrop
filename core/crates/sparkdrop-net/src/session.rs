//! M3 transfer session: one control connection plus N data connections.
//!
//! The wire sequence follows `docs/protocol.md` §1. Control frames travel on the
//! control connection; chunks, batches and coalesced `CHUNK_ACK` frames travel
//! on data connections. Each data connection authenticates with the
//! `session_token` handed out in `ACCEPT` and must present the same certificate
//! as the control connection.
//!
//! A session carries a paged manifest of files and directories. Files smaller
//! than 256 KiB are packed into 4 MiB batches; larger files use the chunk
//! scheduler from M2. Backpressure remains byte-based: a connection may have at
//! most `2 × chunk_size` unacknowledged bytes outstanding.

use std::{
    collections::{HashMap, HashSet, VecDeque},
    fmt,
    net::IpAddr,
    path::{Component, Path, PathBuf},
    sync::{
        Arc, Mutex, RwLock,
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    },
    time::{Duration, Instant, UNIX_EPOCH},
};

#[allow(deprecated)]
use filetime::{FileTime, set_file_mtime};
use fs4::available_space;
use sparkdrop_engine::{
    AdaptiveStreams, BATCH_THRESHOLD, ChunkLayout, HASH_LEN, InFlight, StreamDecision, chunk_hash,
    file_digest_from_chunk_hashes, part_path, safe_join, validate_rel_path,
};
use sparkdrop_proto::{
    Accept, BatchEntry, CAPABILITIES, ChatMessage, ChunkAckEntry, ConflictPolicy, ControlMessage,
    ErrorCode, FileDone, Frame, FrameType, Hello, MAX_BATCH_BYTES, MAX_BATCH_FILES,
    MAX_MANIFEST_ITEMS, MAX_MANIFEST_PAGE, MAX_RESUME_PAGE, ManifestEntry, ManifestEntryKind,
    ManifestPage, Offer, PROTOCOL_VERSION, Platform, ResumeEntry, ResumeQuery, ResumeStatePage,
    SessionDone, SessionResult, decode_batch,
};
use tokio::{
    fs::File,
    io::{AsyncRead, AsyncReadExt, AsyncSeekExt, AsyncWrite, SeekFrom},
    net::{TcpListener, TcpStream},
    sync::{Notify, mpsc, watch},
    task::JoinSet,
    time::timeout,
};
use tokio_rustls::{TlsAcceptor, TlsConnector, client, server};

use crate::{
    AddrError, NetError, PeerAddr, diag_error, diag_info, diag_warn,
    framed::{read_control, read_frame, write_control, write_frame},
    journal::{Journal, JournalRecord, JournalState, SessionId, hex_session, random_session},
    tls::{Identity, SERVER_NAME, fingerprint, hex_fingerprint},
};

/// Frame flag: this is the last chunk of the file.
pub const FLAG_LAST: u8 = 0b0000_0010;

/// Default ceiling for one session (1 TiB). Callers can lower it.
pub const DEFAULT_MAX_BYTES: u64 = 1024 * 1024 * 1024 * 1024;

/// Default ceiling for manifest entries per session.
pub const DEFAULT_MAX_ITEMS: u64 = MAX_MANIFEST_ITEMS;

/// Highest number of data connections on desktop platforms.
pub const MAX_STREAMS_DESKTOP: usize = 8;
/// Highest number of data connections on mobile platforms.
pub const MAX_STREAMS_MOBILE: usize = 4;

const START_STREAMS: usize = 4;
/// Flush an ACK as soon as a chunk/batch is written so the sender can refill
/// its window while the receiver writes the next frame. Waiting for two
/// chunks halved the effective pipeline and added the timer delay to every
/// single-frame batch.
const ACK_BATCH: usize = 1;
const ACK_INTERVAL: Duration = Duration::from_millis(10);
const DATA_HELLO_TIMEOUT: Duration = Duration::from_secs(10);
const ACK_TIMEOUT: Duration = Duration::from_secs(60);
/// Keep retrying a lost session for this long after the last byte of progress
/// before surfacing the failure. Counting from the start of the session ended
/// the retry budget of a 30-minute transfer long before it finished, so every
/// drop after minute five was fatal even though only a few megabytes were left.
const RECONNECT_WINDOW: Duration = Duration::from_secs(5 * 60);
/// The receiver only waits for the sender to come back, so it stays resumable
/// for twice the sender's window before releasing the attempt.
const RECEIVE_RECONNECT_WINDOW: Duration = Duration::from_secs(10 * 60);
const RECONNECT_MAX: Duration = Duration::from_secs(30);
/// Receiver answer when a resume points at a session it has no journal for.
const NO_DURABLE_STATE: &str = "no durable state for this session";
/// How long to wait for a control ERROR that raced with a data failure.
const TERMINAL_GRACE: Duration = Duration::from_millis(500);
const ADAPT_INTERVAL: Duration = Duration::from_secs(2);
/// How long a data frame may wait for its manifest entry before the receiver
/// gives up. Control and data connections are independent, so a batch can
/// arrive before the page that describes it.
const MANIFEST_WAIT: Duration = Duration::from_secs(60);
/// Keep this much space free on the destination volume after an offer.
const FREE_SPACE_RESERVE: u64 = 64 * 1024 * 1024;
/// How long a peer may wait between HELLO and OFFER before it is dropped.
const OFFER_WAIT_TIMEOUT: Duration = Duration::from_secs(30);
/// Default number of connections one address may open back to back. One
/// transfer uses a control connection plus up to [`MAX_STREAMS_DESKTOP`] data
/// connections, so the old burst of 8 silently dropped the ninth connection
/// (for example a `fast_lan` send with 8 streams, or an adaptive pool growing
/// past 7). The burst still bounds connection floods while leaving room for
/// every stream of an active transfer and its reconnect attempt.
pub const CONNECT_BURST: u32 = 32;
/// After the burst, one new connection per address every this often.
pub const CONNECT_INTERVAL: Duration = Duration::from_secs(2);
/// Addresses tracked before idle buckets are pruned.
const LIMITER_SLOTS: usize = 256;
/// Bound the sender's work queue so a huge scan cannot outrun the workers.
const WORK_QUEUE_LIMIT: usize = 4096;
/// Entries produced by one scan page.
const SCAN_PAGE: usize = 256;

/// Shared byte counter used by the CLI to render progress without the engine
/// knowing anything about the UI.
pub type Progress = Arc<AtomicU64>;

/// Callback invoked with the offer and the sender certificate fingerprint
/// before a transfer is accepted.
pub type ConfirmFn = Box<dyn Fn(&Offer, [u8; 32]) -> bool + Send + Sync>;

/// Lifecycle of one manifest file as reported to the UI (`file_event`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileStatus {
    /// Known, but no bytes have been transferred yet.
    Pending,
    /// The receiver verified the file and it is in its final place.
    Completed,
    /// The receiver skipped the file because it already existed.
    Skipped,
}

/// One `file_event` for the UI: a manifest file and its current status.
#[derive(Debug, Clone)]
pub struct FileEvent {
    pub file_id: u32,
    pub path: String,
    pub size: u64,
    pub status: FileStatus,
}

/// Callback invoked as each file moves through a session.
pub type FileCallback = Arc<dyn Fn(FileEvent) + Send + Sync>;

fn emit_file(
    callback: &Option<FileCallback>,
    file_id: u32,
    path: &str,
    size: u64,
    status: FileStatus,
) {
    if let Some(callback) = callback {
        callback(FileEvent {
            file_id,
            path: path.to_owned(),
            size,
            status,
        });
    }
}

/// Runtime command accepted by [`SendOptions::commands`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionCommand {
    Pause,
    Resume,
    Cancel,
}

/// Options for [`send_path`] / [`send_file`].
pub struct SendOptions {
    pub device_name: String,
    /// Pin the receiver certificate. `None` accepts any certificate and is
    /// intended only for first contact or tests.
    pub expected_fingerprint: Option<[u8; 32]>,
    pub progress: Option<Progress>,
    /// Override the chunk size. Tests use small chunks; production leaves it
    /// `None` to use the platform rule.
    pub chunk_size: Option<usize>,
    /// Fixed number of data connections. `None` enables the adaptive
    /// controller (start at 2, grow towards 8 on desktop).
    pub streams: Option<usize>,
    /// Continue a previous session instead of starting a new one.
    pub resume: Option<SessionId>,
    /// Use this exact id for a new session instead of generating one. Ignored
    /// when [`Self::resume`] is set.
    pub session_id: Option<SessionId>,
    /// Bytes/items the caller already counted for this path. A fresh folder is
    /// scanned on the wire, so without this estimate the OFFER would say 0 B
    /// and the receiver would show an empty transfer until it finished.
    pub estimated_bytes: Option<u64>,
    pub estimated_items: Option<u64>,
    /// Pause/resume/cancel from the UI or a test.
    pub commands: Option<mpsc::UnboundedReceiver<SessionCommand>>,
    /// Per-file status updates for the UI.
    pub on_file: Option<FileCallback>,
    /// Bind every outgoing socket to this local address. `None` lets the OS
    /// choose the interface (manual IP, unusual networks).
    pub local_ip: Option<IpAddr>,
    /// Candidate routes tried in order for the control connection. The winning
    /// route's local address is reused for all data connections. Empty keeps
    /// the single `addr` argument passed to [`send_path`].
    pub routes: Vec<crate::RouteCandidate>,
    /// Receives the route that carried the control connection for the latest
    /// attempt. Callers use it to attribute a later failure to the path that
    /// actually ran instead of guessing from the preference order.
    pub route_trace: Option<Arc<Mutex<Option<crate::RouteCandidate>>>>,
    /// Test hook: drop a data connection each time the cumulative payload
    /// crosses one of these byte offsets. The reconnect path must recover
    /// without losing data.
    #[doc(hidden)]
    pub drop_at_bytes: Option<Vec<u64>>,
}

impl fmt::Debug for SendOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SendOptions")
            .field("device_name", &self.device_name)
            .field("expected_fingerprint", &self.expected_fingerprint)
            .field("has_progress", &self.progress.is_some())
            .field("chunk_size", &self.chunk_size)
            .field("streams", &self.streams)
            .field("resume", &self.resume.map(|id| hex_session(&id)))
            .field("session_id", &self.session_id.map(|id| hex_session(&id)))
            .field("estimated_bytes", &self.estimated_bytes)
            .field("estimated_items", &self.estimated_items)
            .field("has_commands", &self.commands.is_some())
            .field("has_file_events", &self.on_file.is_some())
            .field("local_ip", &self.local_ip)
            .field("routes", &self.routes.len())
            .field("has_route_trace", &self.route_trace.is_some())
            .field("drop_at_bytes", &self.drop_at_bytes)
            .finish()
    }
}

impl SendOptions {
    #[must_use]
    pub fn new(device_name: impl Into<String>) -> Self {
        Self {
            device_name: device_name.into(),
            expected_fingerprint: None,
            progress: None,
            chunk_size: None,
            streams: None,
            resume: None,
            session_id: None,
            estimated_bytes: None,
            estimated_items: None,
            commands: None,
            on_file: None,
            local_ip: None,
            routes: Vec::new(),
            route_trace: None,
            drop_at_bytes: None,
        }
    }
}

#[derive(Debug)]
struct Bucket {
    tokens: f64,
    updated: Instant,
}

/// Per-address token bucket for inbound control connections.
///
/// [`receive_once`] handles one session at a time, so concurrency is already
/// bounded by design. This stops a single address from retrying faster than
/// [`CONNECT_INTERVAL`] after [`CONNECT_BURST`] quick attempts. Callers must
/// share one limiter across calls because `receive_once` returns when its
/// session ends.
#[derive(Debug)]
pub struct ConnectionLimiter {
    buckets: Mutex<HashMap<IpAddr, Bucket>>,
}

impl Default for ConnectionLimiter {
    fn default() -> Self {
        Self::new()
    }
}

impl ConnectionLimiter {
    #[must_use]
    pub fn new() -> Self {
        Self {
            buckets: Mutex::new(HashMap::new()),
        }
    }

    /// Record one connection attempt from `addr`. `false` means "drop it".
    #[must_use]
    pub fn admit(&self, addr: IpAddr) -> bool {
        self.admit_at(addr, Instant::now())
    }

    fn admit_at(&self, addr: IpAddr, now: Instant) -> bool {
        let burst = f64::from(CONNECT_BURST);
        let mut buckets = self
            .buckets
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if buckets.len() >= LIMITER_SLOTS {
            // Keep memory bounded under address rotation by evicting the
            // least recently seen address.
            if let Some(oldest) = buckets
                .iter()
                .min_by_key(|(_, bucket)| bucket.updated)
                .map(|(addr, _)| *addr)
            {
                buckets.remove(&oldest);
            }
        }
        let refill = 1.0 / CONNECT_INTERVAL.as_secs_f64();
        let bucket = buckets.entry(addr).or_insert(Bucket {
            tokens: burst,
            updated: now,
        });
        let elapsed = now.saturating_duration_since(bucket.updated).as_secs_f64();
        bucket.tokens = (bucket.tokens + elapsed * refill).min(burst);
        bucket.updated = now;
        if bucket.tokens >= 1.0 {
            bucket.tokens -= 1.0;
            true
        } else {
            false
        }
    }
}

/// Options for [`receive_once`].
pub struct ReceiveOptions {
    pub device_name: String,
    pub out_dir: PathBuf,
    /// Pin the sender certificate.
    pub expected_fingerprint: Option<[u8; 32]>,
    /// What to do when a destination file already exists.
    pub conflict: ConflictPolicy,
    /// Reject sessions larger than this many bytes.
    pub max_bytes: u64,
    /// Reject sessions with more manifest entries than this.
    pub max_items: u64,
    pub confirm: ConfirmFn,
    pub progress: Option<Progress>,
    /// Per-file status updates for the UI.
    pub on_file: Option<FileCallback>,
    /// Shared per-address limiter for inbound control connections. `None`
    /// accepts every connection; the node shares one limiter across sessions.
    pub limiter: Option<Arc<ConnectionLimiter>>,
}

impl fmt::Debug for ReceiveOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ReceiveOptions")
            .field("device_name", &self.device_name)
            .field("out_dir", &self.out_dir)
            .field("expected_fingerprint", &self.expected_fingerprint)
            .field("conflict", &self.conflict)
            .field("max_bytes", &self.max_bytes)
            .field("max_items", &self.max_items)
            .field("has_progress", &self.progress.is_some())
            .field("has_file_events", &self.on_file.is_some())
            .field("has_limiter", &self.limiter.is_some())
            .finish_non_exhaustive()
    }
}

impl ReceiveOptions {
    #[must_use]
    pub fn auto_accept(device_name: impl Into<String>, out_dir: impl Into<PathBuf>) -> Self {
        Self {
            device_name: device_name.into(),
            out_dir: out_dir.into(),
            expected_fingerprint: None,
            conflict: ConflictPolicy::Rename,
            max_bytes: DEFAULT_MAX_BYTES,
            max_items: DEFAULT_MAX_ITEMS,
            confirm: Box::new(|_, _| true),
            progress: None,
            on_file: None,
            limiter: None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct SendReport {
    pub bytes: u64,
    pub files: u64,
    pub elapsed: Duration,
    /// BLAKE3 over every file digest in manifest order.
    pub digest: [u8; 32],
    pub peer_fingerprint: [u8; 32],
    /// Number of data connections used (including adaptively added ones).
    pub streams: usize,
    pub skipped_files: u64,
    pub skipped_bytes: u64,
    /// Identifier that can be passed to a later `send --resume`.
    pub session_id: SessionId,
    /// Chunks and batches put on the wire, including retries.
    pub wire_bytes: u64,
    /// How many times the session had to reconnect.
    pub reconnects: u32,
    /// The caller asked to resume, but the receiver no longer had the journal,
    /// so the transfer ran again from the first byte under the same session id.
    pub restarted_from_scratch: bool,
    /// Route that actually carried the control connection, when discovery
    /// produced candidates. Used to feed the scoring cache.
    pub route: Option<crate::RouteCandidate>,
    /// Time from TCP connect start to the route being chosen.
    pub connect_rtt_ms: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct ReceiveReport {
    /// Receive root. Individual files live beneath it.
    pub path: PathBuf,
    pub bytes: u64,
    pub files: u64,
    pub skipped_files: u64,
    pub skipped_bytes: u64,
    pub elapsed: Duration,
    /// BLAKE3 over every file digest in manifest order.
    pub digest: [u8; 32],
    pub peer_fingerprint: [u8; 32],
    pub session_id: SessionId,
}

/// Send one file. Kept as a convenience wrapper around [`send_path`].
pub async fn send_file(
    addr: &PeerAddr,
    file: &Path,
    identity: &Identity,
    options: SendOptions,
) -> Result<SendReport, NetError> {
    send_path(addr, file, identity, options).await
}

/// Send a file or directory tree. Directories retain their own name beneath the
/// receiver's root; symlinks are skipped in v1.
pub async fn send_path(
    addr: &PeerAddr,
    input: &Path,
    identity: &Identity,
    mut options: SendOptions,
) -> Result<SendReport, NetError> {
    let input = input.canonicalize().map_err(NetError::Io)?;
    let metadata = tokio::fs::metadata(&input).await.map_err(NetError::Io)?;
    if !metadata.is_file() && !metadata.is_dir() {
        return Err(NetError::NotAFile(input.display().to_string()));
    }
    let name = input
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| NetError::MissingFileName(input.display().to_string()))?
        .to_owned();
    validate_rel_path(&name)?;

    let class = current_class();
    let session_id = match options.resume.or(options.session_id) {
        Some(id) => id,
        None => random_session().map_err(|(_, message)| NetError::Protocol(message))?,
    };
    let progress = options
        .progress
        .clone()
        .unwrap_or_else(|| Arc::new(AtomicU64::new(0)));
    let started = Instant::now();
    let start_progress = progress.load(Ordering::Relaxed);
    let digests: Arc<Mutex<Vec<Option<[u8; 32]>>>> = Arc::new(Mutex::new(Vec::new()));
    let paused = Arc::new(AtomicBool::new(false));
    let cancelled = Arc::new(AtomicBool::new(false));
    let pause_notify = Arc::new(Notify::new());
    // Test hook thresholds are relative to the first attempt, so repeated
    // attempts keep dropping at the intended points of the logical transfer.
    let drop_marks = options.drop_at_bytes.as_ref().map(|marks| {
        let base = start_progress;
        let mut marks: Vec<u64> = marks
            .iter()
            .map(|mark| base.saturating_add(*mark))
            .collect();
        marks.sort_unstable();
        Arc::new(Mutex::new(marks))
    });
    let control_slot: Arc<Mutex<Option<mpsc::Sender<ControlMessage>>>> = Arc::new(Mutex::new(None));

    let command_task = options.commands.take().map(|mut commands| {
        let paused = Arc::clone(&paused);
        let cancelled = Arc::clone(&cancelled);
        let pause_notify = Arc::clone(&pause_notify);
        let control_slot = Arc::clone(&control_slot);
        let session_text = hex_session(&session_id);
        tokio::spawn(async move {
            while let Some(command) = commands.recv().await {
                match command {
                    SessionCommand::Pause => {
                        paused.store(true, Ordering::Relaxed);
                        let sender = control_slot.lock().expect("control slot").clone();
                        if let Some(tx) = sender {
                            let _ = tx
                                .send(ControlMessage::Pause {
                                    session_id: session_text.clone(),
                                })
                                .await;
                        }
                    }
                    SessionCommand::Resume => {
                        paused.store(false, Ordering::Relaxed);
                        pause_notify.notify_waiters();
                        let sender = control_slot.lock().expect("control slot").clone();
                        if let Some(tx) = sender {
                            let _ = tx
                                .send(ControlMessage::Resume {
                                    session_id: session_text.clone(),
                                })
                                .await;
                        }
                    }
                    SessionCommand::Cancel => {
                        cancelled.store(true, Ordering::Relaxed);
                        pause_notify.notify_waiters();
                        let sender = control_slot.lock().expect("control slot").clone();
                        if let Some(tx) = sender {
                            let _ = tx
                                .send(ControlMessage::Cancel {
                                    reason: "sender cancelled".into(),
                                })
                                .await;
                        }
                    }
                }
            }
        })
    });

    let mut plan: Option<TransferPlan> = None;
    let mut reconnects = 0_u32;
    // `resume` says whether the next attempt asks the receiver for its durable
    // state. It only becomes true once a manifest exists (or the caller asked
    // to continue an older session).
    let mut resume = options.resume.is_some();
    // The retry budget restarts on every byte of progress. A long transfer over
    // a bad link therefore keeps its full window until it actually stalls,
    // instead of losing it five minutes after it began.
    let mut last_progress_at = Instant::now();
    let mut last_bytes = progress.load(Ordering::Relaxed);
    let mut restarted_from_scratch = false;
    // Only a "Continue" needs a user-visible note when its journal is gone; a
    // fresh send that happens to land on a receiver without state is routine.
    let resume_requested = options.resume.is_some();
    let mut falls_back = false;

    loop {
        let result = run_send_attempt(
            addr,
            identity,
            &options,
            &input,
            &name,
            metadata.is_dir(),
            class,
            session_id,
            resume,
            started,
            &mut plan,
            &digests,
            &progress,
            &paused,
            &cancelled,
            &pause_notify,
            &drop_marks,
            &control_slot,
        )
        .await;
        let now = Instant::now();
        let bytes = progress.load(Ordering::Relaxed);
        if bytes > last_bytes {
            last_bytes = bytes;
            last_progress_at = now;
        }
        match result {
            Ok(mut report) => {
                if let Some(task) = &command_task {
                    task.abort();
                }
                report.reconnects = reconnects;
                report.session_id = session_id;
                report.restarted_from_scratch = restarted_from_scratch;
                report.wire_bytes = progress
                    .load(Ordering::Relaxed)
                    .saturating_sub(start_progress);
                return Ok(report);
            }
            Err(_) if cancelled.load(Ordering::Relaxed) => {
                // Never reconnect a session the user already cancelled.
                if let Some(task) = &command_task {
                    task.abort();
                }
                return Err(NetError::Rejected {
                    code: ErrorCode::CANCELLED,
                    message: "sender cancelled".into(),
                });
            }
            // "Continue" pointed at a session the receiver no longer has. The
            // user still wants the files, so restart that id from zero instead
            // of failing the card with a message nobody can act on. A second
            // rejection of the same kind is terminal: a peer that keeps
            // forgetting the journal must not turn into an endless loop.
            Err(NetError::Rejected { code, ref message })
                if code == ErrorCode::REJECTED
                    && resume
                    && plan.is_none()
                    && !falls_back
                    && message.contains(NO_DURABLE_STATE) =>
            {
                diag_warn!(
                    "session {}: {message}; restarting the transfer from scratch",
                    hex_session(&session_id)
                );
                resume = false;
                options.resume = None;
                options.session_id = Some(session_id);
                falls_back = true;
                restarted_from_scratch = resume_requested;
            }
            Err(error)
                if error.is_retryable()
                    && now.duration_since(last_progress_at) < RECONNECT_WINDOW =>
            {
                reconnects += 1;
                // Any later attempt must ask the receiver for its journal: the
                // first attempt may already have created one even when the scan
                // did not finish. A receiver that has none answers REJECTED and
                // the arm above restarts the session from scratch.
                resume = true;
                let delay = reconnect_delay(reconnects);
                diag_warn!(
                    "session {} lost after {} B: {error}; reconnecting in {:?} (attempt {reconnects})",
                    hex_session(&session_id),
                    bytes.saturating_sub(start_progress),
                    delay
                );
                tokio::time::sleep(delay).await;
            }
            Err(error) => {
                diag_error!(
                    "session {} gave up after {reconnects} reconnects and {} B: {error}",
                    hex_session(&session_id),
                    bytes.saturating_sub(start_progress)
                );
                if let Some(task) = &command_task {
                    task.abort();
                }
                return Err(error);
            }
        }
    }
}

/// Everything the sender needs to replay a manifest and rebuild work after a
/// reconnect. Built once, reused by every retry.
struct TransferPlan {
    manifest: Vec<ManifestEntry>,
    file_order: Vec<u32>,
    chunk_files: Vec<Arc<ChunkFile>>,
    batches: Vec<Arc<BatchWork>>,
    sent_files: u64,
    sent_bytes: u64,
}

fn reconnect_delay(attempt: u32) -> Duration {
    let shift = attempt.saturating_sub(1).min(5);
    Duration::from_secs(1_u64 << shift).min(RECONNECT_MAX)
}

/// One connection attempt. A retry reuses `plan` and asks the receiver for its
/// durable chunk state before sending anything again.
#[allow(clippy::too_many_arguments)]
async fn run_send_attempt(
    addr: &PeerAddr,
    identity: &Identity,
    options: &SendOptions,
    input: &Path,
    name: &str,
    is_dir: bool,
    class: sparkdrop_engine::DeviceClass,
    session_id: SessionId,
    resume: bool,
    started: Instant,
    plan: &mut Option<TransferPlan>,
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    progress: &Progress,
    paused: &Arc<AtomicBool>,
    cancelled: &Arc<AtomicBool>,
    pause_notify: &Arc<Notify>,
    drop_marks: &Option<Arc<Mutex<Vec<u64>>>>,
    control_slot: &Arc<Mutex<Option<mpsc::Sender<ControlMessage>>>>,
) -> Result<SendReport, NetError> {
    let config = identity.client_config(options.expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let (mut control, data_addr, local_ip, route, connect_rtt) =
        connect_control(&connector, addr, options).await?;
    if let Some(trace) = options.route_trace.as_ref() {
        if let Ok(mut slot) = trace.lock() {
            *slot = route.clone();
        }
    }
    let peer_fingerprint = peer_fingerprint(control.get_ref().1.peer_certificates())?;

    write_control(
        &mut control,
        &ControlMessage::Hello(hello(identity, &options.device_name)),
    )
    .await?;
    match read_control(&mut control).await? {
        ControlMessage::HelloAck(hello) => check_version(&hello)?,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected HELLO_ACK, got {other:?}"
            )));
        }
    }

    let (estimated_bytes, estimated_items) = match plan {
        Some(plan) => (plan.sent_bytes, plan.sent_files),
        None => {
            // Fresh sends scan on the wire. Callers that already walked the
            // path pass a real estimate so the OFFER carries a size; the scan
            // remains authoritative for the manifest itself.
            let file_bytes = if is_dir {
                0
            } else {
                tokio::fs::metadata(input)
                    .await
                    .map(|metadata| metadata.len())
                    .unwrap_or(0)
            };
            (
                options.estimated_bytes.unwrap_or(file_bytes),
                options
                    .estimated_items
                    .unwrap_or(if is_dir { 0 } else { 1 }),
            )
        }
    };
    write_control(
        &mut control,
        &ControlMessage::Offer(Offer {
            session_id,
            resume,
            session_name: name.to_owned(),
            scanning: plan.is_none() && is_dir,
            estimated_bytes,
            estimated_items,
        }),
    )
    .await?;
    let token = match read_control(&mut control).await? {
        ControlMessage::Accept(accept) if accept.session_id == session_id => accept.session_token,
        ControlMessage::Accept(_) => {
            return Err(NetError::Protocol(
                "receiver accepted a different session id".into(),
            ));
        }
        ControlMessage::Reject { code, message } => {
            return Err(NetError::Rejected { code, message });
        }
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected ACCEPT, got {other:?}"
            )));
        }
    };

    diag_info!(
        "session {} accepted by {} ({})",
        hex_session(&session_id),
        data_addr,
        if resume { "resume" } else { "fresh" }
    );

    let (control_tx, control_rx) = mpsc::channel::<ControlMessage>(256);
    let writer_failure = Arc::new(Mutex::new(None::<String>));
    let (control_reader, control_writer) = tokio::io::split(control);
    let writer_task = tokio::spawn(run_control_writer(
        control_writer,
        control_rx,
        Arc::clone(&writer_failure),
    ));
    let (event_tx, mut event_rx) = mpsc::channel::<ControlMessage>(64);
    let reader_task = tokio::spawn(run_control_reader(
        control_reader,
        control_tx.clone(),
        event_tx,
    ));
    *control_slot.lock().expect("control slot") = Some(control_tx.clone());
    let _tasks = AbortTasks(vec![writer_task.abort_handle(), reader_task.abort_handle()]);

    if let Some(stored) = plan.as_ref() {
        send_manifest(&control_tx, &stored.manifest).await?;
    }

    let queue = Arc::new(WorkQueue::new());
    let worker = SenderWorker {
        // Data connections must use the peer address that won the control
        // connection, not the pre-failover candidate.
        addr: data_addr,
        local_ip,
        identity: identity.clone(),
        expected: Some(options.expected_fingerprint.unwrap_or(peer_fingerprint)),
        token,
        queue: Arc::clone(&queue),
        control_tx: control_tx.clone(),
        digests: Arc::clone(digests),
        progress: Arc::clone(progress),
        override_chunk: options.chunk_size,
        paused: Arc::clone(paused),
        cancelled: Arc::clone(cancelled),
        pause_notify: Arc::clone(pause_notify),
        drop_marks: drop_marks.clone(),
    };
    let max = max_streams(class);
    let initial = options.streams.unwrap_or(START_STREAMS).clamp(1, max);
    let fixed = options.streams.is_some();

    if plan.is_none() {
        // First attempt: pipeline the scan with the data path. When the caller
        // asked to resume an existing session we must wait for RESUME_STATE
        // before queueing any work, otherwise chunks the receiver already owns
        // would be sent twice.
        let defer_work = resume;
        let mut pool = tokio::spawn(run_stream_pool(
            worker.clone(),
            initial,
            max,
            fixed,
            Arc::clone(progress),
        ));
        let mut built = TransferPlan {
            manifest: Vec::new(),
            file_order: Vec::new(),
            chunk_files: Vec::new(),
            batches: Vec::new(),
            sent_files: 0,
            sent_bytes: 0,
        };
        let mut batch_id = 0_u32;
        let mut pending = PendingBatch::default();
        let mut scan = spawn_scan(input.to_path_buf(), class)?;
        loop {
            let next = tokio::select! {
                page = scan.recv() => page,
                result = &mut pool => {
                    let error = match result {
                        Ok(Ok(streams)) => NetError::Protocol(format!(
                            "worker pool stopped before the scan ended ({streams} streams)"
                        )),
                        Ok(Err(error)) => error,
                        Err(error) => NetError::Protocol(format!("worker pool failed: {error}")),
                    };
                    if error.is_retryable() {
                        if let Some(terminal) = terminal_error(&mut event_rx, TERMINAL_GRACE).await {
                            return Err(terminal);
                        }
                    }
                    return Err(error);
                }
                event = event_rx.recv() => {
                    handle_sender_control_event(event, paused, pause_notify, cancelled)?;
                    continue;
                }
            };
            let page = match next {
                Some(Ok(page)) => page,
                Some(Err(error)) => return Err(NetError::Protocol(error)),
                None => {
                    return Err(NetError::Protocol(
                        "scan ended without a final manifest page".into(),
                    ));
                }
            };
            let last = page.last;
            let mut entries = Vec::with_capacity(page.items.len());
            for item in page.items {
                match item {
                    ScannedItem::Dir(entry) => {
                        built.manifest.push(entry.clone());
                        entries.push(entry);
                    }
                    ScannedItem::File(entry, source) => {
                        built.sent_files += 1;
                        built.sent_bytes = built
                            .sent_bytes
                            .checked_add(source.size)
                            .ok_or_else(|| NetError::Protocol("session size overflow".into()))?;
                        built.file_order.push(source.file_id);
                        reserve_digest_slot(digests, source.file_id);

                        let mut entry = entry;
                        if source.size < BATCH_THRESHOLD {
                            if pending.needs_new(source.size) {
                                flush_batch_to(&mut built.batches, &mut pending, &mut batch_id);
                            }
                            if pending.id == 0 {
                                pending.id = next_batch_id(&mut batch_id);
                            }
                            pending.files.push(BatchFileSource {
                                file_id: source.file_id,
                                path: source.path,
                                size: source.size,
                            });
                            pending.bytes += source.size;
                            entry.batch_id = pending.id;
                            entry.chunk_size = 0;
                        } else {
                            let chunk_size =
                                chunk_size_for(source.size, options.chunk_size, class)?;
                            let layout = ChunkLayout::new(source.size, chunk_size);
                            if layout.chunk_count() == 0 {
                                return Err(NetError::Protocol(
                                    "non-empty file has no chunks".into(),
                                ));
                            }
                            let file =
                                Arc::new(ChunkFile::new(source.file_id, source.path, layout));
                            entry.batch_id = 0;
                            entry.chunk_size = layout.chunk_size();
                            built.chunk_files.push(Arc::clone(&file));
                            if !defer_work {
                                queue.push(WorkItem::Chunk(file)).await?;
                            }
                        }
                        built.manifest.push(entry.clone());
                        entries.push(entry);
                    }
                }
            }
            control_tx
                .send(ControlMessage::ManifestPage(ManifestPage { entries, last }))
                .await
                .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
            if last {
                break;
            }
        }
        flush_batch_to(&mut built.batches, &mut pending, &mut batch_id);
        // Store the plan before waiting so a disconnect mid-transfer can resume
        // with the exact same manifest and file ids.
        *plan = Some(built);
        let stored = plan.as_ref().expect("plan");
        for entry in &stored.manifest {
            if entry.kind == ManifestEntryKind::File {
                emit_file(
                    &options.on_file,
                    entry.file_id,
                    &entry.rel_path,
                    entry.size,
                    FileStatus::Pending,
                );
            }
        }
        let remote_completed = if defer_work {
            let remote_completed = collect_resume_state(
                &control_tx,
                &mut event_rx,
                session_id,
                stored,
                digests,
                paused,
                pause_notify,
                cancelled,
            )
            .await?;
            enqueue_missing(stored, &remote_completed, digests, &queue).await?;
            remote_completed
        } else {
            for batch in &stored.batches {
                queue.push(WorkItem::Batch(Arc::clone(batch))).await?;
            }
            HashSet::new()
        };
        queue.close();
        let streams = wait_pool(&mut pool, &mut event_rx, paused, pause_notify, cancelled).await?;
        return finish_attempt(
            &control_tx,
            &mut event_rx,
            stored,
            digests,
            peer_fingerprint,
            started,
            streams,
            &remote_completed,
            &options.on_file,
            route.clone(),
            connect_rtt,
        )
        .await;
    }

    let stored = plan.as_ref().expect("plan");
    let remote_completed = collect_resume_state(
        &control_tx,
        &mut event_rx,
        session_id,
        stored,
        digests,
        paused,
        pause_notify,
        cancelled,
    )
    .await?;

    let mut pool = tokio::spawn(run_stream_pool(
        worker,
        initial,
        max,
        fixed,
        Arc::clone(progress),
    ));
    enqueue_missing(stored, &remote_completed, digests, &queue).await?;
    queue.close();
    let streams = wait_pool(&mut pool, &mut event_rx, paused, pause_notify, cancelled).await?;
    finish_attempt(
        &control_tx,
        &mut event_rx,
        stored,
        digests,
        peer_fingerprint,
        started,
        streams,
        &remote_completed,
        &options.on_file,
        route,
        connect_rtt,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
async fn collect_resume_state(
    control_tx: &mpsc::Sender<ControlMessage>,
    event_rx: &mut mpsc::Receiver<ControlMessage>,
    session_id: SessionId,
    plan: &TransferPlan,
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    paused: &Arc<AtomicBool>,
    pause_notify: &Arc<Notify>,
    cancelled: &Arc<AtomicBool>,
) -> Result<HashSet<u32>, NetError> {
    control_tx
        .send(ControlMessage::ResumeQuery(ResumeQuery { session_id }))
        .await
        .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
    let mut remote_completed = HashSet::new();
    loop {
        match event_rx.recv().await {
            Some(ControlMessage::ResumeStatePage(page)) => {
                if page.session_id != session_id {
                    return Err(NetError::Protocol(
                        "resume state for another session".into(),
                    ));
                }
                for entry in page.entries {
                    apply_resume_entry(plan, digests, entry, &mut remote_completed)?;
                }
                if page.last {
                    return Ok(remote_completed);
                }
            }
            Some(ControlMessage::Error { code, message }) => {
                return Err(NetError::Peer { code, message });
            }
            Some(ControlMessage::Cancel { reason }) => {
                return Err(NetError::Rejected {
                    code: ErrorCode::CANCELLED,
                    message: reason,
                });
            }
            Some(other) => {
                handle_sender_control_event(Some(other), paused, pause_notify, cancelled)?;
            }
            None => {
                return Err(NetError::Disconnected(
                    "control connection closed during resume".into(),
                ));
            }
        }
    }
}

async fn enqueue_missing(
    plan: &TransferPlan,
    remote_completed: &HashSet<u32>,
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    queue: &Arc<WorkQueue>,
) -> Result<(), NetError> {
    for file in &plan.chunk_files {
        if remote_completed.contains(&file.file_id) {
            continue;
        }
        file.rewind();
        if file.has_missing_chunks() {
            queue.push(WorkItem::Chunk(Arc::clone(file))).await?;
        }
    }
    for batch in &plan.batches {
        let missing = batch
            .files
            .iter()
            .any(|file| digest_for_opt(digests, file.file_id).is_none());
        if missing {
            queue.push(WorkItem::Batch(Arc::clone(batch))).await?;
        }
    }
    Ok(())
}

async fn send_manifest(
    control_tx: &mpsc::Sender<ControlMessage>,
    manifest: &[ManifestEntry],
) -> Result<(), NetError> {
    let total = manifest.len();
    if total == 0 {
        return control_tx
            .send(ControlMessage::ManifestPage(ManifestPage {
                entries: Vec::new(),
                last: true,
            }))
            .await
            .map_err(|_| NetError::Protocol("control writer stopped".into()));
    }
    for (index, chunk) in manifest.chunks(MAX_MANIFEST_PAGE).enumerate() {
        let last = (index + 1) * MAX_MANIFEST_PAGE >= total;
        control_tx
            .send(ControlMessage::ManifestPage(ManifestPage {
                entries: chunk.to_vec(),
                last,
            }))
            .await
            .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
    }
    Ok(())
}

fn bit_is_set(bits: &[u8], index: usize) -> bool {
    bits.get(index / 8)
        .is_some_and(|byte| byte & (1 << (index % 8)) != 0)
}

fn apply_resume_entry(
    plan: &TransferPlan,
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    entry: ResumeEntry,
    remote_completed: &mut HashSet<u32>,
) -> Result<(), NetError> {
    if entry.completed {
        let digest = entry.digest.ok_or_else(|| {
            NetError::Protocol(format!(
                "resume entry {} is complete without a digest",
                entry.file_id
            ))
        })?;
        record_digest(digests, entry.file_id, digest);
        remote_completed.insert(entry.file_id);
        return Ok(());
    }
    if entry.chunks.is_empty() {
        return Ok(());
    }
    let file = plan
        .chunk_files
        .iter()
        .find(|file| file.file_id == entry.file_id)
        .ok_or_else(|| {
            NetError::Protocol(format!(
                "resume entry {} is not a chunk file",
                entry.file_id
            ))
        })?;
    let count = file.layout.chunk_count() as usize;
    if entry.hashes.len() != count {
        return Err(NetError::Protocol(format!(
            "resume entry {} has {} hashes, expected {count}",
            entry.file_id,
            entry.hashes.len()
        )));
    }
    let mut hashes = file.hashes.lock().expect("hash table lock");
    // The receiver is authoritative: anything it does not confirm must be sent
    // again, including chunks that were written but never acknowledged.
    hashes.fill(None);
    for (index, hash) in entry.hashes.iter().enumerate() {
        if bit_is_set(&entry.chunks, index) {
            hashes[index] = Some(*hash);
        }
    }
    Ok(())
}

async fn wait_pool(
    pool: &mut tokio::task::JoinHandle<Result<usize, NetError>>,
    event_rx: &mut mpsc::Receiver<ControlMessage>,
    paused: &Arc<AtomicBool>,
    pause_notify: &Arc<Notify>,
    cancelled: &Arc<AtomicBool>,
) -> Result<usize, NetError> {
    loop {
        tokio::select! {
            result = &mut *pool => {
                let error = match result {
                    Ok(Ok(streams)) => return Ok(streams),
                    Ok(Err(error)) => error,
                    Err(error) => NetError::Protocol(format!("worker pool failed: {error}")),
                };
                // A receiver rejection and the data-connection teardown race
                // through separate sockets. Prefer the terminal control message
                // so a policy error is not misreported as a retryable drop.
                if error.is_retryable() {
                    if let Some(terminal) = terminal_error(event_rx, TERMINAL_GRACE).await {
                        return Err(terminal);
                    }
                }
                return Err(error);
            }
            event = event_rx.recv() => {
                handle_sender_control_event(event, paused, pause_notify, cancelled)?;
            }
        }
    }
}

/// Wait a short while for an ERROR/CANCEL frame that raced with a data failure.
async fn terminal_error(
    event_rx: &mut mpsc::Receiver<ControlMessage>,
    window: Duration,
) -> Option<NetError> {
    timeout(window, async {
        loop {
            match event_rx.recv().await {
                Some(ControlMessage::Error { code, message }) => {
                    return Some(NetError::Peer { code, message });
                }
                Some(ControlMessage::Cancel { reason }) => {
                    return Some(NetError::Rejected {
                        code: ErrorCode::CANCELLED,
                        message: reason,
                    });
                }
                Some(_) => {}
                None => return None,
            }
        }
    })
    .await
    .ok()
    .flatten()
}

#[allow(clippy::too_many_arguments)]
async fn finish_attempt(
    control_tx: &mpsc::Sender<ControlMessage>,
    event_rx: &mut mpsc::Receiver<ControlMessage>,
    plan: &TransferPlan,
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    peer_fingerprint: [u8; 32],
    started: Instant,
    streams: usize,
    remote_completed: &HashSet<u32>,
    on_file: &Option<FileCallback>,
    route: Option<crate::RouteCandidate>,
    connect_rtt_ms: Option<u32>,
) -> Result<SendReport, NetError> {
    for file in &plan.chunk_files {
        if remote_completed.contains(&file.file_id) {
            continue;
        }
        let digest = file.finish_digest()?;
        record_digest(digests, file.file_id, digest);
    }
    for file in &plan.chunk_files {
        if remote_completed.contains(&file.file_id) {
            continue;
        }
        let digest = digest_for(digests, file.file_id)?;
        control_tx
            .send(ControlMessage::FileDone(FileDone {
                file_id: file.file_id,
                digest,
            }))
            .await
            .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
    }
    for entry in &plan.manifest {
        if entry.kind != ManifestEntryKind::File {
            continue;
        }
        let status = if remote_completed.contains(&entry.file_id) {
            FileStatus::Skipped
        } else {
            FileStatus::Completed
        };
        emit_file(on_file, entry.file_id, &entry.rel_path, entry.size, status);
    }

    let digest = digest_from_digests(digests, &plan.file_order)?;
    control_tx
        .send(ControlMessage::SessionDone(SessionDone {
            files: plan.sent_files,
            bytes: plan.sent_bytes,
            skipped_files: 0,
            skipped_bytes: 0,
        }))
        .await
        .map_err(|_| NetError::Protocol("control writer stopped".into()))?;

    let result = wait_session_result(event_rx).await?;
    if result.files + result.skipped_files != plan.sent_files {
        return Err(NetError::Protocol(format!(
            "receiver reported {} files and {} skipped, sent {}",
            result.files, result.skipped_files, plan.sent_files
        )));
    }
    if result.bytes + result.skipped_bytes != plan.sent_bytes {
        return Err(NetError::Protocol(format!(
            "receiver reported {} bytes and {} skipped, sent {}",
            result.bytes, result.skipped_bytes, plan.sent_bytes
        )));
    }
    if result.digest != digest {
        return Err(NetError::DigestMismatch {
            expected: hex_fingerprint(digest),
            got: hex_fingerprint(result.digest),
        });
    }
    Ok(SendReport {
        bytes: result.bytes,
        files: result.files,
        elapsed: started.elapsed(),
        digest,
        peer_fingerprint,
        streams: if plan.sent_bytes == 0 { 0 } else { streams },
        skipped_files: result.skipped_files,
        skipped_bytes: result.skipped_bytes,
        session_id: [0; 16],
        wire_bytes: 0,
        reconnects: 0,
        restarted_from_scratch: false,
        route,
        connect_rtt_ms,
    })
}

async fn wait_session_result(
    event_rx: &mut mpsc::Receiver<ControlMessage>,
) -> Result<SessionResult, NetError> {
    loop {
        match event_rx.recv().await {
            Some(ControlMessage::SessionResult(result)) => return Ok(result),
            Some(ControlMessage::Error { code, message }) => {
                return Err(NetError::Peer { code, message });
            }
            Some(ControlMessage::Cancel { reason }) => {
                return Err(NetError::Rejected {
                    code: ErrorCode::CANCELLED,
                    message: reason,
                });
            }
            Some(_) => {}
            None => {
                return Err(NetError::Disconnected(
                    "control connection closed before SESSION_RESULT".into(),
                ));
            }
        }
    }
}

fn handle_sender_control_event(
    event: Option<ControlMessage>,
    paused: &Arc<AtomicBool>,
    pause_notify: &Arc<Notify>,
    cancelled: &Arc<AtomicBool>,
) -> Result<(), NetError> {
    match event {
        Some(ControlMessage::Error { code, message }) => Err(NetError::Peer { code, message }),
        Some(ControlMessage::Cancel { reason }) => Err(NetError::Rejected {
            code: ErrorCode::CANCELLED,
            message: reason,
        }),
        Some(ControlMessage::Pause { .. }) => {
            paused.store(true, Ordering::Relaxed);
            Ok(())
        }
        Some(ControlMessage::Resume { .. }) => {
            paused.store(false, Ordering::Relaxed);
            pause_notify.notify_waiters();
            Ok(())
        }
        Some(_) => Ok(()),
        None => {
            if cancelled.load(Ordering::Relaxed) {
                Err(NetError::Rejected {
                    code: ErrorCode::CANCELLED,
                    message: "sender cancelled".into(),
                })
            } else {
                Err(NetError::Disconnected(
                    "control connection closed before SESSION_DONE".into(),
                ))
            }
        }
    }
}

/// Aborts the transfer tasks if the function returns before the session ends.
struct AbortTasks(Vec<tokio::task::AbortHandle>);

impl Drop for AbortTasks {
    fn drop(&mut self) {
        for handle in &self.0 {
            handle.abort();
        }
    }
}

async fn run_control_writer<W>(
    mut writer: W,
    mut rx: mpsc::Receiver<ControlMessage>,
    failure: Arc<Mutex<Option<String>>>,
) where
    W: AsyncWrite + Unpin,
{
    while let Some(message) = rx.recv().await {
        if let Err(error) = write_control(&mut writer, &message).await {
            *failure.lock().expect("writer failure lock") = Some(error.to_string());
            break;
        }
    }
}

async fn run_control_reader<R>(
    mut reader: R,
    writer_tx: mpsc::Sender<ControlMessage>,
    events: mpsc::Sender<ControlMessage>,
) where
    R: AsyncRead + Unpin,
{
    while let Ok(message) = read_control(&mut reader).await {
        match message {
            ControlMessage::Ping { nonce } => {
                let _ = writer_tx.send(ControlMessage::Pong { nonce }).await;
            }
            other => {
                if events.send(other).await.is_err() {
                    break;
                }
            }
        }
    }
}

struct ScannedFile {
    file_id: u32,
    path: PathBuf,
    size: u64,
}

enum ScannedItem {
    Dir(ManifestEntry),
    File(ManifestEntry, ScannedFile),
}

struct ScanPage {
    items: Vec<ScannedItem>,
    last: bool,
}

type ScanResult = Result<ScanPage, String>;

fn spawn_scan(
    input: PathBuf,
    class: sparkdrop_engine::DeviceClass,
) -> Result<mpsc::Receiver<ScanResult>, NetError> {
    let (tx, rx) = mpsc::channel(8);
    tokio::task::spawn_blocking(move || {
        if let Err(error) = scan_input(&input, class, &tx) {
            let _ = tx.blocking_send(Err(error));
        }
    });
    Ok(rx)
}

fn scan_input(
    input: &Path,
    class: sparkdrop_engine::DeviceClass,
    tx: &mpsc::Sender<ScanResult>,
) -> Result<(), String> {
    let metadata = std::fs::metadata(input).map_err(|error| error.to_string())?;
    let name = input
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| format!("path has no file name: {}", input.display()))?
        .to_owned();
    validate_rel_path(&name).map_err(|error| error.to_string())?;

    if metadata.is_file() {
        let entry = ManifestEntry {
            file_id: 1,
            rel_path: name.clone(),
            kind: ManifestEntryKind::File,
            size: metadata.len(),
            mtime: mtime_of(&metadata),
            chunk_size: if metadata.len() >= BATCH_THRESHOLD {
                sparkdrop_engine::chunk_size_for(metadata.len(), class)
            } else {
                0
            },
            batch_id: 0,
        };
        let page = ScanPage {
            items: vec![ScannedItem::File(
                entry,
                ScannedFile {
                    file_id: 1,
                    path: input.to_path_buf(),
                    size: metadata.len(),
                },
            )],
            last: true,
        };
        return send_scan_page(tx, page);
    }

    if !metadata.is_dir() {
        return Err(format!("not a file or directory: {}", input.display()));
    }

    let mut next_id = 1_u32;
    let mut page = ScanPage {
        items: Vec::with_capacity(SCAN_PAGE),
        last: false,
    };
    let root_entry = ManifestEntry {
        file_id: next_id,
        rel_path: name.clone(),
        kind: ManifestEntryKind::Dir,
        size: 0,
        mtime: mtime_of(&metadata),
        chunk_size: 0,
        batch_id: 0,
    };
    next_id += 1;
    page.items.push(ScannedItem::Dir(root_entry));

    let mut stack = vec![(input.to_path_buf(), name)];
    while let Some((directory, rel_dir)) = stack.pop() {
        let mut children = std::fs::read_dir(&directory)
            .map_err(|error| format!("{}: {error}", directory.display()))?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|error| error.to_string())?;
        children.sort_by_key(|entry| entry.file_name());
        for child in children {
            let child_name = match child.file_name().into_string() {
                Ok(name) => name,
                Err(_) => continue,
            };
            let rel_path = format!("{rel_dir}/{child_name}");
            validate_rel_path(&rel_path).map_err(|error| error.to_string())?;
            let path = child.path();
            let metadata = std::fs::symlink_metadata(&path).map_err(|error| error.to_string())?;
            let file_type = metadata.file_type();
            if file_type.is_symlink() {
                continue;
            }
            if file_type.is_dir() {
                let entry = ManifestEntry {
                    file_id: next_id,
                    rel_path: rel_path.clone(),
                    kind: ManifestEntryKind::Dir,
                    size: 0,
                    mtime: mtime_of(&metadata),
                    chunk_size: 0,
                    batch_id: 0,
                };
                next_id += 1;
                page.items.push(ScannedItem::Dir(entry));
                stack.push((path, rel_path));
            } else if file_type.is_file() {
                let size = metadata.len();
                let entry = ManifestEntry {
                    file_id: next_id,
                    rel_path,
                    kind: ManifestEntryKind::File,
                    size,
                    mtime: mtime_of(&metadata),
                    chunk_size: if size >= BATCH_THRESHOLD {
                        sparkdrop_engine::chunk_size_for(size, class)
                    } else {
                        0
                    },
                    batch_id: 0,
                };
                page.items.push(ScannedItem::File(
                    entry,
                    ScannedFile {
                        file_id: next_id,
                        path,
                        size,
                    },
                ));
                next_id += 1;
            }
            if page.items.len() >= SCAN_PAGE {
                send_scan_page(
                    tx,
                    ScanPage {
                        items: std::mem::take(&mut page.items),
                        last: false,
                    },
                )?;
            }
        }
    }

    page.last = true;
    send_scan_page(tx, page)
}

fn send_scan_page(tx: &mpsc::Sender<ScanResult>, page: ScanPage) -> Result<(), String> {
    tx.blocking_send(Ok(page))
        .map_err(|_| "sender stopped listening for scan results".to_owned())
}

fn mtime_of(metadata: &std::fs::Metadata) -> i64 {
    metadata
        .modified()
        .ok()
        .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
        .map_or(0, |duration| duration.as_secs() as i64)
}

fn set_mtime(path: &Path, mtime: i64) -> std::io::Result<()> {
    #[allow(deprecated)]
    {
        set_file_mtime(path, FileTime::from_unix_time(mtime, 0))
    }
}

struct ChunkFile {
    file_id: u32,
    path: PathBuf,
    layout: ChunkLayout,
    next: AtomicU64,
    hashes: Mutex<Vec<Option<[u8; 32]>>>,
}

impl ChunkFile {
    fn new(file_id: u32, path: PathBuf, layout: ChunkLayout) -> Self {
        Self {
            file_id,
            path,
            layout,
            next: AtomicU64::new(0),
            hashes: Mutex::new(vec![None; layout.chunk_count() as usize]),
        }
    }

    fn finish_digest(&self) -> Result<[u8; 32], NetError> {
        let hashes = self.hashes.lock().expect("hash table lock");
        let mut ordered = Vec::with_capacity(hashes.len());
        for (index, hash) in hashes.iter().enumerate() {
            ordered.push(hash.ok_or_else(|| {
                NetError::Protocol(format!("chunk {index} was never acknowledged"))
            })?);
        }
        Ok(file_digest_from_chunk_hashes(ordered))
    }

    fn rewind(&self) {
        self.next.store(0, Ordering::Relaxed);
    }

    fn has_missing_chunks(&self) -> bool {
        self.hashes
            .lock()
            .expect("hash table lock")
            .iter()
            .any(Option::is_none)
    }

    fn has_hash(&self, index: u64) -> bool {
        self.hashes
            .lock()
            .expect("hash table lock")
            .get(index as usize)
            .is_some_and(Option::is_some)
    }
}

#[derive(Clone)]
struct BatchFileSource {
    file_id: u32,
    path: PathBuf,
    size: u64,
}

struct BatchWork {
    id: u32,
    files: Vec<BatchFileSource>,
}

#[derive(Default)]
struct PendingBatch {
    id: u32,
    files: Vec<BatchFileSource>,
    bytes: u64,
}

impl PendingBatch {
    fn needs_new(&self, size: u64) -> bool {
        self.id != 0
            && (self.files.len() >= MAX_BATCH_FILES
                || self.bytes.saturating_add(size) > MAX_BATCH_BYTES as u64)
    }

    fn is_empty(&self) -> bool {
        self.files.is_empty()
    }
}

fn next_batch_id(next: &mut u32) -> u32 {
    *next = next.saturating_add(1).max(1);
    *next
}

fn flush_batch_to(
    batches: &mut Vec<Arc<BatchWork>>,
    pending: &mut PendingBatch,
    batch_id: &mut u32,
) {
    if pending.is_empty() {
        return;
    }
    let work = BatchWork {
        id: pending.id,
        files: std::mem::take(&mut pending.files),
    };
    pending.id = 0;
    pending.bytes = 0;
    *batch_id = work.id;
    batches.push(Arc::new(work));
}

enum WorkItem {
    Chunk(Arc<ChunkFile>),
    Batch(Arc<BatchWork>),
}

struct QueueState {
    items: VecDeque<WorkItem>,
    producer_done: bool,
    failed: Option<String>,
}

struct WorkQueue {
    state: Mutex<QueueState>,
    ready: Notify,
    space: Notify,
}

impl WorkQueue {
    fn new() -> Self {
        Self {
            state: Mutex::new(QueueState {
                items: VecDeque::new(),
                producer_done: false,
                failed: None,
            }),
            ready: Notify::new(),
            space: Notify::new(),
        }
    }

    async fn push(&self, item: WorkItem) -> Result<(), NetError> {
        loop {
            let space = self.space.notified();
            {
                let mut state = self.state.lock().expect("work queue lock");
                if let Some(reason) = &state.failed {
                    return Err(NetError::Protocol(reason.clone()));
                }
                if state.items.len() < WORK_QUEUE_LIMIT {
                    state.items.push_back(item);
                    drop(state);
                    self.ready.notify_one();
                    return Ok(());
                }
            }
            space.await;
        }
    }

    async fn pop(&self) -> Result<Option<WorkItem>, NetError> {
        loop {
            let ready = self.ready.notified();
            {
                let mut state = self.state.lock().expect("work queue lock");
                if let Some(reason) = &state.failed {
                    return Err(NetError::Protocol(reason.clone()));
                }
                if let Some(item) = state.items.pop_front() {
                    let more = !state.items.is_empty();
                    drop(state);
                    self.space.notify_one();
                    if more {
                        self.ready.notify_one();
                    }
                    return Ok(Some(item));
                }
                if state.producer_done {
                    return Ok(None);
                }
            }
            ready.await;
        }
    }

    fn close(&self) {
        self.state.lock().expect("work queue lock").producer_done = true;
        self.ready.notify_waiters();
    }

    fn fail(&self, reason: String) {
        let mut state = self.state.lock().expect("work queue lock");
        if state.failed.is_none() {
            state.failed = Some(reason);
        }
        drop(state);
        self.ready.notify_waiters();
        self.space.notify_waiters();
    }
}

#[derive(Clone)]
struct SenderWorker {
    addr: PeerAddr,
    /// Bind data sockets to the same interface the control connection used.
    local_ip: Option<IpAddr>,
    identity: Identity,
    expected: Option<[u8; 32]>,
    token: [u8; 32],
    queue: Arc<WorkQueue>,
    control_tx: mpsc::Sender<ControlMessage>,
    digests: Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    progress: Progress,
    override_chunk: Option<usize>,
    paused: Arc<AtomicBool>,
    cancelled: Arc<AtomicBool>,
    pause_notify: Arc<Notify>,
    drop_marks: Option<Arc<Mutex<Vec<u64>>>>,
}

async fn run_stream_pool(
    worker: SenderWorker,
    initial: usize,
    max: usize,
    fixed: bool,
    progress: Progress,
) -> Result<usize, NetError> {
    let mut next_id = 0;
    let target = Arc::new(AtomicUsize::new(initial));
    let mut tasks = JoinSet::new();
    for _ in 0..initial {
        let id = next_id;
        next_id += 1;
        tasks.spawn(run_sender_worker(worker.clone(), Arc::clone(&target), id));
    }

    let mut adaptive = AdaptiveStreams::new(initial, max);
    let mut ticker = tokio::time::interval(ADAPT_INTERVAL);
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    ticker.tick().await;
    let mut last_bytes = progress.load(Ordering::Relaxed);

    loop {
        if tasks.is_empty() {
            break;
        }
        tokio::select! {
            joined = tasks.join_next() => {
                match joined {
                    Some(Ok(Ok(()))) => {}
                    Some(Ok(Err(error))) => {
                        worker.queue.fail(error.to_string());
                        return Err(error);
                    }
                    Some(Err(error)) => {
                        worker.queue.fail(error.to_string());
                        return Err(NetError::Protocol(format!("worker task failed: {error}")));
                    }
                    None => break,
                }
            }
            _ = ticker.tick(), if !fixed && tasks.len() < max => {
                let now = progress.load(Ordering::Relaxed);
                let rate = now.saturating_sub(last_bytes) as f64 / ADAPT_INTERVAL.as_secs_f64();
                last_bytes = now;
                match adaptive.observe(rate) {
                    StreamDecision::Add => {
                        target.store(adaptive.current(), Ordering::Relaxed);
                        let id = next_id;
                        next_id += 1;
                        tasks.spawn(run_sender_worker(
                            worker.clone(),
                            Arc::clone(&target),
                            id,
                        ));
                    }
                    StreamDecision::Remove => {
                        target.store(adaptive.current(), Ordering::Relaxed);
                    }
                    StreamDecision::Keep => {}
                }
            }
        }
    }

    Ok(adaptive.current())
}

async fn run_sender_worker(
    worker: SenderWorker,
    target: Arc<AtomicUsize>,
    id: usize,
) -> Result<(), NetError> {
    if id >= target.load(Ordering::Relaxed) {
        return Ok(());
    }
    let tls = open_data_connection(
        &worker.addr,
        worker.local_ip,
        &worker.identity,
        worker.expected,
        worker.token,
    )
    .await?;
    let (mut reader, mut writer) = tokio::io::split(tls);
    let flow = Arc::new(Flow::new(stream_window(&worker)));
    let drain = tokio::spawn({
        let flow = Arc::clone(&flow);
        async move { drain_acks(&mut reader, flow).await }
    });
    // A cancelled/aborted attempt must not leave its ACK reader task behind.
    let _drain_guard = AbortTasks(vec![drain.abort_handle()]);

    let result = async {
        // Keep the current chunk file open per worker: reopening the same
        // multi-gigabyte file for every 4 MiB chunk adds a path lookup and a
        // handle allocation to every frame.
        let mut chunk_handle: Option<(u32, File)> = None;
        loop {
            if id >= target.load(Ordering::Relaxed) {
                break;
            }
            if worker.cancelled.load(Ordering::Relaxed) {
                return Err(NetError::Rejected {
                    code: ErrorCode::CANCELLED,
                    message: "sender cancelled".into(),
                });
            }
            while worker.paused.load(Ordering::Relaxed) {
                if worker.cancelled.load(Ordering::Relaxed) {
                    return Err(NetError::Rejected {
                        code: ErrorCode::CANCELLED,
                        message: "sender cancelled".into(),
                    });
                }
                let _ = timeout(Duration::from_millis(100), worker.pause_notify.notified()).await;
            }
            let Some(item) = worker.queue.pop().await? else {
                break;
            };
            match item {
                WorkItem::Chunk(file) => {
                    if send_chunk(&worker, &flow, &mut writer, &file, &mut chunk_handle).await? {
                        worker.queue.push(WorkItem::Chunk(file)).await?;
                    }
                }
                WorkItem::Batch(batch) => {
                    send_batch(&worker, &flow, &mut writer, &batch).await?;
                }
            }
            let sent_bytes = worker.progress.load(Ordering::Relaxed);
            let drop_now = worker.drop_marks.as_ref().is_some_and(|marks| {
                let mut marks = marks.lock().expect("drop marks lock");
                if marks.first().is_some_and(|mark| sent_bytes >= *mark) {
                    marks.remove(0);
                    true
                } else {
                    false
                }
            });
            if drop_now {
                return Err(NetError::Disconnected(
                    "test hook closed the data connection".into(),
                ));
            }
        }
        flow.wait_idle().await
    }
    .await;

    drain.abort();
    result
}

fn stream_window(worker: &SenderWorker) -> u64 {
    let configured = worker
        .override_chunk
        .map(|size| size as u64)
        .unwrap_or(u64::from(sparkdrop_engine::DESKTOP_CHUNK));
    configured
        .saturating_mul(2)
        .max((MAX_BATCH_BYTES as u64) * 2)
}

async fn send_chunk<W>(
    worker: &SenderWorker,
    flow: &Arc<Flow>,
    writer: &mut W,
    file: &Arc<ChunkFile>,
    handle: &mut Option<(u32, File)>,
) -> Result<bool, NetError>
where
    W: AsyncWrite + Unpin,
{
    loop {
        let index = file.next.fetch_add(1, Ordering::Relaxed);
        if index >= file.layout.chunk_count() {
            return Ok(false);
        }
        // A resumed file may already have this chunk at the receiver.
        if file.has_hash(index) {
            continue;
        }
        let (start, end) = file
            .layout
            .range(index)
            .ok_or_else(|| NetError::Protocol(format!("chunk {index} has no range")))?;
        let len = (end - start) as usize;
        flow.reserve(file.file_id, start, len as u32).await?;

        if handle.as_ref().is_none_or(|(id, _)| *id != file.file_id) {
            let opened = File::open(&file.path)
                .await
                .map_err(|error| NetError::Local(error.to_string()))?;
            *handle = Some((file.file_id, opened));
        }
        let Some((_, source)) = handle.as_mut() else {
            return Err(NetError::Local("chunk file handle missing".into()));
        };
        // Read the chunk straight into its wire buffer: data followed by the
        // 32-byte BLAKE3 hash. The previous implementation allocated a second
        // buffer and copied every chunk before framing it.
        let mut payload = vec![0_u8; len + HASH_LEN];
        source
            .seek(SeekFrom::Start(start))
            .await
            .map_err(|error| NetError::Local(error.to_string()))?;
        source
            .read_exact(&mut payload[..len])
            .await
            .map_err(|error| NetError::Local(error.to_string()))?;
        let hash = chunk_hash(&payload[..len]);
        payload[len..].copy_from_slice(&hash);
        {
            let mut hashes = file.hashes.lock().expect("hash table lock");
            hashes[index as usize] = Some(hash);
        }
        let flags = if end == file.layout.file_size() {
            FLAG_LAST
        } else {
            0
        };
        let frame = Frame::new(FrameType::Chunk, flags, file.file_id, start, payload)?;
        write_frame(writer, &frame).await?;
        worker.progress.fetch_add(len as u64, Ordering::Relaxed);
        return Ok(index + 1 < file.layout.chunk_count());
    }
}

async fn send_batch<W>(
    worker: &SenderWorker,
    flow: &Arc<Flow>,
    writer: &mut W,
    batch: &Arc<BatchWork>,
) -> Result<(), NetError>
where
    W: AsyncWrite + Unpin,
{
    flow.wait_idle().await?;
    // A resumed batch may have some files already finalized at the receiver.
    let files: Vec<BatchFileSource> = batch
        .files
        .iter()
        .filter(|file| digest_for_opt(&worker.digests, file.file_id).is_none())
        .cloned()
        .collect();
    if files.is_empty() {
        return Ok(());
    }
    let (entries, payload, digests) = tokio::task::spawn_blocking(move || read_batch_files(&files))
        .await
        .map_err(|error| NetError::Protocol(format!("batch read task failed: {error}")))??;
    for entry in &entries {
        flow.reserve(entry.file_id, 0, entry.len).await?;
    }
    if payload.len() > sparkdrop_proto::MAX_PAYLOAD_LEN {
        return Err(NetError::Protocol("batch exceeds the frame limit".into()));
    }
    let total_bytes: u64 = entries
        .iter()
        .map(|entry| u64::from(entry.len))
        .sum::<u64>();
    let frame = Frame::new(FrameType::Batch, 0, batch.id, 0, payload)?;
    write_frame(writer, &frame).await?;
    flow.wait_idle().await?;

    let mut done = Vec::with_capacity(digests.len());
    for (file_id, hash, empty) in digests {
        let digest = if empty {
            hash
        } else {
            file_digest_from_chunk_hashes([hash])
        };
        record_digest(&worker.digests, file_id, digest);
        done.push(FileDone { file_id, digest });
    }
    worker
        .control_tx
        .send(ControlMessage::FilesDone { files: done })
        .await
        .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
    worker.progress.fetch_add(total_bytes, Ordering::Relaxed);
    Ok(())
}

/// File id, content hash and whether the file is empty.
type BatchDigest = (u32, [u8; 32], bool);

/// Header entries, the complete encoded `BATCH` payload and per-file digests.
type BatchPayload = (Vec<BatchEntry>, Vec<u8>, Vec<BatchDigest>);

/// Read, hash and encode every file in one batch on the blocking pool. The
/// files are read straight into their slots inside the final wire buffer, so
/// a batch is read from disk exactly once and never copied between buffers.
fn read_batch_files(files: &[BatchFileSource]) -> Result<BatchPayload, NetError> {
    use std::io::Read as _;

    let count = files.len();
    if count > sparkdrop_proto::MAX_BATCH_FILES {
        return Err(NetError::Protocol("batch has too many files".to_string()));
    }
    let mut sizes = Vec::with_capacity(count);
    let total_data = files.iter().try_fold(0_usize, |total, file| {
        let size = usize::try_from(file.size)
            .map_err(|_| NetError::Protocol("file too large for this platform".to_string()))?;
        sizes.push(size);
        total
            .checked_add(size)
            .ok_or_else(|| NetError::Protocol("batch size overflow".to_string()))
    })?;
    if total_data > MAX_BATCH_BYTES {
        return Err(NetError::Protocol("batch exceeds the byte limit".into()));
    }
    let header_len = 4 + count * sparkdrop_proto::BATCH_ENTRY_LEN;
    let frame_len = header_len
        .checked_add(total_data)
        .ok_or_else(|| NetError::Protocol("batch size overflow".to_string()))?;
    let mut payload = vec![0_u8; frame_len];
    payload[..4].copy_from_slice(&(count as u32).to_le_bytes());

    let mut entries = Vec::with_capacity(count);
    let mut digests = Vec::with_capacity(count);
    let mut data_offset = header_len;
    for (index, file) in files.iter().enumerate() {
        let len = sizes[index];
        let slot = &mut payload[data_offset..data_offset + len];
        let mut handle =
            std::fs::File::open(&file.path).map_err(|error| NetError::Local(error.to_string()))?;
        handle
            .read_exact(slot)
            .map_err(|error| NetError::Local(error.to_string()))?;
        let mut extra = [0_u8; 1];
        if handle
            .read(&mut extra)
            .map_err(|error| NetError::Local(error.to_string()))?
            != 0
        {
            return Err(NetError::Protocol(format!(
                "{} changed size while scanning",
                file.path.display()
            )));
        }
        let hash = if len == 0 {
            *blake3::hash(b"").as_bytes()
        } else {
            chunk_hash(slot)
        };
        let base = 4 + index * sparkdrop_proto::BATCH_ENTRY_LEN;
        payload[base..base + 4].copy_from_slice(&file.file_id.to_le_bytes());
        payload[base + 4..base + 8].copy_from_slice(&(len as u32).to_le_bytes());
        payload[base + 8..base + 8 + 32].copy_from_slice(&hash);
        entries.push(BatchEntry {
            file_id: file.file_id,
            len: len as u32,
            hash,
        });
        digests.push((file.file_id, hash, len == 0));
        data_offset += len;
    }
    Ok((entries, payload, digests))
}

/// Per-connection in-flight window shared between a worker and its ACK reader.
struct Flow {
    state: Mutex<InFlight>,
    notify: Notify,
    failure: Mutex<Option<String>>,
}

impl Flow {
    fn new(limit: u64) -> Self {
        Self {
            state: Mutex::new(InFlight::new(limit)),
            notify: Notify::new(),
            failure: Mutex::new(None),
        }
    }

    async fn reserve(&self, file_id: u32, offset: u64, len: u32) -> Result<(), NetError> {
        loop {
            let notified = self.notify.notified();
            {
                let mut state = self.state.lock().expect("in-flight lock");
                if let Some(reason) = self.failure.lock().expect("failure lock").clone() {
                    return Err(NetError::Protocol(reason));
                }
                if state.try_reserve(file_id, offset, len) {
                    return Ok(());
                }
            }
            timeout(ACK_TIMEOUT, notified)
                .await
                .map_err(|_| NetError::Protocol("timed out waiting for CHUNK_ACK".into()))?;
        }
    }

    fn acknowledge(&self, file_id: u32, offset: u64) {
        let acked = self
            .state
            .lock()
            .expect("in-flight lock")
            .ack(file_id, offset)
            .is_some();
        if acked {
            self.notify.notify_one();
        }
    }

    async fn wait_idle(&self) -> Result<(), NetError> {
        loop {
            let notified = self.notify.notified();
            {
                let state = self.state.lock().expect("in-flight lock");
                if let Some(reason) = self.failure.lock().expect("failure lock").clone() {
                    return Err(NetError::Protocol(reason));
                }
                if state.is_empty() {
                    return Ok(());
                }
            }
            timeout(ACK_TIMEOUT, notified)
                .await
                .map_err(|_| NetError::Protocol("timed out waiting for CHUNK_ACK".into()))?;
        }
    }

    fn fail(&self, reason: String) {
        let mut failure = self.failure.lock().expect("failure lock");
        if failure.is_none() {
            *failure = Some(reason);
        }
        drop(failure);
        self.notify.notify_waiters();
        self.notify.notify_one();
    }
}

async fn drain_acks<R>(mut reader: R, flow: Arc<Flow>)
where
    R: AsyncRead + Unpin,
{
    loop {
        match read_control(&mut reader).await {
            Ok(ControlMessage::ChunkAck { acks }) => {
                for entry in acks {
                    flow.acknowledge(entry.file_id, entry.offset);
                }
            }
            Ok(ControlMessage::Error { code, message }) => {
                flow.fail(format!("peer error ({code}): {message}"));
                break;
            }
            Ok(_) => {}
            Err(error) => {
                flow.fail(format!("data connection closed: {error}"));
                break;
            }
        }
    }
}

fn reserve_digest_slot(digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>, file_id: u32) {
    let mut digests = digests.lock().expect("digest lock");
    let needed = file_id as usize + 1;
    if digests.len() < needed {
        digests.resize(needed, None);
    }
}

fn record_digest(digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>, file_id: u32, digest: [u8; 32]) {
    resume_digest(digests, file_id, Some(digest));
}

fn resume_digest(
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    file_id: u32,
    digest: Option<[u8; 32]>,
) {
    let mut digests = digests.lock().expect("digest lock");
    let needed = file_id as usize + 1;
    if digests.len() < needed {
        digests.resize(needed, None);
    }
    digests[file_id as usize] = digest;
}

fn digest_for_opt(digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>, file_id: u32) -> Option<[u8; 32]> {
    digests
        .lock()
        .expect("digest lock")
        .get(file_id as usize)
        .and_then(|digest| *digest)
}

fn digest_for(
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    file_id: u32,
) -> Result<[u8; 32], NetError> {
    digests
        .lock()
        .expect("digest lock")
        .get(file_id as usize)
        .and_then(|digest| *digest)
        .ok_or_else(|| NetError::Protocol(format!("file {file_id} has no digest")))
}

fn digest_from_digests(
    digests: &Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    file_order: &[u32],
) -> Result<[u8; 32], NetError> {
    let digests = digests.lock().expect("digest lock");
    let mut ordered = Vec::with_capacity(file_order.len());
    for file_id in file_order {
        ordered.push(
            digests
                .get(*file_id as usize)
                .and_then(|digest| *digest)
                .ok_or_else(|| NetError::Protocol(format!("file {file_id} has no digest")))?,
        );
    }
    Ok(file_digest_from_chunk_hashes(ordered))
}

async fn open_data_connection(
    addr: &PeerAddr,
    local_ip: Option<IpAddr>,
    identity: &Identity,
    expected: Option<[u8; 32]>,
    token: [u8; 32],
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let config = identity.client_config(expected)?;
    let connector = TlsConnector::from(config);
    let mut tls = connect_tls_via(&connector, addr, local_ip).await?;
    write_control(
        &mut tls,
        &ControlMessage::DataHello {
            session_token: token,
        },
    )
    .await?;
    match timeout(DATA_HELLO_TIMEOUT, read_control(&mut tls))
        .await
        .map_err(|_| NetError::Protocol("receiver did not answer DATA_HELLO".into()))??
    {
        ControlMessage::DataReady => Ok(tls),
        ControlMessage::Error { code, message } => Err(NetError::Peer { code, message }),
        other => Err(NetError::Protocol(format!(
            "expected DATA_READY, got {other:?}"
        ))),
    }
}

/// Try candidate routes with happy eyeballs and return the first TLS session
/// together with the route that produced it. Non-retryable failures
/// (certificate pinning, protocol violations) abort instead of cycling
/// through routes.
async fn connect_control(
    connector: &TlsConnector,
    addr: &PeerAddr,
    options: &SendOptions,
) -> Result<
    (
        client::TlsStream<TcpStream>,
        PeerAddr,
        Option<IpAddr>,
        Option<crate::RouteCandidate>,
        Option<u32>,
    ),
    NetError,
> {
    if options.routes.is_empty() {
        let started = Instant::now();
        let local = options.local_ip.filter(|ip| !ip.is_unspecified());
        let tls = connect_tls_via(connector, addr, local).await?;
        let rtt = u32::try_from(started.elapsed().as_millis()).unwrap_or(u32::MAX);
        return Ok((tls, addr.clone(), local, None, Some(rtt)));
    }

    let started = Instant::now();
    let mut remaining = options.routes.clone();
    let mut last_error = None;
    while !remaining.is_empty() {
        let (tcp, route) = crate::connect_any(&remaining).await?;
        let rtt = u32::try_from(started.elapsed().as_millis()).unwrap_or(u32::MAX);
        remaining.retain(|candidate| candidate.peer != route.peer || candidate.kind != route.kind);
        match tls_over_tcp(connector, tcp).await {
            Ok(tls) => {
                return Ok((
                    tls,
                    route.peer.clone(),
                    route.bind_addr(),
                    Some(route),
                    Some(rtt),
                ));
            }
            Err(error) if !error.is_retryable() => return Err(error),
            Err(error) => last_error = Some(error),
        }
    }
    Err(last_error.unwrap_or_else(|| NetError::Protocol("no route candidates".into())))
}

pub(crate) async fn connect_tls(
    connector: &TlsConnector,
    addr: &PeerAddr,
) -> Result<client::TlsStream<TcpStream>, NetError> {
    connect_tls_via(connector, addr, None).await
}

pub(crate) async fn connect_tls_via(
    connector: &TlsConnector,
    addr: &PeerAddr,
    local_ip: Option<IpAddr>,
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let tcp = crate::connect_via(local_ip, addr).await?;
    tls_over_tcp(connector, tcp).await
}

async fn tls_over_tcp(
    connector: &TlsConnector,
    tcp: TcpStream,
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let server_name = SERVER_NAME
        .to_owned()
        .try_into()
        .map_err(|_| NetError::Protocol("invalid TLS server name".into()))?;
    connector.connect(server_name, tcp).await.map_err(|error| {
        // A failed certificate pin is a configuration problem, not a flaky
        // network. Surfacing it as a TLS error keeps it out of the retry loop.
        if error
            .get_ref()
            .is_some_and(|inner| inner.downcast_ref::<rustls::Error>().is_some())
        {
            NetError::Tls(rustls::Error::General(error.to_string()))
        } else {
            NetError::Io(error)
        }
    })
}

/// Drain the raw payload that follows a [`ControlMessage::Probe`] frame.
async fn serve_probe<R>(reader: &mut R, bytes: u64) -> Result<(), NetError>
where
    R: AsyncRead + Unpin,
{
    if bytes == 0 || bytes > crate::probe::MAX_PROBE_BYTES {
        return Err(NetError::Rejected {
            code: ErrorCode::LIMIT_EXCEEDED,
            message: format!("probe size {bytes} is out of range"),
        });
    }
    let mut buffer = vec![0_u8; 64 * 1024];
    let mut remaining = bytes;
    timeout(Duration::from_secs(60), async {
        while remaining > 0 {
            let len = remaining.min(buffer.len() as u64) as usize;
            reader.read_exact(&mut buffer[..len]).await?;
            remaining -= len as u64;
        }
        Ok::<(), std::io::Error>(())
    })
    .await
    .map_err(|_| NetError::Rejected {
        code: ErrorCode::TIMEOUT,
        message: "probe payload timed out".to_owned(),
    })??;
    Ok(())
}

/// Shared command receiver kept across reconnect attempts of one session.
pub type SessionCommandReceiver = Arc<tokio::sync::Mutex<mpsc::UnboundedReceiver<SessionCommand>>>;

/// Per-offer session state returned by the node's accept callback.
pub struct AcceptedSession {
    /// Byte counter watched by the UI monitor.
    pub progress: Progress,
    /// Per-file status callback scoped to this session.
    pub on_file: Option<FileCallback>,
    /// Runtime pause/resume/cancel commands for this inbound session.
    pub commands: Option<SessionCommandReceiver>,
}

impl fmt::Debug for AcceptedSession {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AcceptedSession")
            .field("has_on_file", &self.on_file.is_some())
            .field("has_commands", &self.commands.is_some())
            .finish_non_exhaustive()
    }
}

/// Decides whether an inbound offer is accepted. Returning `None` rejects it.
pub type AcceptSessionFn = Arc<dyn Fn(&Offer, [u8; 32]) -> Option<AcceptedSession> + Send + Sync>;

/// Called with one authenticated chat message. `Err` sends the code/message
/// back to the sender instead of `CHAT_ACK`.
pub type ChatCallback =
    Arc<dyn Fn([u8; 32], ChatMessage) -> Result<(), (ErrorCode, String)> + Send + Sync>;

/// Final result delivered once an inbound transfer session ends (or gives up
/// after the reconnect window).
#[derive(Debug)]
pub struct InboundOutcome {
    pub session_id: SessionId,
    pub peer_fingerprint: [u8; 32],
    pub result: Result<ReceiveReport, NetError>,
}

pub type InboundOutcomeFn = Arc<dyn Fn(InboundOutcome) + Send + Sync>;

/// Options for [`serve_incoming`].
pub struct InboundOptions {
    pub device_name: String,
    pub out_dir: PathBuf,
    /// Optional live destination provider. When set, each new session resolves
    /// its receive root from it, so changing `receive_dir` in settings takes
    /// effect without restarting the listener.
    pub out_dir_provider: Option<Arc<dyn Fn() -> PathBuf + Send + Sync>>,
    pub conflict: ConflictPolicy,
    pub max_bytes: u64,
    pub max_items: u64,
    pub limiter: Option<Arc<ConnectionLimiter>>,
    pub accept: AcceptSessionFn,
    pub on_outcome: InboundOutcomeFn,
    pub on_chat: Option<ChatCallback>,
}

impl fmt::Debug for InboundOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("InboundOptions")
            .field("device_name", &self.device_name)
            .field("out_dir", &self.out_dir)
            .field("has_out_dir_provider", &self.out_dir_provider.is_some())
            .field("conflict", &self.conflict)
            .field("max_bytes", &self.max_bytes)
            .field("max_items", &self.max_items)
            .field("has_limiter", &self.limiter.is_some())
            .field("has_chat", &self.on_chat.is_some())
            .finish_non_exhaustive()
    }
}

#[derive(Default)]
struct InboundRegistry {
    sessions: Mutex<HashMap<SessionId, ActiveInbound>>,
    data_routes: Mutex<HashMap<[u8; 32], mpsc::Sender<server::TlsStream<TcpStream>>>>,
}

#[derive(Clone)]
struct ActiveInbound {
    state: Arc<ReceiveState>,
    peer_fingerprint: [u8; 32],
    started: Instant,
    last_progress_at: Instant,
    commands: Option<SessionCommandReceiver>,
    in_attempt: bool,
}

/// Long-running inbound server: accepts transfers and chat concurrently,
/// routing data connections to the session that owns their token.
pub async fn serve_incoming(
    listener: &TcpListener,
    identity: &Identity,
    options: Arc<InboundOptions>,
    running: Arc<AtomicBool>,
) {
    let registry = Arc::new(InboundRegistry::default());
    loop {
        if !running.load(Ordering::Relaxed) {
            break;
        }
        let accepted = tokio::select! {
            result = listener.accept() => result,
            _ = tokio::time::sleep(Duration::from_millis(500)) => continue,
        };
        let (tcp, peer_addr) = match accepted {
            Ok(pair) => pair,
            Err(error) => {
                diag_warn!("accept failed: {error}");
                tokio::time::sleep(Duration::from_millis(200)).await;
                continue;
            }
        };
        if let Some(limiter) = &options.limiter {
            if !limiter.admit(peer_addr.ip()) {
                continue;
            }
        }
        let identity = identity.clone();
        let options = Arc::clone(&options);
        let registry = Arc::clone(&registry);
        tokio::spawn(async move {
            if let Err(error) = handle_inbound_connection(tcp, identity, options, registry).await {
                diag_warn!("inbound connection from {peer_addr} failed: {error}");
            }
        });
    }
}

async fn handle_inbound_connection(
    tcp: TcpStream,
    identity: Identity,
    options: Arc<InboundOptions>,
    registry: Arc<InboundRegistry>,
) -> Result<(), NetError> {
    tcp.set_nodelay(true).map_err(NetError::Io)?;
    let acceptor = TlsAcceptor::from(identity.server_config(None)?);
    let mut tls = match timeout(DATA_HELLO_TIMEOUT, acceptor.accept(tcp)).await {
        Ok(result) => result.map_err(NetError::Io)?,
        Err(_) => return Ok(()),
    };
    let _ = tls.get_ref().0.set_nodelay(true);
    let peer = peer_fingerprint(tls.get_ref().1.peer_certificates())?;
    let first = match timeout(DATA_HELLO_TIMEOUT, read_control(&mut tls)).await {
        Ok(message) => message?,
        Err(_) => return Ok(()),
    };
    match first {
        ControlMessage::DataHello { session_token } => {
            let route = registry
                .data_routes
                .lock()
                .ok()
                .and_then(|routes| routes.get(&session_token).cloned());
            match route {
                Some(tx) => {
                    tx.send(tls)
                        .await
                        .map_err(|_| NetError::Disconnected("session ended".into()))?;
                    Ok(())
                }
                None => {
                    let message = "unknown session token".to_owned();
                    let _ = write_control(
                        &mut tls,
                        &ControlMessage::Error {
                            code: ErrorCode::AUTH_FAILED,
                            message,
                        },
                    )
                    .await;
                    Ok(())
                }
            }
        }
        ControlMessage::Hello(hello) => {
            check_version(&hello)?;
            write_control(
                &mut tls,
                &ControlMessage::HelloAck(hello_for(&identity, &options.device_name)),
            )
            .await?;
            handle_control_connection(tls, peer, identity, options, registry).await
        }
        ControlMessage::Error { .. } => Ok(()),
        other => Err(NetError::Protocol(format!(
            "expected HELLO or DATA_HELLO, got {other:?}"
        ))),
    }
}

async fn handle_control_connection(
    mut control: server::TlsStream<TcpStream>,
    peer: [u8; 32],
    identity: Identity,
    options: Arc<InboundOptions>,
    registry: Arc<InboundRegistry>,
) -> Result<(), NetError> {
    loop {
        let message = match timeout(OFFER_WAIT_TIMEOUT, read_control(&mut control)).await {
            Ok(message) => message?,
            Err(_) => return Ok(()),
        };
        match message {
            ControlMessage::Offer(offer) => {
                return run_inbound_offer(control, peer, offer, identity, options, registry).await;
            }
            ControlMessage::Chat(chat) => {
                let message_id = chat.message_id;
                let rejected = match &options.on_chat {
                    Some(callback) => callback(peer, chat).err(),
                    None => Some((
                        ErrorCode::REJECTED,
                        "chat is not enabled on this device".to_owned(),
                    )),
                };
                match rejected {
                    None => {
                        write_control(&mut control, &ControlMessage::ChatAck { message_id })
                            .await?;
                    }
                    Some((code, message)) => {
                        write_control(&mut control, &ControlMessage::Error { code, message })
                            .await?;
                    }
                }
            }
            ControlMessage::ChatAck { .. } | ControlMessage::Pong { .. } => {}
            ControlMessage::Ping { nonce } => {
                write_control(&mut control, &ControlMessage::Pong { nonce }).await?;
            }
            ControlMessage::Probe { nonce, bytes } => {
                serve_probe(&mut control, bytes).await?;
                write_control(&mut control, &ControlMessage::ProbeAck { nonce }).await?;
            }
            ControlMessage::Cancel { reason } if reason == "probe complete" => return Ok(()),
            ControlMessage::Error { .. } => return Ok(()),
            other => {
                let message = format!("unexpected control message {other:?}");
                let _ = write_control(
                    &mut control,
                    &ControlMessage::Error {
                        code: ErrorCode::REJECTED,
                        message: message.clone(),
                    },
                )
                .await;
                return Err(NetError::Protocol(message));
            }
        }
    }
}

async fn run_inbound_offer(
    mut control: server::TlsStream<TcpStream>,
    peer_fingerprint: [u8; 32],
    offer: Offer,
    identity: Identity,
    options: Arc<InboundOptions>,
    registry: Arc<InboundRegistry>,
) -> Result<(), NetError> {
    let out_dir = options
        .out_dir_provider
        .as_ref()
        .map_or_else(|| options.out_dir.clone(), |provider| provider());
    std::fs::create_dir_all(&out_dir).map_err(NetError::Io)?;
    let root = tokio::fs::canonicalize(&out_dir)
        .await
        .map_err(NetError::Io)?;
    let free = available_space(&root).unwrap_or(u64::MAX);
    let max_bytes = options
        .max_bytes
        .min(free.saturating_sub(FREE_SPACE_RESERVE));

    let existing = registry
        .sessions
        .lock()
        .ok()
        .and_then(|sessions| sessions.get(&offer.session_id).cloned())
        .filter(|active| active.peer_fingerprint == peer_fingerprint);

    if let Some(active) = &existing {
        if let Ok(mut sessions) = registry.sessions.lock() {
            if let Some(entry) = sessions.get_mut(&offer.session_id) {
                if Arc::ptr_eq(&entry.state, &active.state) {
                    entry.in_attempt = true;
                }
            }
        }
    }
    let (state, started, commands) = if let Some(active) = existing {
        (
            Arc::clone(&active.state),
            active.started,
            active.commands.clone(),
        )
    } else {
        if offer.estimated_bytes > max_bytes || offer.estimated_items > options.max_items {
            let message = format!(
                "offer of {} bytes/{} items exceeds receiver limits",
                offer.estimated_bytes, offer.estimated_items
            );
            reject_and_drain(&mut control, ErrorCode::LIMIT_EXCEEDED, &message).await?;
            return Ok(());
        }
        let (journal, journal_state) = if offer.resume {
            let Some(journal_state) =
                Journal::load(&root, offer.session_id).map_err(NetError::Io)?
            else {
                let message = NO_DURABLE_STATE.to_owned();
                reject_and_drain(&mut control, ErrorCode::REJECTED, &message).await?;
                return Ok(());
            };
            let journal =
                Arc::new(Journal::open_append(&root, offer.session_id).map_err(NetError::Io)?);
            (journal, journal_state)
        } else {
            let journal = Arc::new(Journal::create(&root, offer.session_id).map_err(NetError::Io)?);
            (journal, JournalState::default())
        };
        let accept = Arc::clone(&options.accept);
        let offer_for_accept = offer.clone();
        let accepted =
            match tokio::task::spawn_blocking(move || accept(&offer_for_accept, peer_fingerprint))
                .await
            {
                Ok(value) => value,
                Err(error) => {
                    return Err(NetError::Protocol(format!(
                        "accept callback failed: {error}"
                    )));
                }
            };
        let Some(setup) = accepted else {
            let _ = journal.remove();
            let message = "receiver declined the offer".to_owned();
            reject_and_drain(&mut control, ErrorCode::REJECTED, &message).await?;
            return Ok(());
        };
        let AcceptedSession {
            progress,
            on_file,
            commands,
        } = setup;
        let state = Arc::new(ReceiveState::new(
            root.clone(),
            offer.session_id,
            journal,
            journal_state,
            options.conflict,
            max_bytes,
            options.max_items,
            Some(progress),
            on_file,
        ));
        let started = Instant::now();
        if let Ok(mut sessions) = registry.sessions.lock() {
            sessions.insert(
                offer.session_id,
                ActiveInbound {
                    state: Arc::clone(&state),
                    peer_fingerprint,
                    started,
                    last_progress_at: started,
                    commands: commands.clone(),
                    in_attempt: true,
                },
            );
        }
        (state, started, commands)
    };

    let mut token = [0_u8; 32];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut token)
        .map_err(|_| NetError::Protocol("secure random source failed".into()))?;
    let (data_tx, data_rx) = mpsc::channel::<server::TlsStream<TcpStream>>(16);
    if let Ok(mut routes) = registry.data_routes.lock() {
        routes.insert(token, data_tx);
    }
    let accept_message = ControlMessage::Accept(Accept {
        session_token: token,
        session_id: offer.session_id,
        conflict_policy: options.conflict,
    });
    if let Err(error) = write_control(&mut control, &accept_message).await {
        if let Ok(mut routes) = registry.data_routes.lock() {
            routes.remove(&token);
        }
        remove_active_session(&registry, offer.session_id, &state);
        return Err(error);
    }
    state.begin_attempt();
    let bytes_before = state.received.load(Ordering::Relaxed);
    diag_info!(
        "session {} accepted from peer ({} B, {} items, {})",
        hex_session(&offer.session_id),
        offer.estimated_bytes,
        offer.estimated_items,
        if offer.resume { "resume" } else { "fresh" }
    );
    let result = run_inbound_attempt(
        control,
        peer_fingerprint,
        Arc::clone(&state),
        data_rx,
        commands.clone(),
    )
    .await;
    if let Ok(mut routes) = registry.data_routes.lock() {
        routes.remove(&token);
    }
    match result {
        Ok(summary) => {
            let _ = state.journal.remove();
            remove_active_session(&registry, offer.session_id, &state);
            diag_info!(
                "session {} completed: {} files/{} B in {:?}",
                hex_session(&offer.session_id),
                summary.received_files,
                summary.received_bytes,
                started.elapsed()
            );
            let report = ReceiveReport {
                path: root,
                bytes: summary.received_bytes,
                files: summary.received_files,
                skipped_files: summary.skipped_files,
                skipped_bytes: summary.skipped_bytes,
                elapsed: started.elapsed(),
                digest: summary.digest,
                peer_fingerprint,
                session_id: offer.session_id,
            };
            (options.on_outcome)(InboundOutcome {
                session_id: offer.session_id,
                peer_fingerprint,
                result: Ok(report),
            });
        }
        Err(AttemptError::Disconnected(error)) => {
            let _ = state.journal.flush();
            let progressed = state.received.load(Ordering::Relaxed) > bytes_before;
            let mut expired = true;
            let mut remaining = RECEIVE_RECONNECT_WINDOW;
            if let Ok(mut sessions) = registry.sessions.lock() {
                if let Some(active) = sessions.get_mut(&offer.session_id) {
                    if Arc::ptr_eq(&active.state, &state) {
                        active.in_attempt = false;
                        if progressed {
                            active.last_progress_at = Instant::now();
                        }
                        let elapsed = active.last_progress_at.elapsed();
                        expired = elapsed > RECEIVE_RECONNECT_WINDOW;
                        remaining = RECEIVE_RECONNECT_WINDOW.saturating_sub(elapsed);
                    }
                }
            }
            if expired {
                let _ = state.journal.remove();
                remove_active_session(&registry, offer.session_id, &state);
                diag_error!(
                    "session {} aborted: no reconnection ({error})",
                    hex_session(&offer.session_id)
                );
                (options.on_outcome)(InboundOutcome {
                    session_id: offer.session_id,
                    peer_fingerprint,
                    result: Err(error),
                });
            } else {
                diag_warn!(
                    "session {} interrupted, waiting for the sender to resume: {error}",
                    hex_session(&offer.session_id)
                );
                let registry_expiry = Arc::clone(&registry);
                let options_expiry = Arc::clone(&options);
                let state_expiry = Arc::clone(&state);
                let commands_expiry = commands.clone();
                let session_id = offer.session_id;
                tokio::spawn(async move {
                    // While no attempt is running, honour a queued cancel so a
                    // receiver that stops waiting does not hold the journal
                    // open for the whole reconnect window. `try_lock` keeps
                    // this poller from competing with a resumed attempt.
                    let mut poll = tokio::time::interval(Duration::from_millis(100));
                    poll.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
                    let mut cancel_reason: Option<String> = None;
                    let deadline = tokio::time::Instant::now() + remaining;
                    loop {
                        tokio::select! {
                            _ = tokio::time::sleep_until(deadline) => break,
                            _ = poll.tick() => {
                                if let Some(rx) = &commands_expiry {
                                    if let Ok(mut guard) = rx.try_lock() {
                                        while let Ok(command) = guard.try_recv() {
                                            if let SessionCommand::Cancel = command {
                                                cancel_reason = Some("receiver cancelled".into());
                                                break;
                                            }
                                        }
                                    }
                                }
                                if cancel_reason.is_some() {
                                    break;
                                }
                            }
                        }
                    }
                    let remove = match registry_expiry.sessions.lock() {
                        Ok(mut sessions) => match sessions.get(&session_id) {
                            Some(active) if Arc::ptr_eq(&active.state, &state_expiry) => {
                                let timed_out = cancel_reason.is_none()
                                    && !active.in_attempt
                                    && active.last_progress_at.elapsed()
                                        >= RECEIVE_RECONNECT_WINDOW;
                                if timeline_due(active, cancel_reason.is_some(), timed_out) {
                                    sessions.remove(&session_id);
                                    true
                                } else {
                                    false
                                }
                            }
                            _ => false,
                        },
                        Err(_) => false,
                    };
                    if remove {
                        let _ = state_expiry.journal.remove();
                        let error = match cancel_reason {
                            Some(reason) => {
                                diag_info!(
                                    "session {} cancelled while waiting to resume",
                                    hex_session(&session_id)
                                );
                                NetError::Rejected {
                                    code: ErrorCode::CANCELLED,
                                    message: reason,
                                }
                            }
                            None => {
                                diag_error!(
                                    "session {} aborted: reconnection window expired",
                                    hex_session(&session_id)
                                );
                                NetError::Disconnected(
                                    "timed out waiting for the sender to resume".into(),
                                )
                            }
                        };
                        (options_expiry.on_outcome)(InboundOutcome {
                            session_id,
                            peer_fingerprint,
                            result: Err(error),
                        });
                    }
                });
            }
        }
        Err(AttemptError::Fatal(error)) => {
            let _ = state.journal.remove();
            remove_active_session(&registry, offer.session_id, &state);
            diag_error!("session {} failed: {error}", hex_session(&offer.session_id));
            (options.on_outcome)(InboundOutcome {
                session_id: offer.session_id,
                peer_fingerprint,
                result: Err(error),
            });
        }
    }
    let _ = identity;
    Ok(())
}

/// Whether the delayed-expiry task should drop an interrupted session. A
/// cancel applies immediately; a timeout only once no new attempt took over
/// and the reconnect window really elapsed.
fn timeline_due(active: &ActiveInbound, cancelled: bool, timed_out: bool) -> bool {
    cancelled || (timed_out && !active.in_attempt)
}

fn remove_active_session(registry: &InboundRegistry, id: SessionId, state: &Arc<ReceiveState>) {
    if let Ok(mut sessions) = registry.sessions.lock() {
        if sessions
            .get(&id)
            .is_some_and(|active| Arc::ptr_eq(&active.state, state))
        {
            sessions.remove(&id);
        }
    }
}

async fn recv_session_command(commands: &Option<SessionCommandReceiver>) -> Option<SessionCommand> {
    let Some(rx) = commands else {
        return std::future::pending().await;
    };
    let mut guard = rx.lock().await;
    loop {
        match guard.recv().await {
            Some(command) => return Some(command),
            // The node side is gone; keep this select branch pending instead
            // of spinning on a closed channel.
            None => std::future::pending::<()>().await,
        }
    }
}

async fn run_inbound_attempt(
    control: server::TlsStream<TcpStream>,
    peer_fingerprint: [u8; 32],
    state: Arc<ReceiveState>,
    mut data_rx: mpsc::Receiver<server::TlsStream<TcpStream>>,
    commands: Option<SessionCommandReceiver>,
) -> Result<SessionSummary, AttemptError> {
    let (mut control_reader, mut control_writer) = tokio::io::split(control);
    let (message_tx, mut message_rx) = mpsc::channel(64);
    let mut control_task = tokio::spawn(async move {
        while let Ok(message) = read_control(&mut control_reader).await {
            if message_tx.send(message).await.is_err() {
                break;
            }
        }
    });

    let mut data_tasks = JoinSet::new();
    let mut session_done: Option<SessionDone> = None;
    let mut expected_files = 0_u64;
    let mut expected_bytes = 0_u64;
    let mut error_sent = false;

    let loop_result: Result<(), AttemptError> = 'session: loop {
        tokio::select! {
            data = data_rx.recv() => {
                if let Some(tls) = data {
                    let state = Arc::clone(&state);
                    data_tasks.spawn(serve_inbound_data_tls(tls, peer_fingerprint, state));
                }
            }
            joined = data_tasks.join_next(), if !data_tasks.is_empty() => {
                match joined {
                    Some(Ok(Ok(()))) => {}
                    Some(Ok(Err(error))) => {
                        diag_warn!(
                            "session {}: data connection failed: {error}",
                            hex_session(&state.session_id)
                        );
                        break Err(classify(error));
                    }
                    Some(Err(error)) => {
                        diag_error!(
                            "session {}: data task aborted: {error}",
                            hex_session(&state.session_id)
                        );
                        break Err(AttemptError::Fatal(NetError::Protocol(format!(
                            "data task failed: {error}"
                        ))));
                    }
                    None => {}
                }
            }
            command = recv_session_command(&commands) => {
                match command {
                    Some(SessionCommand::Cancel) => {
                        let _ = state.journal.flush();
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Cancel {
                                reason: "receiver cancelled".into(),
                            },
                        )
                        .await;
                        break 'session Err(AttemptError::Fatal(NetError::Rejected {
                            code: ErrorCode::CANCELLED,
                            message: "receiver cancelled".into(),
                        }));
                    }
                    Some(SessionCommand::Pause) => {
                        let session_id = hex_session(&state.session_id);
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Pause { session_id },
                        )
                        .await;
                    }
                    Some(SessionCommand::Resume) => {
                        let session_id = hex_session(&state.session_id);
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Resume { session_id },
                        )
                        .await;
                    }
                    None => unreachable!("recv_session_command never resolves to None"),
                }
            }
            message = message_rx.recv() => {
                match message {
                    Some(ControlMessage::ManifestPage(page)) => {
                        match state.apply_manifest_page(page, &mut expected_files, &mut expected_bytes).await {
                            Ok(()) => {}
                            Err((code, message)) => {
                                let _ = write_control(
                                    &mut control_writer,
                                    &ControlMessage::Error { code, message: message.clone() },
                                ).await;
                                error_sent = true;
                                break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                            }
                        }
                    }
                    Some(ControlMessage::FileDone(done)) => {
                        if let Err((code, message)) = state.finish_file(&done).await {
                            let _ = write_control(
                                &mut control_writer,
                                &ControlMessage::Error { code, message: message.clone() },
                            ).await;
                            error_sent = true;
                            break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                        }
                    }
                    Some(ControlMessage::FilesDone { files }) => {
                        for done in files {
                            if let Err((code, message)) = state.finish_file(&done).await {
                                let _ = write_control(
                                    &mut control_writer,
                                    &ControlMessage::Error { code, message: message.clone() },
                                ).await;
                                error_sent = true;
                                break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                            }
                        }
                    }
                    Some(ControlMessage::ResumeQuery(query)) => {
                        if query.session_id != state.session_id {
                            let message = "resume query for another session".to_owned();
                            let _ = write_control(
                                &mut control_writer,
                                &ControlMessage::Error { code: ErrorCode::REJECTED, message: message.clone() },
                            ).await;
                            error_sent = true;
                            break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                        }
                        for page in state.resume_pages() {
                            if let Err(error) = write_control(
                                &mut control_writer,
                                &ControlMessage::ResumeStatePage(page),
                            ).await {
                                break 'session Err(classify(error));
                            }
                        }
                    }
                    Some(ControlMessage::Pause { session_id }) => {
                        state.paused.store(true, Ordering::Relaxed);
                        let _ = state.journal.flush();
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Pause { session_id },
                        ).await;
                    }
                    Some(ControlMessage::Resume { session_id }) => {
                        state.paused.store(false, Ordering::Relaxed);
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Resume { session_id },
                        ).await;
                    }
                    Some(ControlMessage::SessionDone(done)) => {
                        session_done = Some(done);
                        break Ok(());
                    }
                    Some(ControlMessage::Ping { nonce }) => {
                        if let Err(error) = write_control(
                            &mut control_writer,
                            &ControlMessage::Pong { nonce },
                        ).await {
                            break 'session Err(classify(error));
                        }
                    }
                    Some(ControlMessage::Error { code, message }) => {
                        break 'session Err(AttemptError::Fatal(NetError::Peer { code, message }));
                    }
                    Some(ControlMessage::Cancel { reason }) => {
                        let _ = state.journal.flush();
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Cancel { reason: reason.clone() },
                        ).await;
                        break 'session Err(AttemptError::Fatal(NetError::Rejected {
                            code: ErrorCode::CANCELLED,
                            message: reason,
                        }));
                    }
                    Some(_) => {}
                    None => {
                        break 'session Err(AttemptError::Disconnected(NetError::Disconnected(
                            "control connection closed before SESSION_DONE".into(),
                        )));
                    }
                }
            }
        }
    };

    if let Err(error) = loop_result {
        data_tasks.abort_all();
        while data_tasks.join_next().await.is_some() {}
        if !error_sent {
            if let AttemptError::Fatal(cause) = &error {
                if let Some((code, message)) = relay_error(cause) {
                    diag_error!(
                        "session {} aborted: {message}",
                        hex_session(&state.session_id)
                    );
                    let _ = write_control(
                        &mut control_writer,
                        &ControlMessage::Error { code, message },
                    )
                    .await;
                }
            }
        }
        wait_control_close(&mut control_task, &mut message_rx).await;
        return Err(error);
    }

    while let Some(joined) = data_tasks.join_next().await {
        match joined {
            Ok(Ok(())) => {}
            Ok(Err(error)) => {
                diag_warn!(
                    "session {}: data connection failed after SESSION_DONE: {error}",
                    hex_session(&state.session_id)
                );
                control_task.abort();
                return Err(classify(error));
            }
            Err(error) => {
                control_task.abort();
                return Err(AttemptError::Fatal(NetError::Protocol(format!(
                    "data task failed: {error}"
                ))));
            }
        }
    }
    control_task.abort();

    let done = session_done
        .ok_or_else(|| AttemptError::Fatal(NetError::Protocol("missing SESSION_DONE".into())))?;
    if done.files != expected_files || done.bytes != expected_bytes {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "sender summary mismatch: {} files/{} bytes vs {expected_files}/{expected_bytes}",
            done.files, done.bytes
        ))));
    }
    let summary = state.finish_session().await.map_err(AttemptError::Fatal)?;
    if summary.received_files + summary.skipped_files != expected_files {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "finalized {} files and skipped {}, manifest had {expected_files}",
            summary.received_files, summary.skipped_files
        ))));
    }
    if summary.received_bytes + summary.skipped_bytes != expected_bytes {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "finalized {} bytes and skipped {}, manifest had {expected_bytes}",
            summary.received_bytes, summary.skipped_bytes
        ))));
    }
    write_control(
        &mut control_writer,
        &ControlMessage::SessionResult(SessionResult {
            files: summary.received_files,
            bytes: summary.received_bytes,
            skipped_files: summary.skipped_files,
            skipped_bytes: summary.skipped_bytes,
            digest: summary.digest,
            elapsed_ms: 0,
        }),
    )
    .await
    .map_err(classify)?;
    Ok(summary)
}

async fn serve_inbound_data_tls(
    mut tls: server::TlsStream<TcpStream>,
    expected_peer: [u8; 32],
    state: Arc<ReceiveState>,
) -> Result<(), NetError> {
    let _ = tls.get_ref().0.set_nodelay(true);
    let actual = peer_fingerprint(tls.get_ref().1.peer_certificates())?;
    if actual != expected_peer {
        let message = "data connection used a different certificate".to_owned();
        let _ = write_control(
            &mut tls,
            &ControlMessage::Error {
                code: ErrorCode::AUTH_FAILED,
                message: message.clone(),
            },
        )
        .await;
        return Err(NetError::Protocol(message));
    }
    write_control(&mut tls, &ControlMessage::DataReady).await?;
    serve_data_frames(tls, state).await
}

/// Send one chat message over a short-lived authenticated control connection
/// and wait until the receiver acknowledges it.
pub async fn send_chat(
    addr: &PeerAddr,
    identity: &Identity,
    device_name: &str,
    expected_fingerprint: Option<[u8; 32]>,
    routes: Vec<crate::RouteCandidate>,
    local_ip: Option<IpAddr>,
    message: ChatMessage,
) -> Result<(), NetError> {
    let mut options = SendOptions::new(device_name);
    options.expected_fingerprint = expected_fingerprint;
    options.routes = routes;
    options.local_ip = local_ip;
    let config = identity.client_config(options.expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let (mut control, _, _, _, _) = connect_control(&connector, addr, &options).await?;
    write_control(
        &mut control,
        &ControlMessage::Hello(hello(identity, &options.device_name)),
    )
    .await?;
    match timeout(DATA_HELLO_TIMEOUT, read_control(&mut control))
        .await
        .map_err(|_| NetError::Protocol("receiver did not answer HELLO".into()))??
    {
        ControlMessage::HelloAck(hello) => check_version(&hello)?,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected HELLO_ACK, got {other:?}"
            )));
        }
    }
    let message_id = message.message_id;
    write_control(&mut control, &ControlMessage::Chat(message)).await?;
    timeout(DATA_HELLO_TIMEOUT, async {
        loop {
            match read_control(&mut control).await? {
                ControlMessage::ChatAck { message_id: ack } if ack == message_id => return Ok(()),
                ControlMessage::Error { code, message } => {
                    return Err(NetError::Peer { code, message });
                }
                ControlMessage::Reject { code, message } => {
                    return Err(NetError::Rejected { code, message });
                }
                _ => {}
            }
        }
    })
    .await
    .map_err(|_| NetError::Protocol("chat acknowledgement timed out".into()))??;
    Ok(())
}

/// Accept one control connection, receive a paged manifest, accept data
/// connections until the sender is done, and verify the result. A dropped
/// connection keeps the durable journal and waits for the sender to reconnect.
pub async fn receive_once(
    listener: &TcpListener,
    identity: &Identity,
    options: ReceiveOptions,
) -> Result<ReceiveReport, NetError> {
    std::fs::create_dir_all(&options.out_dir).map_err(NetError::Io)?;
    let root = tokio::fs::canonicalize(&options.out_dir)
        .await
        .map_err(NetError::Io)?;
    let free = available_space(&root).unwrap_or(u64::MAX);
    let free_limit = free.saturating_sub(FREE_SPACE_RESERVE);
    let max_bytes = options.max_bytes.min(free_limit);
    let started = Instant::now();

    let mut active: Option<(SessionId, Arc<ReceiveState>)> = None;
    // The receiver keeps the journal for as long as the sender keeps trying.
    // Measuring from the last accepted byte instead of from the start of the
    // session means a long transfer stays resumable while it is still moving.
    let mut last_progress_at = Instant::now();
    'accept: loop {
        let (tcp, peer_addr) = listener.accept().await.map_err(NetError::Io)?;
        tcp.set_nodelay(true).map_err(NetError::Io)?;
        if let Some(limiter) = &options.limiter {
            if !limiter.admit(peer_addr.ip()) {
                // Drop the socket without a TLS handshake; the peer can retry
                // after the bucket refills.
                continue 'accept;
            }
        }

        let config = identity.server_config(options.expected_fingerprint)?;
        let acceptor = TlsAcceptor::from(config);
        // A peer that opens the socket and stalls must not block other
        // devices. Drop the connection and keep accepting instead.
        let mut control = match timeout(DATA_HELLO_TIMEOUT, acceptor.accept(tcp)).await {
            Ok(result) => result.map_err(NetError::Io)?,
            Err(_) => continue 'accept,
        };
        let peer_fingerprint = peer_fingerprint(control.get_ref().1.peer_certificates())?;

        let hello = match timeout(DATA_HELLO_TIMEOUT, read_control(&mut control)).await {
            Ok(message) => message?,
            Err(_) => continue 'accept,
        };
        match hello {
            ControlMessage::Hello(hello) => {
                check_version(&hello)?;
                write_control(
                    &mut control,
                    &ControlMessage::HelloAck(hello_for(identity, &options.device_name)),
                )
                .await?;
            }
            ControlMessage::Error { code, message } => {
                return Err(NetError::Peer { code, message });
            }
            other => {
                return Err(NetError::Protocol(format!("expected HELLO, got {other:?}")));
            }
        }

        let offer = loop {
            let message = match timeout(OFFER_WAIT_TIMEOUT, read_control(&mut control)).await {
                Ok(message) => message?,
                // A peer that authenticates and then stalls must not hold the
                // receive slot for everyone else.
                Err(_) => continue 'accept,
            };
            match message {
                ControlMessage::Offer(offer) => break offer,
                ControlMessage::Probe { nonce, bytes } => {
                    serve_probe(&mut control, bytes).await?;
                    write_control(&mut control, &ControlMessage::ProbeAck { nonce }).await?;
                }
                // The probe client says goodbye instead of sending an offer.
                ControlMessage::Cancel { reason } if reason == "probe complete" => {
                    continue 'accept;
                }
                ControlMessage::Error { code, message } => {
                    return Err(NetError::Peer { code, message });
                }
                other => {
                    return Err(NetError::Protocol(format!("expected OFFER, got {other:?}")));
                }
            }
        };

        let state = match &active {
            Some((id, state)) if *id == offer.session_id => Arc::clone(state),
            _ => {
                // A new session starts a new outage window: without this, a
                // receiver idle for longer than the window would drop the very
                // first interrupted attempt.
                last_progress_at = Instant::now();
                if offer.resume {
                    let journal_state = match Journal::load(&root, offer.session_id) {
                        Ok(Some(state)) => state,
                        Ok(None) => {
                            let message = NO_DURABLE_STATE.to_owned();
                            diag_warn!(
                                "session {} asked to resume but has no journal under {}",
                                hex_session(&offer.session_id),
                                root.display()
                            );
                            // Reject just this attempt and keep listening: the
                            // sender falls back to a fresh session under the same
                            // id and reconnects immediately.
                            reject_and_drain(&mut control, ErrorCode::REJECTED, &message).await?;
                            continue 'accept;
                        }
                        Err(error) => return Err(NetError::Io(error)),
                    };
                    diag_info!(
                        "session {} resuming from journal in {}",
                        hex_session(&offer.session_id),
                        root.display()
                    );
                    let journal = Arc::new(Journal::open_append(&root, offer.session_id)?);
                    Arc::new(ReceiveState::new(
                        root.clone(),
                        offer.session_id,
                        journal,
                        journal_state,
                        options.conflict,
                        max_bytes,
                        options.max_items,
                        options.progress.clone(),
                        options.on_file.clone(),
                    ))
                } else {
                    if let Err((code, message)) = validate_offer(&offer, &options) {
                        reject_and_drain(&mut control, code, &message).await?;
                        return Err(NetError::Rejected { code, message });
                    }
                    if !(options.confirm)(&offer, peer_fingerprint) {
                        let message = "receiver declined the offer".to_owned();
                        reject_and_drain(&mut control, ErrorCode::REJECTED, &message).await?;
                        return Err(NetError::Rejected {
                            code: ErrorCode::REJECTED,
                            message,
                        });
                    }
                    let journal = Arc::new(Journal::create(&root, offer.session_id)?);
                    Arc::new(ReceiveState::new(
                        root.clone(),
                        offer.session_id,
                        journal,
                        JournalState::default(),
                        options.conflict,
                        max_bytes,
                        options.max_items,
                        options.progress.clone(),
                        options.on_file.clone(),
                    ))
                }
            }
        };

        let mut token = [0_u8; 32];
        rustls::crypto::ring::default_provider()
            .secure_random
            .fill(&mut token)
            .map_err(|_| NetError::Protocol("secure random source failed".into()))?;
        write_control(
            &mut control,
            &ControlMessage::Accept(Accept {
                session_token: token,
                session_id: offer.session_id,
                conflict_policy: options.conflict,
            }),
        )
        .await?;

        state.begin_attempt();
        let bytes_before = state.received.load(Ordering::Relaxed);
        diag_info!(
            "session {} accepted from {peer_addr} ({} B, {} items, {})",
            hex_session(&offer.session_id),
            offer.estimated_bytes,
            offer.estimated_items,
            if offer.resume { "resume" } else { "fresh" }
        );
        let result = run_receive_attempt(
            listener,
            control,
            token,
            peer_fingerprint,
            Arc::clone(&state),
            identity,
            &options,
        )
        .await;
        match result {
            Ok(summary) => {
                if let Err(error) = state.journal.remove() {
                    return Err(NetError::Io(error));
                }
                diag_info!(
                    "session {} completed: {} files/{} B in {:?}",
                    hex_session(&offer.session_id),
                    summary.received_files,
                    summary.received_bytes,
                    started.elapsed()
                );
                return Ok(ReceiveReport {
                    path: root,
                    bytes: summary.received_bytes,
                    files: summary.received_files,
                    skipped_files: summary.skipped_files,
                    skipped_bytes: summary.skipped_bytes,
                    elapsed: started.elapsed(),
                    digest: summary.digest,
                    peer_fingerprint,
                    session_id: offer.session_id,
                });
            }
            Err(AttemptError::Disconnected(error)) => {
                let _ = state.journal.flush();
                if state.received.load(Ordering::Relaxed) > bytes_before {
                    last_progress_at = Instant::now();
                }
                active = Some((offer.session_id, state));
                if last_progress_at.elapsed() > RECEIVE_RECONNECT_WINDOW {
                    diag_error!(
                        "session {} aborted: no reconnection for {:?} ({error})",
                        hex_session(&offer.session_id),
                        last_progress_at.elapsed()
                    );
                    return Err(error);
                }
                diag_warn!(
                    "session {} interrupted, waiting for the sender to resume: {error}",
                    hex_session(&offer.session_id)
                );
            }
            Err(AttemptError::Fatal(error)) => {
                diag_error!("session {} failed: {error}", hex_session(&offer.session_id));
                return Err(error);
            }
        }
    }
}

enum AttemptError {
    Disconnected(NetError),
    Fatal(NetError),
}

fn classify(error: NetError) -> AttemptError {
    if error.is_retryable() {
        AttemptError::Disconnected(error)
    } else {
        AttemptError::Fatal(error)
    }
}

/// Receiver-side failure that the sender should hear about on the control
/// channel. Without this frame the sender only sees its data connection die
/// ("An existing connection was forcibly closed by the remote host"), which is
/// indistinguishable from a network drop and hides the real cause.
///
/// Deliberately left out: connection-level failures (must stay retryable),
/// errors that came from the peer, and protocol/framing violations. A data
/// socket that fails its handshake is usually a stray connection from the
/// previous attempt, so tearing the session down loudly would be wrong.
fn relay_error(error: &NetError) -> Option<(ErrorCode, String)> {
    match error {
        NetError::DigestMismatch { .. } => Some((ErrorCode::HASH_MISMATCH, error.to_string())),
        NetError::Path(_) | NetError::DestinationExists(_) => {
            Some((ErrorCode::PATH_INVALID, error.to_string()))
        }
        NetError::Io(_) | NetError::Local(_) => Some((ErrorCode::IO_ERROR, error.to_string())),
        _ => None,
    }
}

#[allow(clippy::too_many_arguments)]
async fn run_receive_attempt(
    listener: &TcpListener,
    control: tokio_rustls::server::TlsStream<TcpStream>,
    token: [u8; 32],
    peer_fingerprint: [u8; 32],
    state: Arc<ReceiveState>,
    identity: &Identity,
    _options: &ReceiveOptions,
) -> Result<SessionSummary, AttemptError> {
    let (mut control_reader, mut control_writer) = tokio::io::split(control);
    let (message_tx, mut message_rx) = mpsc::channel(64);
    let mut control_task = tokio::spawn(async move {
        while let Ok(message) = read_control(&mut control_reader).await {
            if message_tx.send(message).await.is_err() {
                break;
            }
        }
    });

    let data_config = identity
        .server_config(Some(peer_fingerprint))
        .map_err(AttemptError::Fatal)?;
    let data_acceptor = TlsAcceptor::from(data_config);
    let mut data_tasks = JoinSet::new();
    let mut session_done: Option<SessionDone> = None;
    let mut expected_files = 0_u64;
    let mut expected_bytes = 0_u64;
    // Set once an ERROR frame went out, so the early return below does not send
    // a second, less specific one.
    let mut error_sent = false;

    let loop_result: Result<(), AttemptError> = 'session: loop {
        tokio::select! {
            accepted = listener.accept() => {
                let (tcp, _) = accepted
                    .map_err(|error| AttemptError::Disconnected(NetError::Io(error)))?;
                tcp.set_nodelay(true)
                    .map_err(|error| AttemptError::Disconnected(NetError::Io(error)))?;
                let acceptor = data_acceptor.clone();
                let state = Arc::clone(&state);
                data_tasks.spawn(async move {
                    serve_data_connection(tcp, acceptor, token, peer_fingerprint, state).await
                });
            }
            joined = data_tasks.join_next(), if !data_tasks.is_empty() => {
                match joined {
                    Some(Ok(Ok(()))) => {}
                    Some(Ok(Err(error))) => {
                        diag_warn!(
                            "session {}: data connection failed: {error}",
                            hex_session(&state.session_id)
                        );
                        break Err(classify(error));
                    }
                    Some(Err(error)) => {
                        diag_error!(
                            "session {}: data task aborted: {error}",
                            hex_session(&state.session_id)
                        );
                        break Err(AttemptError::Fatal(NetError::Protocol(format!(
                            "data task failed: {error}"
                        ))));
                    }
                    None => {}
                }
            }
            message = message_rx.recv() => {
                match message {
                    Some(ControlMessage::ManifestPage(page)) => {
                        match state.apply_manifest_page(page, &mut expected_files, &mut expected_bytes).await {
                            Ok(()) => {}
                            Err((code, message)) => {
                                let _ = write_control(
                                    &mut control_writer,
                                    &ControlMessage::Error { code, message: message.clone() },
                                ).await;
                                error_sent = true;
                                break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                            }
                        }
                    }
                    Some(ControlMessage::FileDone(done)) => {
                        if let Err((code, message)) = state.finish_file(&done).await {
                            let _ = write_control(
                                &mut control_writer,
                                &ControlMessage::Error { code, message: message.clone() },
                            ).await;
                            error_sent = true;
                            break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                        }
                    }
                    Some(ControlMessage::FilesDone { files }) => {
                        for done in files {
                            if let Err((code, message)) = state.finish_file(&done).await {
                                let _ = write_control(
                                    &mut control_writer,
                                    &ControlMessage::Error { code, message: message.clone() },
                                ).await;
                                error_sent = true;
                                break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                            }
                        }
                    }
                    Some(ControlMessage::ResumeQuery(query)) => {
                        if query.session_id != state.session_id {
                            let message = "resume query for another session".to_owned();
                            let _ = write_control(
                                &mut control_writer,
                                &ControlMessage::Error { code: ErrorCode::REJECTED, message: message.clone() },
                            ).await;
                            error_sent = true;
                            break 'session Err(AttemptError::Fatal(NetError::Protocol(message)));
                        }
                        for page in state.resume_pages() {
                            if let Err(error) = write_control(
                                &mut control_writer,
                                &ControlMessage::ResumeStatePage(page),
                            ).await {
                                break 'session Err(classify(error));
                            }
                        }
                    }
                    Some(ControlMessage::Pause { session_id }) => {
                        state.paused.store(true, Ordering::Relaxed);
                        let _ = state.journal.flush();
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Pause { session_id },
                        ).await;
                    }
                    Some(ControlMessage::Resume { session_id }) => {
                        state.paused.store(false, Ordering::Relaxed);
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Resume { session_id },
                        ).await;
                    }
                    Some(ControlMessage::SessionDone(done)) => {
                        session_done = Some(done);
                        break Ok(());
                    }
                    Some(ControlMessage::Ping { nonce }) => {
                        if let Err(error) = write_control(
                            &mut control_writer,
                            &ControlMessage::Pong { nonce },
                        ).await {
                            break 'session Err(classify(error));
                        }
                    }
                    Some(ControlMessage::Error { code, message }) => {
                        break 'session Err(AttemptError::Fatal(NetError::Peer { code, message }));
                    }
                    Some(ControlMessage::Cancel { reason }) => {
                        let _ = state.journal.flush();
                        // Echo the cancellation so a sender that lost its data
                        // connections learns the session ended deliberately.
                        let _ = write_control(
                            &mut control_writer,
                            &ControlMessage::Cancel { reason: reason.clone() },
                        )
                        .await;
                        break 'session Err(AttemptError::Fatal(NetError::Rejected {
                            code: ErrorCode::CANCELLED,
                            message: reason,
                        }));
                    }
                    Some(_) => {}
                    None => {
                        break 'session Err(AttemptError::Disconnected(NetError::Disconnected(
                            "control connection closed before SESSION_DONE".into(),
                        )));
                    }
                }
            }
        }
    };

    if let Err(error) = loop_result {
        // A protocol or connection failure aborts the remaining data tasks
        // instead of waiting for files that will never arrive.
        data_tasks.abort_all();
        while data_tasks.join_next().await.is_some() {}
        if !error_sent {
            if let AttemptError::Fatal(cause) = &error {
                if let Some((code, message)) = relay_error(cause) {
                    diag_error!(
                        "session {} aborted: {message}",
                        hex_session(&state.session_id)
                    );
                    let _ = write_control(
                        &mut control_writer,
                        &ControlMessage::Error { code, message },
                    )
                    .await;
                }
            }
        }
        // The control reader stays alive briefly so the peer can read the ERROR
        // frame before the socket closes and turns into a reset (Windows error
        // 10054), which hides every receiver-side cause from the sender.
        wait_control_close(&mut control_task, &mut message_rx).await;
        return Err(error);
    }

    while let Some(joined) = data_tasks.join_next().await {
        match joined {
            Ok(Ok(())) => {}
            Ok(Err(error)) => {
                diag_warn!(
                    "session {}: data connection failed after SESSION_DONE: {error}",
                    hex_session(&state.session_id)
                );
                control_task.abort();
                return Err(classify(error));
            }
            Err(error) => {
                control_task.abort();
                return Err(AttemptError::Fatal(NetError::Protocol(format!(
                    "data task failed: {error}"
                ))));
            }
        }
    }
    control_task.abort();

    let done = session_done
        .ok_or_else(|| AttemptError::Fatal(NetError::Protocol("missing SESSION_DONE".into())))?;
    if done.files != expected_files || done.bytes != expected_bytes {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "sender summary mismatch: {} files/{} bytes vs {expected_files}/{expected_bytes}",
            done.files, done.bytes
        ))));
    }

    let summary = state.finish_session().await.map_err(AttemptError::Fatal)?;
    if summary.received_files + summary.skipped_files != expected_files {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "finalized {} files and skipped {}, manifest had {expected_files}",
            summary.received_files, summary.skipped_files
        ))));
    }
    if summary.received_bytes + summary.skipped_bytes != expected_bytes {
        return Err(AttemptError::Fatal(NetError::Protocol(format!(
            "finalized {} bytes and skipped {}, manifest had {expected_bytes}",
            summary.received_bytes, summary.skipped_bytes
        ))));
    }

    write_control(
        &mut control_writer,
        &ControlMessage::SessionResult(SessionResult {
            files: summary.received_files,
            bytes: summary.received_bytes,
            skipped_files: summary.skipped_files,
            skipped_bytes: summary.skipped_bytes,
            digest: summary.digest,
            elapsed_ms: 0,
        }),
    )
    .await
    .map_err(classify)?;
    Ok(summary)
}

struct ReceiveState {
    root: PathBuf,
    session_id: SessionId,
    journal: Arc<Journal>,
    journal_state: Mutex<JournalState>,
    conflict: ConflictPolicy,
    max_bytes: u64,
    max_items: u64,
    entries: RwLock<Vec<Option<Arc<FileMeta>>>>,
    files: RwLock<Vec<u32>>,
    paths: Mutex<HashSet<PathBuf>>,
    checked_dirs: Mutex<HashSet<PathBuf>>,
    dirs: Mutex<Vec<(PathBuf, i64)>>,
    known: watch::Sender<u64>,
    failure: Mutex<Option<String>>,
    chunk_hashes: Mutex<HashMap<u32, Vec<Option<[u8; 32]>>>>,
    open_files: Mutex<HashMap<u32, Arc<std::fs::File>>>,
    received: AtomicU64,
    offered_bytes: AtomicU64,
    entry_count: AtomicU64,
    progress: Option<Progress>,
    on_file: Option<FileCallback>,
    paused: AtomicBool,
    /// Everything a batch needs written goes through this fixed pool. Letting
    /// each data connection start its own batch would put dozens of threads on
    /// the same directory, which is slower than a handful of writers.
    write_pool: WritePool,
}

/// Fixed-size pool that writes batch payloads off the async runtime.
struct WritePool {
    tx: std::sync::mpsc::Sender<WriteJob>,
    /// Set when no worker thread could be started; jobs then run inline.
    inline: bool,
}

struct WriteJob {
    payload: Vec<u8>,
    writes: Vec<BatchWrite>,
    done: tokio::sync::oneshot::Sender<std::io::Result<()>>,
}

impl WritePool {
    fn new(workers: usize) -> Self {
        let (tx, rx) = std::sync::mpsc::channel::<WriteJob>();
        let rx = Arc::new(Mutex::new(rx));
        let mut started = 0;
        for index in 0..workers {
            let rx = Arc::clone(&rx);
            let spawned = std::thread::Builder::new()
                .name(format!("sparkdrop-write-{index}"))
                .spawn(move || {
                    loop {
                        let job = {
                            let receiver =
                                rx.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
                            receiver.recv()
                        };
                        let Ok(job) = job else { break };
                        let result = finalize_batch(&job.payload, &job.writes);
                        let _ = job.done.send(result);
                    }
                });
            if spawned.is_err() {
                break;
            }
            started += 1;
        }
        Self {
            tx,
            inline: started == 0,
        }
    }

    /// Queue a batch. The caller awaits `done` for completion.
    fn submit(&self, job: WriteJob) -> std::io::Result<()> {
        if self.inline {
            let result = finalize_batch(&job.payload, &job.writes);
            let _ = job.done.send(result);
            return Ok(());
        }
        self.tx
            .send(job)
            .map_err(|_| std::io::Error::other("write pool stopped"))
    }
}

struct FileMeta {
    file_id: u32,
    rel_path: String,
    target: PathBuf,
    part: PathBuf,
    kind: ManifestEntryKind,
    size: u64,
    mtime: i64,
    chunk_size: u32,
    batch_id: u32,
    skip: bool,
    received: AtomicU64,
    digest: Mutex<Option<[u8; 32]>>,
    finalized: AtomicBool,
}

struct SessionSummary {
    received_files: u64,
    received_bytes: u64,
    skipped_files: u64,
    skipped_bytes: u64,
    digest: [u8; 32],
}

impl ReceiveState {
    #[allow(clippy::too_many_arguments)]
    fn new(
        root: PathBuf,
        session_id: SessionId,
        journal: Arc<Journal>,
        journal_state: JournalState,
        conflict: ConflictPolicy,
        max_bytes: u64,
        max_items: u64,
        progress: Option<Progress>,
        on_file: Option<FileCallback>,
    ) -> Self {
        Self {
            root,
            session_id,
            journal,
            journal_state: Mutex::new(journal_state),
            conflict,
            max_bytes,
            max_items,
            entries: RwLock::new(Vec::new()),
            files: RwLock::new(Vec::new()),
            paths: Mutex::new(HashSet::new()),
            checked_dirs: Mutex::new(HashSet::new()),
            dirs: Mutex::new(Vec::new()),
            known: watch::channel(0).0,
            failure: Mutex::new(None),
            chunk_hashes: Mutex::new(HashMap::new()),
            open_files: Mutex::new(HashMap::new()),
            received: AtomicU64::new(0),
            offered_bytes: AtomicU64::new(0),
            entry_count: AtomicU64::new(0),
            progress,
            on_file,
            paused: AtomicBool::new(false),
            write_pool: WritePool::new(write_workers()),
        }
    }

    fn begin_attempt(&self) {
        self.entry_count.store(0, Ordering::Relaxed);
        self.offered_bytes.store(0, Ordering::Relaxed);
    }

    /// Forget every chunk recorded for a file whose data can no longer be
    /// trusted, so the sender replays it from the start.
    fn reset_journal_file(
        &self,
        file_id: u32,
        hashes: &mut [Option<[u8; 32]>],
        received: &mut u64,
    ) -> Result<(), (ErrorCode, String)> {
        self.journal.record(&JournalRecord::Reset { file_id })?;
        self.journal_state
            .lock()
            .expect("journal state lock")
            .chunks
            .remove(&file_id);
        hashes.fill(None);
        *received = 0;
        Ok(())
    }

    async fn apply_manifest_page(
        &self,
        page: ManifestPage,
        expected_files: &mut u64,
        expected_bytes: &mut u64,
    ) -> Result<(), (ErrorCode, String)> {
        if page.entries.len() > MAX_MANIFEST_PAGE {
            return Err((
                ErrorCode::LIMIT_EXCEEDED,
                format!("manifest page has {} entries", page.entries.len()),
            ));
        }
        let entries = self.entry_count.load(Ordering::Relaxed) as usize + page.entries.len();
        if entries as u64 > self.max_items {
            return Err((
                ErrorCode::LIMIT_EXCEEDED,
                format!("manifest exceeds {} entries", self.max_items),
            ));
        }

        for entry in page.entries {
            self.apply_manifest_entry(&entry, expected_files, expected_bytes)
                .await?;
            self.entry_count.fetch_add(1, Ordering::Relaxed);
        }
        self.known.send_modify(|generation| {
            *generation = generation.wrapping_add(1);
        });
        Ok(())
    }

    async fn apply_manifest_entry(
        &self,
        entry: &ManifestEntry,
        expected_files: &mut u64,
        expected_bytes: &mut u64,
    ) -> Result<(), (ErrorCode, String)> {
        if entry.file_id == 0 {
            return Err((ErrorCode::IO_ERROR, "manifest file_id 0".to_owned()));
        }
        if u64::from(entry.file_id) > self.max_items {
            return Err((
                ErrorCode::LIMIT_EXCEEDED,
                format!("manifest file_id {} is out of range", entry.file_id),
            ));
        }
        validate_rel_path(&entry.rel_path)
            .map_err(|error| (ErrorCode::PATH_INVALID, error.to_string()))?;
        let target = safe_join(&self.root, &entry.rel_path)
            .map_err(|error| (ErrorCode::PATH_INVALID, error.to_string()))?;

        // The same manifest is replayed after every reconnect. Validate the
        // repeat instead of rejecting it as a duplicate.
        if let Some(existing) = self
            .entries
            .read()
            .expect("manifest lock")
            .get(entry.file_id as usize)
            .and_then(Option::as_ref)
            .cloned()
        {
            if existing.rel_path != entry.rel_path
                || existing.kind != entry.kind
                || existing.size != entry.size
                || existing.chunk_size != entry.chunk_size
                || existing.batch_id != entry.batch_id
            {
                return Err((
                    ErrorCode::HASH_MISMATCH,
                    format!("manifest entry {} changed on resume", entry.file_id),
                ));
            }
            if entry.kind == ManifestEntryKind::File {
                *expected_files += 1;
                *expected_bytes = expected_bytes.saturating_add(entry.size);
            }
            return Ok(());
        }

        ensure_plain_parents(&self.root, &target, &self.checked_dirs)
            .map_err(|error| (ErrorCode::PATH_INVALID, error.to_string()))?;
        if !self.paths.lock().expect("path lock").insert(target.clone()) {
            return Err((
                ErrorCode::PATH_INVALID,
                format!("duplicate manifest path {}", entry.rel_path),
            ));
        }

        match entry.kind {
            ManifestEntryKind::Dir => {
                if entry.size != 0 || entry.chunk_size != 0 || entry.batch_id != 0 {
                    return Err((
                        ErrorCode::IO_ERROR,
                        format!("directory {} has file fields", entry.rel_path),
                    ));
                }
                let target = self.resolve_directory(target).await?;
                self.dirs
                    .lock()
                    .expect("dir lock")
                    .push((target, entry.mtime));
                self.insert_entry(Arc::new(FileMeta {
                    file_id: entry.file_id,
                    rel_path: entry.rel_path.clone(),
                    target: PathBuf::new(),
                    part: PathBuf::new(),
                    kind: ManifestEntryKind::Dir,
                    size: 0,
                    mtime: entry.mtime,
                    chunk_size: 0,
                    batch_id: 0,
                    skip: false,
                    received: AtomicU64::new(0),
                    digest: Mutex::new(None),
                    finalized: AtomicBool::new(true),
                }));
            }
            ManifestEntryKind::File => {
                self.validate_file_entry(entry)?;
                let offered = self
                    .offered_bytes
                    .fetch_add(entry.size, Ordering::Relaxed)
                    .saturating_add(entry.size);
                if offered > self.max_bytes {
                    return Err((
                        ErrorCode::LIMIT_EXCEEDED,
                        format!("session exceeds {} bytes", self.max_bytes),
                    ));
                }

                let stored = self
                    .journal_state
                    .lock()
                    .expect("journal state lock")
                    .targets
                    .get(&entry.file_id)
                    .cloned();
                let (target, skip) = if let Some(record) = stored {
                    if record.rel_path != entry.rel_path
                        || record.size != entry.size
                        || record.chunk_size != entry.chunk_size
                        || record.batch_id != entry.batch_id
                    {
                        return Err((
                            ErrorCode::HASH_MISMATCH,
                            format!("journal entry {} changed on resume", entry.file_id),
                        ));
                    }
                    let target = safe_join(&self.root, &record.rel_target)
                        .map_err(|error| (ErrorCode::PATH_INVALID, error.to_string()))?;
                    (target, record.skip)
                } else {
                    let (target, skip) = self.resolve_file(target)?;
                    let rel_target = relative_target(&self.root, &target)?;
                    self.journal.record(&JournalRecord::Target {
                        file_id: entry.file_id,
                        rel_path: entry.rel_path.clone(),
                        rel_target,
                        size: entry.size,
                        chunk_size: entry.chunk_size,
                        batch_id: entry.batch_id,
                        skip,
                    })?;
                    (target, skip)
                };

                let completed = self
                    .journal_state
                    .lock()
                    .expect("journal state lock")
                    .completed
                    .get(&entry.file_id)
                    .copied();
                let mut received = 0_u64;
                let mut resumed_complete = false;
                let mut digest = None;

                if let Some(done) = completed {
                    received = entry.size;
                    resumed_complete = true;
                    digest = Some(done);
                } else if entry.chunk_size > 0 {
                    let layout = ChunkLayout::new(entry.size, entry.chunk_size);
                    if layout.chunk_count() != entry.size.div_ceil(u64::from(entry.chunk_size)) {
                        return Err((ErrorCode::IO_ERROR, "invalid chunk layout".to_owned()));
                    }
                    let mut hashes = vec![None; layout.chunk_count() as usize];
                    let stored_chunks = self
                        .journal_state
                        .lock()
                        .expect("journal state lock")
                        .chunks
                        .get(&entry.file_id)
                        .cloned()
                        .unwrap_or_default();
                    for (index, hash) in stored_chunks {
                        if let Some(slot) = hashes.get_mut(index as usize) {
                            *slot = Some(hash);
                            received += layout
                                .range(u64::from(index))
                                .map_or(0, |(start, end)| end - start);
                        }
                    }
                    let part = part_path(&target);
                    if !skip && received > 0 {
                        if !part.exists() {
                            // The part file vanished (manual cleanup or crash).
                            // Do not trust the journal; start this file again.
                            self.reset_journal_file(entry.file_id, &mut hashes, &mut received)?;
                        } else {
                            // Trust but verify: re-read the last few chunks so a
                            // torn write cannot poison a resumed file.
                            let mut ranges = Vec::new();
                            for (index, hash) in hashes.iter().enumerate().rev() {
                                let Some(hash) = hash else { continue };
                                if let Some((start, end)) = layout.range(index as u64) {
                                    ranges.push((
                                        start,
                                        usize::try_from(end - start).unwrap_or(usize::MAX),
                                        *hash,
                                    ));
                                }
                                if ranges.len() >= 16 {
                                    break;
                                }
                            }
                            if !ranges.is_empty() {
                                let part = part.clone();
                                let ok = tokio::task::spawn_blocking(move || {
                                    verify_ranges(&part, &ranges)
                                })
                                .await
                                .unwrap_or(false);
                                if !ok {
                                    self.reset_journal_file(
                                        entry.file_id,
                                        &mut hashes,
                                        &mut received,
                                    )?;
                                }
                            }
                        }
                    }
                    self.chunk_hashes
                        .lock()
                        .expect("hash lock")
                        .insert(entry.file_id, hashes);
                }

                *expected_files += 1;
                *expected_bytes = expected_bytes.saturating_add(entry.size);
                {
                    let mut files = self.files.write().expect("file order lock");
                    files.push(entry.file_id);
                }
                self.insert_entry(Arc::new(FileMeta {
                    file_id: entry.file_id,
                    rel_path: entry.rel_path.clone(),
                    part: part_path(&target),
                    target,
                    kind: ManifestEntryKind::File,
                    size: entry.size,
                    mtime: entry.mtime,
                    chunk_size: entry.chunk_size,
                    batch_id: entry.batch_id,
                    skip,
                    received: AtomicU64::new(received),
                    digest: Mutex::new(digest),
                    finalized: AtomicBool::new(resumed_complete),
                }));
                emit_file(
                    &self.on_file,
                    entry.file_id,
                    &entry.rel_path,
                    entry.size,
                    if skip {
                        FileStatus::Skipped
                    } else if resumed_complete {
                        FileStatus::Completed
                    } else {
                        FileStatus::Pending
                    },
                );
            }
        }
        Ok(())
    }

    fn validate_file_entry(&self, entry: &ManifestEntry) -> Result<(), (ErrorCode, String)> {
        if entry.batch_id != 0 {
            if entry.size >= BATCH_THRESHOLD {
                return Err((
                    ErrorCode::LIMIT_EXCEEDED,
                    format!("batched file {} is too large", entry.rel_path),
                ));
            }
            if entry.chunk_size != 0 {
                return Err((
                    ErrorCode::IO_ERROR,
                    format!("batched file {} has a chunk size", entry.rel_path),
                ));
            }
            return Ok(());
        }
        if entry.size == 0 {
            if entry.chunk_size != 0 {
                return Err((
                    ErrorCode::IO_ERROR,
                    format!("empty file {} has a chunk size", entry.rel_path),
                ));
            }
            return Ok(());
        }
        if entry.chunk_size == 0 {
            return Err((
                ErrorCode::IO_ERROR,
                format!("file {} has no chunk size", entry.rel_path),
            ));
        }
        if entry.chunk_size as usize > sparkdrop_proto::MAX_PAYLOAD_LEN - HASH_LEN {
            return Err((
                ErrorCode::LIMIT_EXCEEDED,
                format!("file {} chunk size is too large", entry.rel_path),
            ));
        }
        Ok(())
    }

    async fn resolve_directory(&self, target: PathBuf) -> Result<PathBuf, (ErrorCode, String)> {
        match std::fs::symlink_metadata(&target) {
            Ok(metadata) if metadata.file_type().is_symlink() => match self.conflict {
                ConflictPolicy::Overwrite => {
                    tokio::fs::remove_file(&target)
                        .await
                        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
                }
                _ => {
                    return Err((
                        ErrorCode::PATH_INVALID,
                        format!("{} is a symlink", target.display()),
                    ));
                }
            },
            Ok(metadata) if metadata.is_dir() => return Ok(target),
            Ok(_) => match self.conflict {
                ConflictPolicy::Overwrite => {
                    tokio::fs::remove_file(&target)
                        .await
                        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
                }
                _ => {
                    return Err((
                        ErrorCode::PATH_INVALID,
                        format!("{} exists and is not a directory", target.display()),
                    ));
                }
            },
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err((ErrorCode::IO_ERROR, error.to_string())),
        }
        tokio::fs::create_dir_all(&target)
            .await
            .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        Ok(target)
    }

    fn resolve_file(&self, target: PathBuf) -> Result<(PathBuf, bool), (ErrorCode, String)> {
        if !target.exists() {
            return Ok((target, false));
        }
        match self.conflict {
            ConflictPolicy::Skip | ConflictPolicy::SkipIdentical => Ok((target, true)),
            ConflictPolicy::Overwrite => Ok((target, false)),
            ConflictPolicy::Ask | ConflictPolicy::Rename => {
                let unique = unique_target(&target);
                Ok((unique, false))
            }
        }
    }

    fn insert_entry(&self, meta: Arc<FileMeta>) {
        let id = meta.file_id as usize;
        let mut entries = self.entries.write().expect("manifest lock");
        if entries.len() <= id {
            entries.resize_with(id + 1, || None);
        }
        entries[id] = Some(meta);
    }

    async fn wait_file(&self, file_id: u32) -> Result<Arc<FileMeta>, (ErrorCode, String)> {
        let deadline = Instant::now() + MANIFEST_WAIT;
        loop {
            let mut changed = self.known.subscribe();
            if let Some(reason) = self.failure.lock().expect("failure lock").clone() {
                return Err((ErrorCode::IO_ERROR, reason));
            }
            {
                let entries = self.entries.read().expect("manifest lock");
                if let Some(Some(meta)) = entries.get(file_id as usize) {
                    if meta.kind == ManifestEntryKind::File {
                        return Ok(Arc::clone(meta));
                    }
                    return Err((
                        ErrorCode::IO_ERROR,
                        format!("file_id {file_id} is not a file"),
                    ));
                }
            }
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                return Err((
                    ErrorCode::IO_ERROR,
                    format!("manifest never described file_id {file_id}"),
                ));
            }
            timeout(remaining, changed.changed())
                .await
                .map_err(|_| (ErrorCode::TIMEOUT, format!("file_id {file_id} timed out")))?
                .map_err(|_| {
                    (
                        ErrorCode::IO_ERROR,
                        "manifest notification channel closed".to_owned(),
                    )
                })?;
        }
    }

    async fn finish_file(&self, done: &FileDone) -> Result<(), (ErrorCode, String)> {
        let meta = self.wait_file(done.file_id).await?;
        if meta.finalized.load(Ordering::Relaxed) {
            let digest = meta.digest.lock().expect("digest lock").ok_or_else(|| {
                (
                    ErrorCode::IO_ERROR,
                    format!("file {} has no digest", done.file_id),
                )
            })?;
            if digest != done.digest {
                return Err((
                    ErrorCode::HASH_MISMATCH,
                    format!("file {} digest mismatch", done.file_id),
                ));
            }
            return Ok(());
        }
        if meta.received.load(Ordering::Relaxed) != meta.size {
            return Err((
                ErrorCode::IO_ERROR,
                format!(
                    "file {} received {} of {} bytes",
                    done.file_id,
                    meta.received.load(Ordering::Relaxed),
                    meta.size
                ),
            ));
        }
        let digest = if meta.size == 0 {
            *blake3::hash(b"").as_bytes()
        } else if meta.batch_id != 0 {
            meta.digest.lock().expect("digest lock").ok_or_else(|| {
                (
                    ErrorCode::IO_ERROR,
                    format!("batch file {} has no digest", done.file_id),
                )
            })?
        } else {
            let hashes = self.chunk_hashes.lock().expect("hash lock");
            let hashes = hashes.get(&done.file_id).ok_or_else(|| {
                (
                    ErrorCode::IO_ERROR,
                    format!("file {} has no hash table", done.file_id),
                )
            })?;
            let mut ordered = Vec::with_capacity(hashes.len());
            for (index, hash) in hashes.iter().enumerate() {
                ordered.push(hash.ok_or_else(|| {
                    (
                        ErrorCode::IO_ERROR,
                        format!("file {} is missing chunk {index}", done.file_id),
                    )
                })?);
            }
            file_digest_from_chunk_hashes(ordered)
        };
        if digest != done.digest {
            return Err((
                ErrorCode::HASH_MISMATCH,
                format!(
                    "file {} digest mismatch: expected {}, got {}",
                    done.file_id,
                    hex_fingerprint(done.digest),
                    hex_fingerprint(digest)
                ),
            ));
        }
        *meta.digest.lock().expect("digest lock") = Some(digest);
        self.chunk_hashes
            .lock()
            .expect("hash lock")
            .remove(&done.file_id);
        self.close_file(done.file_id);
        // Rename (or discard) before recording completion: if the process dies
        // in between, resume replays the file instead of trusting a journal
        // entry whose target never reached its final name.
        self.finalize_file(&meta).await?;
        self.journal.record(&JournalRecord::FileComplete {
            file_id: done.file_id,
            digest,
        })?;
        self.journal_state
            .lock()
            .expect("journal state lock")
            .completed
            .insert(done.file_id, digest);
        meta.finalized.store(true, Ordering::Relaxed);
        emit_file(
            &self.on_file,
            meta.file_id,
            &meta.rel_path,
            meta.size,
            if meta.skip {
                FileStatus::Skipped
            } else {
                FileStatus::Completed
            },
        );
        Ok(())
    }

    async fn finalize_file(&self, meta: &Arc<FileMeta>) -> Result<(), (ErrorCode, String)> {
        if meta.skip {
            let part = meta.part.clone();
            if part.exists() {
                tokio::fs::remove_file(&part)
                    .await
                    .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
            }
            return Ok(());
        }
        if let Some(parent) = meta.target.parent() {
            tokio::fs::create_dir_all(parent)
                .await
                .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        }
        if meta.size == 0 {
            if meta.target.exists() {
                remove_existing_file(&meta.target).await?;
            }
            tokio::fs::write(&meta.target, b"")
                .await
                .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        } else {
            if meta.size >= sparkdrop_engine::LARGE_FILE_THRESHOLD {
                let part = meta.part.clone();
                tokio::task::spawn_blocking(move || sync_file(&part))
                    .await
                    .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?
                    .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
            }
            if meta.target.exists() {
                remove_existing_file(&meta.target).await?;
            }
            tokio::fs::rename(&meta.part, &meta.target)
                .await
                .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        }
        if meta.mtime > 0 {
            let target = meta.target.clone();
            let mtime = meta.mtime;
            tokio::task::spawn_blocking(move || set_mtime(&target, mtime))
                .await
                .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?
                .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        }
        Ok(())
    }

    async fn file_for(
        &self,
        meta: &Arc<FileMeta>,
    ) -> Result<Arc<std::fs::File>, (ErrorCode, String)> {
        if let Some(file) = self
            .open_files
            .lock()
            .expect("open files lock")
            .get(&meta.file_id)
            .cloned()
        {
            return Ok(file);
        }
        let meta = Arc::clone(meta);
        let part_meta = Arc::clone(&meta);
        let parent = meta.part.parent().map(Path::to_path_buf);
        let size = meta.size;
        let file = tokio::task::spawn_blocking(move || {
            if let Some(parent) = parent {
                ensure_space(&parent, size)?;
            }
            create_part(&part_meta)
        })
        .await
        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?
        .map_err(|error| (ErrorCode::DISK_FULL, error.to_string()))?;
        let file = Arc::new(file);
        let mut open = self.open_files.lock().expect("open files lock");
        if let Some(existing) = open.get(&meta.file_id) {
            return Ok(Arc::clone(existing));
        }
        open.insert(meta.file_id, Arc::clone(&file));
        Ok(file)
    }

    fn close_file(&self, file_id: u32) {
        self.open_files
            .lock()
            .expect("open files lock")
            .remove(&file_id);
    }

    async fn write_at(
        &self,
        meta: &Arc<FileMeta>,
        offset: u64,
        data: Vec<u8>,
    ) -> Result<(), (ErrorCode, String)> {
        let file = self.file_for(meta).await?;
        tokio::task::spawn_blocking(move || write_all_at(&file, &data, offset))
            .await
            .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?
            .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))
    }

    fn resume_pages(&self) -> Vec<ResumeStatePage> {
        let files = self.files.read().expect("file order lock").clone();
        let entries = self.entries.read().expect("manifest lock");
        let mut pages = Vec::new();
        let mut current = Vec::new();
        for file_id in files {
            let Some(meta) = entries.get(file_id as usize).and_then(Option::as_ref) else {
                continue;
            };
            let (completed, digest, chunks, hashes) = if meta.finalized.load(Ordering::Relaxed) {
                (
                    true,
                    *meta.digest.lock().expect("digest lock"),
                    Vec::new(),
                    Vec::new(),
                )
            } else if meta.chunk_size > 0 {
                let tables = self.chunk_hashes.lock().expect("hash lock");
                let table = tables.get(&file_id).cloned().unwrap_or_default();
                let mut bitmap = vec![0_u8; table.len().div_ceil(8)];
                let mut full = Vec::with_capacity(table.len());
                for (index, hash) in table.iter().enumerate() {
                    if let Some(hash) = hash {
                        bitmap[index / 8] |= 1 << (index % 8);
                        full.push(*hash);
                    } else {
                        full.push([0_u8; 32]);
                    }
                }
                (false, None, bitmap, full)
            } else {
                (false, None, Vec::new(), Vec::new())
            };
            current.push(ResumeEntry {
                file_id,
                completed,
                digest,
                chunks,
                hashes,
            });
            if current.len() >= MAX_RESUME_PAGE {
                pages.push(ResumeStatePage {
                    session_id: self.session_id,
                    entries: std::mem::take(&mut current),
                    last: false,
                });
            }
        }
        if !current.is_empty() || pages.is_empty() {
            pages.push(ResumeStatePage {
                session_id: self.session_id,
                entries: current,
                last: true,
            });
        } else if let Some(last) = pages.last_mut() {
            last.last = true;
        }
        pages
    }

    async fn finish_session(&self) -> Result<SessionSummary, NetError> {
        let dirs: Vec<(PathBuf, i64)> = {
            let mut dirs = self.dirs.lock().expect("dir lock");
            dirs.reverse();
            std::mem::take(&mut *dirs)
        };
        if !dirs.is_empty() {
            tokio::task::spawn_blocking(move || {
                for (path, mtime) in dirs {
                    if mtime > 0 {
                        let _ = set_mtime(&path, mtime);
                    }
                }
            })
            .await
            .map_err(|error| NetError::Protocol(format!("directory mtime task failed: {error}")))?;
        }

        let files = self.files.read().expect("file order lock").clone();
        let entries = self.entries.read().expect("manifest lock");
        let mut digests = Vec::with_capacity(files.len());
        let mut received_files = 0_u64;
        let mut received_bytes = 0_u64;
        let mut skipped_files = 0_u64;
        let mut skipped_bytes = 0_u64;
        for file_id in files {
            let meta = entries
                .get(file_id as usize)
                .and_then(Option::as_ref)
                .ok_or_else(|| NetError::Protocol(format!("manifest lost file {file_id}")))?;
            if !meta.finalized.load(Ordering::Relaxed) {
                return Err(NetError::Protocol(format!(
                    "file {file_id} was never finalized"
                )));
            }
            let digest = meta.digest.lock().expect("digest lock").unwrap_or_else(|| {
                if meta.size == 0 {
                    *blake3::hash(b"").as_bytes()
                } else {
                    [0_u8; 32]
                }
            });
            digests.push(digest);
            if meta.skip {
                skipped_files += 1;
                skipped_bytes += meta.size;
            } else {
                received_files += 1;
                received_bytes += meta.size;
            }
        }
        Ok(SessionSummary {
            received_files,
            received_bytes,
            skipped_files,
            skipped_bytes,
            digest: file_digest_from_chunk_hashes(digests),
        })
    }
}

fn relative_target(root: &Path, target: &Path) -> Result<String, (ErrorCode, String)> {
    let relative = target
        .strip_prefix(root)
        .map_err(|_| (ErrorCode::PATH_INVALID, "target outside root".to_owned()))?;
    Ok(relative.to_string_lossy().replace('\\', "/"))
}

async fn remove_existing_file(path: &Path) -> Result<(), (ErrorCode, String)> {
    let metadata = std::fs::symlink_metadata(path)
        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
    if metadata.is_dir() && !metadata.file_type().is_symlink() {
        return Err((
            ErrorCode::PATH_INVALID,
            format!("{} is a directory", path.display()),
        ));
    }
    tokio::fs::remove_file(path)
        .await
        .map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))
}

async fn serve_data_connection(
    tcp: TcpStream,
    acceptor: TlsAcceptor,
    token: [u8; 32],
    expected_peer: [u8; 32],
    state: Arc<ReceiveState>,
) -> Result<(), NetError> {
    let mut tls = timeout(DATA_HELLO_TIMEOUT, acceptor.accept(tcp))
        .await
        .map_err(|_| NetError::Protocol("data TLS handshake timed out".into()))?
        .map_err(NetError::Io)?;
    tls.get_ref().0.set_nodelay(true).map_err(NetError::Io)?;

    let actual = peer_fingerprint(tls.get_ref().1.peer_certificates())?;
    if actual != expected_peer {
        let message = "data connection used a different certificate".to_owned();
        let _ = write_control(
            &mut tls,
            &ControlMessage::Error {
                code: ErrorCode::AUTH_FAILED,
                message: message.clone(),
            },
        )
        .await;
        return Err(NetError::Protocol(message));
    }

    let hello = timeout(DATA_HELLO_TIMEOUT, read_control(&mut tls))
        .await
        .map_err(|_| NetError::Protocol("data connection sent no DATA_HELLO".into()))??;
    match hello {
        ControlMessage::DataHello { session_token } if session_token == token => {
            write_control(&mut tls, &ControlMessage::DataReady).await?;
        }
        other => {
            let message = format!("invalid DATA_HELLO: {other:?}");
            let _ = write_control(
                &mut tls,
                &ControlMessage::Error {
                    code: ErrorCode::AUTH_FAILED,
                    message: message.clone(),
                },
            )
            .await;
            return Err(NetError::Protocol(message));
        }
    }

    serve_data_frames(tls, state).await
}

async fn serve_data_frames(
    tls: server::TlsStream<TcpStream>,
    state: Arc<ReceiveState>,
) -> Result<(), NetError> {
    let (mut reader, mut writer) = tokio::io::split(tls);
    let (frame_tx, mut frame_rx) = mpsc::channel::<Frame>(4);
    let reader_task = tokio::spawn(async move {
        while let Ok(frame) = read_frame(&mut reader).await {
            if frame_tx.send(frame).await.is_err() {
                break;
            }
        }
    });

    let mut pending: Vec<ChunkAckEntry> = Vec::with_capacity(ACK_BATCH);
    let mut ticker = tokio::time::interval(ACK_INTERVAL);
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

    let result = loop {
        tokio::select! {
            maybe = frame_rx.recv() => {
                match maybe {
                    Some(frame) => {
                        match frame.header.frame_type {
                            FrameType::Chunk => {
                                let ack = process_chunk(frame, &state).await?;
                                pending.push(ack);
                            }
                            FrameType::Batch => {
                                let mut acks = process_batch(frame, &state).await?;
                                pending.append(&mut acks);
                            }
                            other => {
                                break Err(NetError::Protocol(format!(
                                    "unexpected {other:?} frame on a data connection"
                                )));
                            }
                        }
                        if pending.len() >= ACK_BATCH {
                            flush_acks(&mut writer, &mut pending).await?;
                        }
                    }
                    None => break Ok(()),
                }
            }
            _ = ticker.tick() => {
                if !pending.is_empty() {
                    flush_acks(&mut writer, &mut pending).await?;
                }
            }
        }
    };

    let _ = flush_acks(&mut writer, &mut pending).await;
    reader_task.abort();
    result
}

fn manifest_error((code, message): (ErrorCode, String)) -> NetError {
    NetError::Protocol(format!("{code}: {message}"))
}

async fn process_chunk(frame: Frame, state: &Arc<ReceiveState>) -> Result<ChunkAckEntry, NetError> {
    if frame.payload.len() < HASH_LEN {
        return Err(NetError::Protocol("chunk shorter than its hash".into()));
    }
    let split = frame.payload.len() - HASH_LEN;
    let (data, hash) = frame.payload.split_at(split);
    let meta = state
        .wait_file(frame.header.file_id)
        .await
        .map_err(manifest_error)?;
    if meta.batch_id != 0 {
        return Err(NetError::Protocol(format!(
            "file {} belongs to a batch but arrived as CHUNK",
            meta.file_id
        )));
    }
    let layout = ChunkLayout::new(meta.size, meta.chunk_size);
    let offset = frame.header.offset;
    let index = layout
        .index_of(offset)
        .ok_or_else(|| NetError::Protocol(format!("chunk at invalid offset {offset}")))?;
    let (start, end) = layout
        .range(index)
        .ok_or_else(|| NetError::Protocol(format!("chunk {index} is outside the layout")))?;
    if start != offset || (end - start) as usize != data.len() {
        return Err(NetError::Protocol(format!(
            "chunk at {offset} has {} bytes, expected {}",
            data.len(),
            end - start
        )));
    }
    let expected = chunk_hash(data);
    if hash != expected {
        return Err(NetError::Protocol(format!(
            "chunk hash mismatch at offset {offset}"
        )));
    }

    {
        let tables = state.chunk_hashes.lock().expect("hash lock");
        let hashes = tables.get(&meta.file_id).ok_or_else(|| {
            NetError::Protocol(format!("file {} has no hash table", meta.file_id))
        })?;
        if hashes[index as usize].is_some() {
            return Err(NetError::Protocol(format!(
                "duplicate chunk at offset {offset}"
            )));
        }
    }

    if !meta.skip {
        // The frame payload already owns the chunk bytes; drop the trailing
        // hash instead of allocating and copying the whole chunk again.
        let mut payload = frame.payload;
        payload.truncate(split);
        state
            .write_at(&meta, offset, payload)
            .await
            .map_err(manifest_error)?;
    }
    {
        let mut tables = state.chunk_hashes.lock().expect("hash lock");
        let hashes = tables.get_mut(&meta.file_id).ok_or_else(|| {
            NetError::Protocol(format!("file {} has no hash table", meta.file_id))
        })?;
        hashes[index as usize] = Some(expected);
    }
    state
        .journal
        .record(&JournalRecord::Chunk {
            file_id: meta.file_id,
            index: u32::try_from(index)
                .map_err(|_| NetError::Protocol("chunk index overflow".into()))?,
            hash: expected,
        })
        .map_err(manifest_error)?;
    let len = (end - start) as u32;
    let received = meta.received.fetch_add(u64::from(len), Ordering::Relaxed) + u64::from(len);
    state.received.fetch_add(u64::from(len), Ordering::Relaxed);
    if let Some(progress) = &state.progress {
        progress.fetch_add(u64::from(len), Ordering::Relaxed);
    }
    if received == meta.size {
        state.close_file(meta.file_id);
    }
    Ok(ChunkAckEntry {
        file_id: meta.file_id,
        offset,
        len,
    })
}

async fn process_batch(
    frame: Frame,
    state: &Arc<ReceiveState>,
) -> Result<Vec<ChunkAckEntry>, NetError> {
    let batch_id = frame.header.file_id;
    let (entries, data) = decode_batch(&frame.payload)
        .map_err(|error| NetError::Protocol(format!("invalid batch: {error}")))?;
    if entries.is_empty() {
        return Err(NetError::Protocol("empty batch".into()));
    }
    let data_start = frame.payload.len() - data.len();
    let mut seen = HashSet::with_capacity(entries.len());
    let mut acks = Vec::with_capacity(entries.len());
    let mut metas = Vec::with_capacity(entries.len());
    let mut writes = Vec::with_capacity(entries.len());
    let mut offset = 0_usize;
    for entry in entries {
        if !seen.insert(entry.file_id) {
            return Err(NetError::Protocol(format!(
                "duplicate file {} in batch",
                entry.file_id
            )));
        }
        let start = data_start + offset;
        offset = offset
            .checked_add(entry.len as usize)
            .ok_or_else(|| NetError::Protocol("batch offset overflow".into()))?;
        let end = data_start + offset;
        let bytes = frame
            .payload
            .get(start..end)
            .ok_or_else(|| NetError::Protocol("batch data is truncated".into()))?;
        let meta = state
            .wait_file(entry.file_id)
            .await
            .map_err(manifest_error)?;
        if meta.batch_id == 0 || meta.batch_id != batch_id {
            return Err(NetError::Protocol(format!(
                "file {} is not part of batch {batch_id}",
                meta.file_id
            )));
        }
        if meta.size != u64::from(entry.len) {
            return Err(NetError::Protocol(format!(
                "batch file {} has {} bytes, manifest says {}",
                meta.file_id, entry.len, meta.size
            )));
        }
        let expected = if bytes.is_empty() {
            *blake3::hash(b"").as_bytes()
        } else {
            chunk_hash(bytes)
        };
        if expected != entry.hash {
            return Err(NetError::Protocol(format!(
                "batch file {} hash mismatch",
                meta.file_id
            )));
        }
        {
            let mut digest = meta.digest.lock().expect("digest lock");
            if digest.is_some() {
                return Err(NetError::Protocol(format!(
                    "duplicate batch file {}",
                    meta.file_id
                )));
            }
            *digest = Some(if bytes.is_empty() {
                expected
            } else {
                file_digest_from_chunk_hashes([expected])
            });
        }
        if !meta.skip {
            writes.push(BatchWrite {
                meta: Arc::clone(&meta),
                start,
                end,
            });
        }
        meta.received.store(u64::from(entry.len), Ordering::Relaxed);
        state
            .received
            .fetch_add(u64::from(entry.len), Ordering::Relaxed);
        if let Some(progress) = &state.progress {
            progress.fetch_add(u64::from(entry.len), Ordering::Relaxed);
        }
        acks.push(ChunkAckEntry {
            file_id: meta.file_id,
            offset: 0,
            len: entry.len,
        });
        metas.push(meta);
    }
    if !writes.is_empty() {
        let (done, completion) = tokio::sync::oneshot::channel();
        state
            .write_pool
            .submit(WriteJob {
                payload: frame.payload,
                writes,
                done,
            })
            .map_err(|error| NetError::Protocol(format!("batch write failed: {error}")))?;
        completion
            .await
            .map_err(|_| NetError::Protocol("batch write task dropped".into()))?
            .map_err(|error| NetError::Protocol(format!("batch write failed: {error}")))?;
    }
    let mut records = Vec::with_capacity(metas.len());
    let mut completed = Vec::with_capacity(metas.len());
    for meta in &metas {
        let digest = meta
            .digest
            .lock()
            .expect("digest lock")
            .ok_or_else(|| NetError::Protocol("batch file lost its digest".into()))?;
        records.push(JournalRecord::FileComplete {
            file_id: meta.file_id,
            digest,
        });
        completed.push((meta.file_id, digest));
    }
    state
        .journal
        .record_many(&records)
        .map_err(manifest_error)?;
    {
        let mut journal_state = state.journal_state.lock().expect("journal state lock");
        for (file_id, digest) in completed {
            journal_state.completed.insert(file_id, digest);
        }
    }
    for meta in metas {
        meta.finalized.store(true, Ordering::Relaxed);
        // Skipped files were already reported when the manifest was applied.
        if !meta.skip {
            emit_file(
                &state.on_file,
                meta.file_id,
                &meta.rel_path,
                meta.size,
                FileStatus::Completed,
            );
        }
    }
    Ok(acks)
}

/// One file to write after a batch has been verified.
struct BatchWrite {
    meta: Arc<FileMeta>,
    start: usize,
    end: usize,
}

/// Write and finalize a whole batch. Small files skip the per-file fsync so a
/// directory of tiny files is not limited by flush latency. The caller runs
/// this on a worker of [`WritePool`], so the loop itself is sequential.
fn finalize_batch(payload: &[u8], writes: &[BatchWrite]) -> std::io::Result<()> {
    // A batch of 4 KiB files usually shares one parent. Creating it once per
    // batch instead of once per file removes thousands of CreateDirectory
    // calls from a small-file transfer.
    let mut parents: HashSet<&Path> = HashSet::new();
    let mut total = 0_u64;
    for write in writes {
        if let Some(parent) = write.meta.target.parent() {
            if parents.insert(parent) {
                std::fs::create_dir_all(parent)?;
            }
        }
        total += (write.end - write.start) as u64;
    }
    if let Some(first) = writes.first() {
        if let Some(parent) = first.meta.target.parent() {
            ensure_space(parent, total)?;
        }
    }
    for write in writes {
        write_batch_file(payload, write)?;
    }
    Ok(())
}

fn write_workers() -> usize {
    std::thread::available_parallelism()
        .map_or(4, std::num::NonZeroUsize::get)
        .clamp(1, 8)
}

fn write_batch_file(payload: &[u8], write: &BatchWrite) -> std::io::Result<()> {
    let meta = &write.meta;
    let result = (|| {
        let mut file = std::fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&meta.target)?;
        std::io::Write::write_all(&mut file, &payload[write.start..write.end])?;
        if meta.mtime > 0 {
            let modified =
                std::time::UNIX_EPOCH + std::time::Duration::from_secs(meta.mtime as u64);
            file.set_times(std::fs::FileTimes::new().set_modified(modified))?;
        }
        Ok(())
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&meta.target);
    }
    result
}

async fn flush_acks<W>(writer: &mut W, pending: &mut Vec<ChunkAckEntry>) -> Result<(), NetError>
where
    W: AsyncWrite + Unpin,
{
    if pending.is_empty() {
        return Ok(());
    }
    let acks = std::mem::take(pending);
    write_control(writer, &ControlMessage::ChunkAck { acks }).await
}

fn validate_offer(offer: &Offer, options: &ReceiveOptions) -> Result<(), (ErrorCode, String)> {
    if offer.estimated_bytes > options.max_bytes {
        return Err((
            ErrorCode::LIMIT_EXCEEDED,
            format!(
                "offer of {} bytes exceeds the {} byte limit",
                offer.estimated_bytes, options.max_bytes
            ),
        ));
    }
    if offer.estimated_items > options.max_items {
        return Err((
            ErrorCode::LIMIT_EXCEEDED,
            format!(
                "offer of {} items exceeds the {} item limit",
                offer.estimated_items, options.max_items
            ),
        ));
    }
    Ok(())
}

fn chunk_size_for(
    size: u64,
    override_size: Option<usize>,
    class: sparkdrop_engine::DeviceClass,
) -> Result<u32, NetError> {
    let chunk = if let Some(value) = override_size {
        u32::try_from(value)
            .map_err(|_| NetError::Protocol("chunk size does not fit in 32 bits".into()))?
    } else {
        let auto = sparkdrop_engine::chunk_size_for(size, class);
        if auto == 0 {
            0
        } else {
            // Keep the per-connection window bounded: a medium file may use a
            // single chunk, but never one larger than the platform chunk size.
            auto.min(platform_chunk(class)).min(size as u32)
        }
    };
    if chunk == 0 {
        return Ok(0);
    }
    if chunk as usize > sparkdrop_proto::MAX_PAYLOAD_LEN - HASH_LEN {
        return Err(NetError::Protocol(format!(
            "chunk size {chunk} exceeds the frame limit"
        )));
    }
    Ok(chunk)
}

const fn platform_chunk(class: sparkdrop_engine::DeviceClass) -> u32 {
    match class {
        sparkdrop_engine::DeviceClass::Desktop => sparkdrop_engine::DESKTOP_CHUNK,
        sparkdrop_engine::DeviceClass::Mobile => sparkdrop_engine::MOBILE_CHUNK,
    }
}

fn current_class() -> sparkdrop_engine::DeviceClass {
    if cfg!(any(target_os = "android", target_os = "ios")) {
        sparkdrop_engine::DeviceClass::Mobile
    } else {
        sparkdrop_engine::DeviceClass::Desktop
    }
}

const fn max_streams(class: sparkdrop_engine::DeviceClass) -> usize {
    match class {
        sparkdrop_engine::DeviceClass::Desktop => MAX_STREAMS_DESKTOP,
        sparkdrop_engine::DeviceClass::Mobile => MAX_STREAMS_MOBILE,
    }
}

fn hello(identity: &Identity, name: &str) -> Hello {
    Hello {
        version: PROTOCOL_VERSION,
        min_supported: PROTOCOL_VERSION,
        capabilities: CAPABILITIES,
        platform: current_platform(),
        name: name.to_owned(),
        fingerprint: identity.fingerprint(),
        device_id: identity.device_id(),
    }
}

pub(crate) fn hello_for(identity: &Identity, name: &str) -> Hello {
    hello(identity, name)
}

fn current_platform() -> Platform {
    if cfg!(target_os = "windows") {
        Platform::Windows
    } else if cfg!(target_os = "macos") {
        Platform::Macos
    } else if cfg!(target_os = "android") {
        Platform::Android
    } else if cfg!(target_os = "ios") {
        Platform::Ios
    } else {
        Platform::Unknown
    }
}

pub(crate) fn check_version(hello: &Hello) -> Result<(), NetError> {
    if hello.min_supported > PROTOCOL_VERSION || hello.version < PROTOCOL_VERSION {
        return Err(NetError::Protocol(format!(
            "incompatible protocol: peer supports {}..={}, we speak {PROTOCOL_VERSION}",
            hello.min_supported, hello.version
        )));
    }
    Ok(())
}

async fn reject<W>(writer: &mut W, code: ErrorCode, message: &str) -> Result<(), NetError>
where
    W: AsyncWrite + Unpin,
{
    write_control(
        writer,
        &ControlMessage::Reject {
            code,
            message: message.to_owned(),
        },
    )
    .await
}

/// Reject an offer and wait for the peer to close. Closing while the peer is
/// still writing turns the connection into a reset, which can discard the
/// rejection frame before the sender reads it.
async fn reject_and_drain<W>(stream: &mut W, code: ErrorCode, message: &str) -> Result<(), NetError>
where
    W: AsyncRead + AsyncWrite + Unpin,
{
    reject(stream, code, message).await?;
    drain_control(stream).await;
    Ok(())
}

async fn drain_control<R>(reader: &mut R)
where
    R: AsyncRead + Unpin,
{
    let mut buffer = [0_u8; 4096];
    let _ = timeout(Duration::from_secs(2), async {
        loop {
            match reader.read(&mut buffer).await {
                Ok(0) | Err(_) => break,
                Ok(_) => {}
            }
        }
    })
    .await;
}

async fn wait_control_close(
    control_task: &mut tokio::task::JoinHandle<()>,
    message_rx: &mut mpsc::Receiver<ControlMessage>,
) {
    let _ = timeout(Duration::from_secs(2), async {
        loop {
            tokio::select! {
                _ = &mut *control_task => break,
                message = message_rx.recv() => {
                    if message.is_none() {
                        break;
                    }
                }
            }
        }
    })
    .await;
    control_task.abort();
}

pub(crate) fn peer_fingerprint(
    certificates: Option<&[rustls::pki_types::CertificateDer<'_>]>,
) -> Result<[u8; 32], NetError> {
    certificates
        .and_then(|certificates| certificates.first())
        .map(|certificate| fingerprint(certificate.as_ref()))
        .ok_or_else(|| NetError::Protocol("peer did not present a certificate".into()))
}

/// Resolve `host:port` the same way the CLI does.
pub fn parse_peer(input: &str) -> Result<PeerAddr, AddrError> {
    input.parse()
}

fn ensure_plain_parents(
    root: &Path,
    target: &Path,
    checked: &Mutex<HashSet<PathBuf>>,
) -> std::io::Result<()> {
    let relative = target
        .strip_prefix(root)
        .map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidInput, "outside root"))?;
    let mut current = root.to_path_buf();
    let mut components = relative.components().peekable();
    let mut checked = checked.lock().expect("checked dirs lock");
    while let Some(component) = components.next() {
        if components.peek().is_none() {
            break;
        }
        if let Component::Normal(part) = component {
            current.push(part);
            if checked.contains(&current) {
                continue;
            }
            match std::fs::symlink_metadata(&current) {
                Ok(metadata) if metadata.file_type().is_symlink() => {
                    return Err(std::io::Error::new(
                        std::io::ErrorKind::PermissionDenied,
                        format!("{} is a symlink", current.display()),
                    ));
                }
                Ok(metadata) if !metadata.is_dir() => {
                    return Err(std::io::Error::new(
                        std::io::ErrorKind::InvalidInput,
                        format!("{} is not a directory", current.display()),
                    ));
                }
                Ok(_) => {
                    checked.insert(current.clone());
                }
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
                Err(error) => return Err(error),
            }
        }
    }
    Ok(())
}

fn unique_target(target: &Path) -> PathBuf {
    let parent = target.parent().unwrap_or_else(|| Path::new("."));
    let file_name = target
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".to_owned());
    let (stem, extension) = match file_name.rfind('.') {
        Some(dot) if dot > 0 => (&file_name[..dot], &file_name[dot..]),
        _ => (file_name.as_str(), ""),
    };
    for index in 1_u32.. {
        let candidate = parent.join(format!("{stem} ({index}){extension}"));
        if !candidate.exists() {
            return candidate;
        }
    }
    unreachable!("u32 name space exhausted")
}

/// Re-hash selected ranges of a part file. Returns false on the first mismatch
/// or any read error, which makes the caller replay the whole file.
fn verify_ranges(part: &Path, ranges: &[(u64, usize, [u8; 32])]) -> bool {
    use std::io::{Read, Seek, SeekFrom};
    let mut file = match std::fs::File::open(part) {
        Ok(file) => file,
        Err(_) => return false,
    };
    let mut buffer = Vec::new();
    for (offset, len, expected) in ranges {
        if file.seek(SeekFrom::Start(*offset)).is_err() {
            return false;
        }
        buffer.resize(*len, 0);
        if file.read_exact(&mut buffer).is_err() {
            return false;
        }
        if *blake3::hash(&buffer).as_bytes() != *expected {
            return false;
        }
    }
    true
}

fn create_part(meta: &FileMeta) -> std::io::Result<std::fs::File> {
    if let Some(parent) = meta.part.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let file = match std::fs::OpenOptions::new()
        .create_new(true)
        .read(true)
        .write(true)
        .open(&meta.part)
    {
        Ok(file) => file,
        // Another data connection won the race; share the same part instead of
        // truncating it.
        Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {
            std::fs::OpenOptions::new()
                .read(true)
                .write(true)
                .open(&meta.part)?
        }
        Err(error) => return Err(error),
    };
    file.set_len(meta.size)?;
    Ok(file)
}

fn ensure_space(parent: &Path, needed: u64) -> std::io::Result<()> {
    let free = available_space(parent)?;
    if free < needed {
        return Err(std::io::Error::new(
            std::io::ErrorKind::StorageFull,
            format!("not enough free space for {needed} bytes"),
        ));
    }
    Ok(())
}

fn sync_file(path: &Path) -> std::io::Result<()> {
    let file = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)?;
    file.sync_all()
}

#[cfg(unix)]
fn write_all_at(file: &std::fs::File, data: &[u8], offset: u64) -> std::io::Result<()> {
    use std::os::unix::fs::FileExt;
    let mut written = 0;
    while written < data.len() {
        let count = file.write_at(&data[written..], offset + written as u64)?;
        if count == 0 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::WriteZero,
                "failed to write chunk",
            ));
        }
        written += count;
    }
    Ok(())
}

#[cfg(windows)]
fn write_all_at(file: &std::fs::File, data: &[u8], offset: u64) -> std::io::Result<()> {
    use std::os::windows::fs::FileExt;
    let mut written = 0;
    while written < data.len() {
        let count = file.seek_write(&data[written..], offset + written as u64)?;
        if count == 0 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::WriteZero,
                "failed to write chunk",
            ));
        }
        written += count;
    }
    Ok(())
}

#[cfg(not(any(unix, windows)))]
fn write_all_at(file: &std::fs::File, data: &[u8], offset: u64) -> std::io::Result<()> {
    use std::io::{Seek, SeekFrom, Write};
    let mut file = file;
    file.seek(SeekFrom::Start(offset))?;
    file.write_all(data)
}

#[cfg(test)]
mod relay_tests {
    use super::*;

    #[test]
    fn local_failures_are_relayed_to_the_sender() {
        let disk = NetError::Io(std::io::Error::other("disk gone"));
        assert_eq!(
            relay_error(&disk).map(|(code, _)| code),
            Some(ErrorCode::IO_ERROR)
        );
        let mismatch = NetError::DigestMismatch {
            expected: "aa".into(),
            got: "bb".into(),
        };
        assert_eq!(
            relay_error(&mismatch).map(|(code, _)| code),
            Some(ErrorCode::HASH_MISMATCH)
        );
    }

    #[test]
    fn connection_and_peer_errors_stay_silent() {
        // A reset must stay retryable, and an error that came from the peer must
        // not be echoed back to it.
        assert!(relay_error(&NetError::Disconnected("reset".into())).is_none());
        assert!(
            relay_error(&NetError::Peer {
                code: ErrorCode::CANCELLED,
                message: "sender cancelled".into(),
            })
            .is_none()
        );
        assert!(
            relay_error(&NetError::Rejected {
                code: ErrorCode::REJECTED,
                message: "declined".into(),
            })
            .is_none()
        );
        // A stray data socket from the previous attempt fails its handshake;
        // that must not turn into a session-wide error frame.
        assert!(relay_error(&NetError::Protocol("invalid DATA_HELLO".into())).is_none());
    }
}

#[cfg(test)]
mod inbound_limiter_tests {
    use super::*;
    use std::net::Ipv4Addr;

    fn addr(last: u8) -> IpAddr {
        IpAddr::V4(Ipv4Addr::new(192, 168, 1, last))
    }

    #[test]
    fn burst_then_refill() {
        let limiter = ConnectionLimiter::new();
        let start = Instant::now();
        let peer = addr(20);
        for index in 0..CONNECT_BURST {
            assert!(
                limiter.admit_at(peer, start + Duration::from_millis(u64::from(index))),
                "attempt {index} should fit in the burst"
            );
        }
        assert!(!limiter.admit_at(peer, start + Duration::from_millis(100)));
        assert!(limiter.admit_at(peer, start + CONNECT_INTERVAL + Duration::from_millis(200)));
    }

    #[test]
    fn addresses_do_not_share_buckets() {
        let limiter = ConnectionLimiter::new();
        let start = Instant::now();
        for _ in 0..CONNECT_BURST {
            assert!(limiter.admit_at(addr(21), start));
        }
        assert!(!limiter.admit_at(addr(21), start));
        assert!(limiter.admit_at(addr(22), start));
    }

    #[test]
    fn address_table_stays_bounded() {
        let limiter = ConnectionLimiter::new();
        let start = Instant::now();
        for index in 0..=LIMITER_SLOTS {
            assert!(limiter.admit_at(
                IpAddr::V4(Ipv4Addr::new(
                    10,
                    0,
                    (index / 256) as u8,
                    (index % 256) as u8
                )),
                start,
            ));
        }
        let tracked = limiter
            .buckets
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .len();
        assert!(tracked <= LIMITER_SLOTS, "tracked {tracked} addresses");
    }
}
