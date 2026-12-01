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
use meshgate_engine::{
    AdaptiveStreams, BATCH_THRESHOLD, ChunkLayout, HASH_LEN, InFlight, StreamDecision, chunk_hash,
    file_digest_from_chunk_hashes, part_path, safe_join, validate_rel_path,
};
use meshgate_proto::{
    Accept, BatchEntry, CAPABILITIES, ChunkAckEntry, ConflictPolicy, ControlMessage, ErrorCode,
    FileDone, Frame, FrameType, Hello, MAX_BATCH_BYTES, MAX_BATCH_FILES, MAX_MANIFEST_ITEMS,
    MAX_MANIFEST_PAGE, ManifestEntry, ManifestEntryKind, ManifestPage, Offer, PROTOCOL_VERSION,
    Platform, SessionDone, SessionResult, decode_batch, encode_batch,
};
use tokio::{
    fs::File,
    io::{AsyncRead, AsyncReadExt, AsyncSeekExt, AsyncWrite, SeekFrom},
    net::{TcpListener, TcpStream},
    sync::{Notify, mpsc, watch},
    task::JoinSet,
    time::timeout,
};
use tokio_rustls::{TlsAcceptor, TlsConnector, client};

use crate::{
    AddrError, NetError, PeerAddr,
    framed::{read_control, read_frame, write_control, write_frame},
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

const START_STREAMS: usize = 2;
/// Flush an ACK batch once this many chunks are pending, even if the 250 ms
/// timer has not fired yet. Two chunks keeps the sender's 2 × chunk window full.
const ACK_BATCH: usize = 2;
const ACK_INTERVAL: Duration = Duration::from_millis(250);
const DATA_HELLO_TIMEOUT: Duration = Duration::from_secs(10);
const ACK_TIMEOUT: Duration = Duration::from_secs(60);
const ADAPT_INTERVAL: Duration = Duration::from_secs(2);
/// How long a data frame may wait for its manifest entry before the receiver
/// gives up. Control and data connections are independent, so a batch can
/// arrive before the page that describes it.
const MANIFEST_WAIT: Duration = Duration::from_secs(60);
/// Keep this much space free on the destination volume after an offer.
const FREE_SPACE_RESERVE: u64 = 64 * 1024 * 1024;
/// Bound the sender's work queue so a huge scan cannot outrun the workers.
const WORK_QUEUE_LIMIT: usize = 4096;
/// Entries produced by one scan page.
const SCAN_PAGE: usize = 256;

/// Shared byte counter used by the CLI to render progress without the engine
/// knowing anything about the UI.
pub type Progress = Arc<AtomicU64>;

/// Callback invoked with the offer before a transfer is accepted.
pub type ConfirmFn = Box<dyn Fn(&Offer) -> bool + Send + Sync>;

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
}

impl fmt::Debug for SendOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SendOptions")
            .field("device_name", &self.device_name)
            .field("expected_fingerprint", &self.expected_fingerprint)
            .field("has_progress", &self.progress.is_some())
            .field("chunk_size", &self.chunk_size)
            .field("streams", &self.streams)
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
            confirm: Box::new(|_| true),
            progress: None,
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
    options: SendOptions,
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
    let estimated_bytes = if metadata.is_file() {
        metadata.len()
    } else {
        0
    };
    let estimated_items = u64::from(metadata.is_file());
    let scanning = metadata.is_dir();

    let config = identity.client_config(options.expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let mut control = connect_tls(&connector, addr).await?;
    let peer_fingerprint = peer_fingerprint(control.get_ref().1.peer_certificates())?;
    let started = Instant::now();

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

    write_control(
        &mut control,
        &ControlMessage::Offer(Offer {
            session_name: name,
            scanning,
            estimated_bytes,
            estimated_items,
        }),
    )
    .await?;
    let token = match read_control(&mut control).await? {
        ControlMessage::Accept(accept) => accept.session_token,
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

    let progress = options
        .progress
        .clone()
        .unwrap_or_else(|| Arc::new(AtomicU64::new(0)));
    let queue = Arc::new(WorkQueue::new());
    let digests = Arc::new(Mutex::new(Vec::<Option<[u8; 32]>>::new()));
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

    let max = max_streams(class);
    let initial = options.streams.unwrap_or(START_STREAMS).clamp(1, max);
    let fixed = options.streams.is_some();
    let worker = SenderWorker {
        addr: addr.clone(),
        identity: identity.clone(),
        expected: Some(options.expected_fingerprint.unwrap_or(peer_fingerprint)),
        token,
        queue: Arc::clone(&queue),
        control_tx: control_tx.clone(),
        digests: Arc::clone(&digests),
        progress: Arc::clone(&progress),
        override_chunk: options.chunk_size,
    };
    let mut pool = tokio::spawn(run_stream_pool(
        worker,
        initial,
        max,
        fixed,
        Arc::clone(&progress),
    ));
    let _tasks = AbortTasks(vec![
        writer_task.abort_handle(),
        reader_task.abort_handle(),
        pool.abort_handle(),
    ]);

    let mut chunk_files: Vec<Arc<ChunkFile>> = Vec::new();
    let mut file_order: Vec<u32> = Vec::new();
    let mut sent_files = 0_u64;
    let mut sent_bytes = 0_u64;
    let mut batch_id = 0_u32;
    let mut pending = PendingBatch::default();
    let mut entry_count = 0_u64;

    let mut scan = spawn_scan(input, class)?;
    loop {
        let next = tokio::select! {
            page = scan.recv() => page,
            result = &mut pool => {
                let streams = result
                    .map_err(|error| NetError::Protocol(format!("worker pool failed: {error}")))??;
                return finish_send(
                    control_tx,
                    event_rx,
                    writer_failure,
                    reader_task,
                    writer_task,
                    progress,
                    digest_from_digests(&digests, &file_order)?,
                    peer_fingerprint,
                    started,
                    sent_files,
                    sent_bytes,
                    streams,
                    0,
                    0,
                )
                .await;
            }
            event = event_rx.recv() => {
                handle_sender_control_event(event)?;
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
                    entry_count += 1;
                    check_manifest_count(entry_count)?;
                    entries.push(entry);
                }
                ScannedItem::File(entry, source) => {
                    entry_count += 1;
                    check_manifest_count(entry_count)?;
                    sent_files += 1;
                    sent_bytes = sent_bytes
                        .checked_add(source.size)
                        .ok_or_else(|| NetError::Protocol("session size overflow".into()))?;
                    file_order.push(source.file_id);
                    reserve_digest_slot(&digests, source.file_id);

                    let mut entry = entry;
                    if source.size < BATCH_THRESHOLD {
                        if pending.needs_new(source.size) {
                            flush_batch(&queue, &mut pending, &mut batch_id).await?;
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
                        let chunk_size = chunk_size_for(source.size, options.chunk_size, class)?;
                        let layout = ChunkLayout::new(source.size, chunk_size);
                        if layout.chunk_count() == 0 {
                            return Err(NetError::Protocol("non-empty file has no chunks".into()));
                        }
                        let file = Arc::new(ChunkFile::new(source.file_id, source.path, layout));
                        entry.batch_id = 0;
                        entry.chunk_size = layout.chunk_size();
                        chunk_files.push(Arc::clone(&file));
                        queue.push(WorkItem::Chunk(file)).await?;
                    }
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

    flush_batch(&queue, &mut pending, &mut batch_id).await?;
    queue.close();

    let mut streams = loop {
        tokio::select! {
            result = &mut pool => {
                break result
                    .map_err(|error| NetError::Protocol(format!("worker pool failed: {error}")))??;
            }
            event = event_rx.recv() => {
                handle_sender_control_event(event)?;
            }
        }
    };

    for file in &chunk_files {
        let digest = file.finish_digest()?;
        record_digest(&digests, file.file_id, digest);
    }
    for file in &chunk_files {
        let digest = digest_for(&digests, file.file_id)?;
        control_tx
            .send(ControlMessage::FileDone(FileDone {
                file_id: file.file_id,
                digest,
            }))
            .await
            .map_err(|_| NetError::Protocol("control writer stopped".into()))?;
    }

    let digest = digest_from_digests(&digests, &file_order)?;
    control_tx
        .send(ControlMessage::SessionDone(SessionDone {
            files: sent_files,
            bytes: sent_bytes,
            skipped_files: 0,
            skipped_bytes: 0,
        }))
        .await
        .map_err(|_| NetError::Protocol("control writer stopped".into()))?;

    let result = wait_session_result(&mut event_rx).await?;
    if result.files + result.skipped_files != sent_files {
        return Err(NetError::Protocol(format!(
            "receiver reported {} files and {} skipped, sent {sent_files}",
            result.files, result.skipped_files
        )));
    }
    if result.bytes + result.skipped_bytes != sent_bytes {
        return Err(NetError::Protocol(format!(
            "receiver reported {} bytes and {} skipped, sent {sent_bytes}",
            result.bytes, result.skipped_bytes
        )));
    }
    if result.digest != digest {
        return Err(NetError::DigestMismatch {
            expected: hex_fingerprint(digest),
            got: hex_fingerprint(result.digest),
        });
    }
    if sent_bytes == 0 {
        streams = 0;
    }

    reader_task.abort();
    writer_task.abort();
    Ok(SendReport {
        bytes: result.bytes,
        files: result.files,
        elapsed: started.elapsed(),
        digest,
        peer_fingerprint,
        streams,
        skipped_files: result.skipped_files,
        skipped_bytes: result.skipped_bytes,
    })
}

#[allow(clippy::too_many_arguments)]
async fn finish_send(
    control_tx: mpsc::Sender<ControlMessage>,
    mut event_rx: mpsc::Receiver<ControlMessage>,
    _writer_failure: Arc<Mutex<Option<String>>>,
    reader_task: tokio::task::JoinHandle<()>,
    writer_task: tokio::task::JoinHandle<()>,
    _progress: Progress,
    _digest: [u8; 32],
    _peer_fingerprint: [u8; 32],
    _started: Instant,
    _sent_files: u64,
    _sent_bytes: u64,
    streams: usize,
    _skipped_files: u64,
    _skipped_bytes: u64,
) -> Result<SendReport, NetError> {
    let _ = control_tx;
    let _ = &mut event_rx;
    reader_task.abort();
    writer_task.abort();
    Err(NetError::Protocol(format!(
        "worker pool stopped before the scan ended ({streams} streams)"
    )))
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
                return Err(NetError::Protocol(
                    "control connection closed before SESSION_RESULT".into(),
                ));
            }
        }
    }
}

fn handle_sender_control_event(event: Option<ControlMessage>) -> Result<(), NetError> {
    match event {
        Some(ControlMessage::Error { code, message }) => Err(NetError::Peer { code, message }),
        Some(ControlMessage::Cancel { reason }) => Err(NetError::Rejected {
            code: ErrorCode::CANCELLED,
            message: reason,
        }),
        Some(_) => Ok(()),
        None => Err(NetError::Protocol(
            "control connection closed before SESSION_DONE".into(),
        )),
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

fn check_manifest_count(count: u64) -> Result<(), NetError> {
    if count > DEFAULT_MAX_ITEMS {
        return Err(NetError::Protocol(format!(
            "manifest exceeds {DEFAULT_MAX_ITEMS} entries"
        )));
    }
    Ok(())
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
    class: meshgate_engine::DeviceClass,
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
    class: meshgate_engine::DeviceClass,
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
                meshgate_engine::chunk_size_for(metadata.len(), class)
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
                        meshgate_engine::chunk_size_for(size, class)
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

async fn flush_batch(
    queue: &Arc<WorkQueue>,
    pending: &mut PendingBatch,
    batch_id: &mut u32,
) -> Result<(), NetError> {
    if pending.is_empty() {
        return Ok(());
    }
    let work = BatchWork {
        id: pending.id,
        files: std::mem::take(&mut pending.files),
    };
    pending.id = 0;
    pending.bytes = 0;
    *batch_id = work.id;
    queue.push(WorkItem::Batch(Arc::new(work))).await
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
    identity: Identity,
    expected: Option<[u8; 32]>,
    token: [u8; 32],
    queue: Arc<WorkQueue>,
    control_tx: mpsc::Sender<ControlMessage>,
    digests: Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    progress: Progress,
    override_chunk: Option<usize>,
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

    let result = async {
        loop {
            if id >= target.load(Ordering::Relaxed) {
                break;
            }
            let Some(item) = worker.queue.pop().await? else {
                break;
            };
            match item {
                WorkItem::Chunk(file) => {
                    if send_chunk(&worker, &flow, &mut writer, &file).await? {
                        worker.queue.push(WorkItem::Chunk(file)).await?;
                    }
                }
                WorkItem::Batch(batch) => {
                    send_batch(&worker, &flow, &mut writer, &batch).await?;
                }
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
        .unwrap_or(u64::from(meshgate_engine::DESKTOP_CHUNK));
    configured
        .saturating_mul(2)
        .max((MAX_BATCH_BYTES as u64) * 2)
}

async fn send_chunk<W>(
    worker: &SenderWorker,
    flow: &Arc<Flow>,
    writer: &mut W,
    file: &Arc<ChunkFile>,
) -> Result<bool, NetError>
where
    W: AsyncWrite + Unpin,
{
    let index = file.next.fetch_add(1, Ordering::Relaxed);
    if index >= file.layout.chunk_count() {
        return Ok(false);
    }
    let (start, end) = file
        .layout
        .range(index)
        .ok_or_else(|| NetError::Protocol(format!("chunk {index} has no range")))?;
    let len = (end - start) as usize;
    flow.reserve(file.file_id, start, len as u32).await?;

    let mut handle = File::open(&file.path).await.map_err(NetError::Io)?;
    let mut buffer = vec![0_u8; len];
    handle
        .seek(SeekFrom::Start(start))
        .await
        .map_err(NetError::Io)?;
    handle.read_exact(&mut buffer).await.map_err(NetError::Io)?;
    let hash = chunk_hash(&buffer);
    {
        let mut hashes = file.hashes.lock().expect("hash table lock");
        hashes[index as usize] = Some(hash);
    }
    let mut payload = Vec::with_capacity(len + HASH_LEN);
    payload.extend_from_slice(&buffer);
    payload.extend_from_slice(&hash);
    let flags = if end == file.layout.file_size() {
        FLAG_LAST
    } else {
        0
    };
    let frame = Frame::new(FrameType::Chunk, flags, file.file_id, start, payload)?;
    write_frame(writer, &frame).await?;
    worker.progress.fetch_add(len as u64, Ordering::Relaxed);
    Ok(index + 1 < file.layout.chunk_count())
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
    let files = batch.files.clone();
    let (entries, data, digests) = tokio::task::spawn_blocking(move || read_batch_files(&files))
        .await
        .map_err(|error| NetError::Protocol(format!("batch read task failed: {error}")))??;
    for entry in &entries {
        flow.reserve(entry.file_id, 0, entry.len).await?;
    }
    let payload = encode_batch(&entries, &data)
        .map_err(|error| NetError::Protocol(format!("batch encode failed: {error}")))?;
    if payload.len() > meshgate_proto::MAX_PAYLOAD_LEN {
        return Err(NetError::Protocol("batch exceeds the frame limit".into()));
    }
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
    worker
        .progress
        .fetch_add(data.len() as u64, Ordering::Relaxed);
    Ok(())
}

/// File id, content hash and whether the file is empty.
type BatchDigest = (u32, [u8; 32], bool);

type BatchPayload = (Vec<BatchEntry>, Vec<u8>, Vec<BatchDigest>);

/// Read and hash every file in one batch on the blocking pool. Doing the whole
/// batch in a single task avoids one async file operation per small file.
fn read_batch_files(files: &[BatchFileSource]) -> Result<BatchPayload, NetError> {
    let mut entries = Vec::with_capacity(files.len());
    let mut data = Vec::with_capacity(files.iter().map(|file| file.size as usize).sum());
    let mut digests = Vec::with_capacity(files.len());
    for file in files {
        let bytes = std::fs::read(&file.path).map_err(NetError::Io)?;
        if bytes.len() as u64 != file.size {
            return Err(NetError::Protocol(format!(
                "{} changed size while scanning",
                file.path.display()
            )));
        }
        let hash = if bytes.is_empty() {
            *blake3::hash(b"").as_bytes()
        } else {
            chunk_hash(&bytes)
        };
        entries.push(BatchEntry {
            file_id: file.file_id,
            len: bytes.len() as u32,
            hash,
        });
        digests.push((file.file_id, hash, bytes.is_empty()));
        data.extend_from_slice(&bytes);
    }
    Ok((entries, data, digests))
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
    identity: &Identity,
    expected: Option<[u8; 32]>,
    token: [u8; 32],
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let config = identity.client_config(expected)?;
    let connector = TlsConnector::from(config);
    let mut tls = connect_tls(&connector, addr).await?;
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

async fn connect_tls(
    connector: &TlsConnector,
    addr: &PeerAddr,
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let server_name = SERVER_NAME
        .to_owned()
        .try_into()
        .map_err(|_| NetError::Protocol("invalid TLS server name".into()))?;
    let tcp = TcpStream::connect((addr.host.as_str(), addr.port))
        .await
        .map_err(NetError::Io)?;
    tcp.set_nodelay(true).map_err(NetError::Io)?;
    connector
        .connect(server_name, tcp)
        .await
        .map_err(NetError::Io)
}

/// Accept one control connection, receive a paged manifest, accept data
/// connections until the sender is done, and verify the result.
pub async fn receive_once(
    listener: TcpListener,
    identity: &Identity,
    options: ReceiveOptions,
) -> Result<ReceiveReport, NetError> {
    let (tcp, _peer_addr) = listener.accept().await.map_err(NetError::Io)?;
    tcp.set_nodelay(true).map_err(NetError::Io)?;

    let config = identity.server_config(options.expected_fingerprint)?;
    let acceptor = TlsAcceptor::from(config);
    let mut control = acceptor.accept(tcp).await.map_err(NetError::Io)?;
    let peer_fingerprint = peer_fingerprint(control.get_ref().1.peer_certificates())?;
    let started = Instant::now();

    match read_control(&mut control).await? {
        ControlMessage::Hello(hello) => {
            check_version(&hello)?;
            write_control(
                &mut control,
                &ControlMessage::HelloAck(hello_for(identity, &options.device_name)),
            )
            .await?;
        }
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!("expected HELLO, got {other:?}")));
        }
    }

    let offer = match read_control(&mut control).await? {
        ControlMessage::Offer(offer) => offer,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!("expected OFFER, got {other:?}")));
        }
    };
    if let Err((code, message)) = validate_offer(&offer, &options) {
        reject(&mut control, code, &message).await?;
        return Err(NetError::Protocol(message));
    }
    if !(options.confirm)(&offer) {
        let message = "receiver declined the offer".to_owned();
        reject(&mut control, ErrorCode::REJECTED, &message).await?;
        return Err(NetError::Rejected {
            code: ErrorCode::REJECTED,
            message,
        });
    }

    tokio::fs::create_dir_all(&options.out_dir)
        .await
        .map_err(NetError::Io)?;
    let root = tokio::fs::canonicalize(&options.out_dir)
        .await
        .map_err(NetError::Io)?;
    let free = available_space(&root).unwrap_or(u64::MAX);
    let free_limit = free.saturating_sub(FREE_SPACE_RESERVE);

    let mut token = [0_u8; 32];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut token)
        .map_err(|_| NetError::Protocol("secure random source failed".into()))?;
    write_control(
        &mut control,
        &ControlMessage::Accept(Accept {
            session_token: token,
            conflict_policy: options.conflict,
        }),
    )
    .await?;

    let state = Arc::new(ReceiveState::new(
        root.clone(),
        options.conflict,
        options.max_bytes.min(free_limit),
        options.max_items,
        options.progress.clone(),
    ));
    let (mut control_reader, mut control_writer) = tokio::io::split(control);
    let (message_tx, mut message_rx) = mpsc::channel(64);
    let control_task = tokio::spawn(async move {
        while let Ok(message) = read_control(&mut control_reader).await {
            if message_tx.send(message).await.is_err() {
                break;
            }
        }
    });

    let data_config = identity.server_config(Some(peer_fingerprint))?;
    let data_acceptor = TlsAcceptor::from(data_config);
    let mut data_tasks = JoinSet::new();
    let mut session_done: Option<SessionDone> = None;
    let mut expected_files = 0_u64;
    let mut expected_bytes = 0_u64;

    let loop_result: Result<(), NetError> = 'session: loop {
        tokio::select! {
            accepted = listener.accept() => {
                let (tcp, _) = accepted.map_err(NetError::Io)?;
                tcp.set_nodelay(true).map_err(NetError::Io)?;
                let acceptor = data_acceptor.clone();
                let state = Arc::clone(&state);
                data_tasks.spawn(async move {
                    serve_data_connection(tcp, acceptor, token, peer_fingerprint, state).await
                });
            }
            joined = data_tasks.join_next(), if !data_tasks.is_empty() => {
                match joined {
                    Some(Ok(Ok(()))) => {}
                    Some(Ok(Err(error))) => break Err(error),
                    Some(Err(error)) => {
                        break Err(NetError::Protocol(format!("data task failed: {error}")));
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
                                break Err(NetError::Protocol(message));
                            }
                        }
                    }
                    Some(ControlMessage::FileDone(done)) => {
                        if let Err((code, message)) = state.finish_file(&done).await {
                            let _ = write_control(
                                &mut control_writer,
                                &ControlMessage::Error { code, message: message.clone() },
                            ).await;
                            break Err(NetError::Protocol(message));
                        }
                    }
                    Some(ControlMessage::FilesDone { files }) => {
                        for done in files {
                            if let Err((code, message)) = state.finish_file(&done).await {
                                let _ = write_control(
                                    &mut control_writer,
                                    &ControlMessage::Error { code, message: message.clone() },
                                ).await;
                                break 'session Err(NetError::Protocol(message));
                            }
                        }
                    }
                    Some(ControlMessage::SessionDone(done)) => {
                        session_done = Some(done);
                        break Ok(());
                    }
                    Some(ControlMessage::Ping { nonce }) => {
                        write_control(&mut control_writer, &ControlMessage::Pong { nonce }).await?;
                    }
                    Some(ControlMessage::Error { code, message }) => {
                        break Err(NetError::Peer { code, message });
                    }
                    Some(ControlMessage::Cancel { reason }) => {
                        break Err(NetError::Rejected { code: ErrorCode::CANCELLED, message: reason });
                    }
                    Some(_) => {}
                    None => {
                        break Err(NetError::Protocol(
                            "control connection closed before SESSION_DONE".into(),
                        ));
                    }
                }
            }
        }
    };

    while let Some(joined) = data_tasks.join_next().await {
        match joined {
            Ok(Ok(())) => {}
            Ok(Err(error)) => {
                control_task.abort();
                return Err(error);
            }
            Err(error) => {
                control_task.abort();
                return Err(NetError::Protocol(format!("data task failed: {error}")));
            }
        }
    }
    control_task.abort();
    loop_result?;

    let done = session_done.ok_or_else(|| NetError::Protocol("missing SESSION_DONE".into()))?;
    if done.files != expected_files || done.bytes != expected_bytes {
        return Err(NetError::Protocol(format!(
            "sender summary mismatch: {} files/{} bytes vs {expected_files}/{expected_bytes}",
            done.files, done.bytes
        )));
    }

    let summary = state.finish_session().await?;
    if summary.received_files + summary.skipped_files != expected_files {
        return Err(NetError::Protocol(format!(
            "finalized {} files and skipped {}, manifest had {expected_files}",
            summary.received_files, summary.skipped_files
        )));
    }
    if summary.received_bytes + summary.skipped_bytes != expected_bytes {
        return Err(NetError::Protocol(format!(
            "finalized {} bytes and skipped {}, manifest had {expected_bytes}",
            summary.received_bytes, summary.skipped_bytes
        )));
    }

    write_control(
        &mut control_writer,
        &ControlMessage::SessionResult(SessionResult {
            files: summary.received_files,
            bytes: summary.received_bytes,
            skipped_files: summary.skipped_files,
            skipped_bytes: summary.skipped_bytes,
            digest: summary.digest,
            elapsed_ms: started.elapsed().as_millis() as u64,
        }),
    )
    .await?;

    Ok(ReceiveReport {
        path: root,
        bytes: summary.received_bytes,
        files: summary.received_files,
        skipped_files: summary.skipped_files,
        skipped_bytes: summary.skipped_bytes,
        elapsed: started.elapsed(),
        digest: summary.digest,
        peer_fingerprint,
    })
}

struct ReceiveState {
    root: PathBuf,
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
}

struct FileMeta {
    file_id: u32,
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
    fn new(
        root: PathBuf,
        conflict: ConflictPolicy,
        max_bytes: u64,
        max_items: u64,
        progress: Option<Progress>,
    ) -> Self {
        Self {
            root,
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
        }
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
        ensure_plain_parents(&self.root, &target, &self.checked_dirs)
            .map_err(|error| (ErrorCode::PATH_INVALID, error.to_string()))?;
        if !self.paths.lock().expect("path lock").insert(target.clone()) {
            return Err((
                ErrorCode::PATH_INVALID,
                format!("duplicate manifest path {}", entry.rel_path),
            ));
        }

        {
            let entries = self.entries.read().expect("manifest lock");
            if entries
                .get(entry.file_id as usize)
                .is_some_and(Option::is_some)
            {
                return Err((
                    ErrorCode::IO_ERROR,
                    format!("duplicate manifest file_id {}", entry.file_id),
                ));
            }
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
                let (target, skip) = self.resolve_file(target)?;
                if entry.chunk_size > 0 {
                    let layout = ChunkLayout::new(entry.size, entry.chunk_size);
                    if layout.chunk_count() != entry.size.div_ceil(u64::from(entry.chunk_size)) {
                        return Err((ErrorCode::IO_ERROR, "invalid chunk layout".to_owned()));
                    }
                    if layout.chunk_count() > 1 {
                        self.chunk_hashes
                            .lock()
                            .expect("hash lock")
                            .insert(entry.file_id, vec![None; layout.chunk_count() as usize]);
                    }
                }
                *expected_files += 1;
                *expected_bytes = expected_bytes.saturating_add(entry.size);
                {
                    let mut files = self.files.write().expect("file order lock");
                    files.push(entry.file_id);
                }
                self.insert_entry(Arc::new(FileMeta {
                    file_id: entry.file_id,
                    part: part_path(&target),
                    target,
                    kind: ManifestEntryKind::File,
                    size: entry.size,
                    mtime: entry.mtime,
                    chunk_size: entry.chunk_size,
                    batch_id: entry.batch_id,
                    skip,
                    received: AtomicU64::new(0),
                    digest: Mutex::new(None),
                    finalized: AtomicBool::new(false),
                }));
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
        if entry.chunk_size as usize > meshgate_proto::MAX_PAYLOAD_LEN - HASH_LEN {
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
            // Subscribe before checking so a page applied between the check and
            // the await still advances the generation we are watching.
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
            // Batched files are finalized before their ACK, so the later
            // FILE_DONE only needs to confirm the digest.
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
            let digest = *blake3::hash(b"").as_bytes();
            *meta.digest.lock().expect("digest lock") = Some(digest);
            digest
        } else if meta.batch_id != 0 {
            meta.digest.lock().expect("digest lock").ok_or_else(|| {
                (
                    ErrorCode::IO_ERROR,
                    format!("batch file {} has no digest", done.file_id),
                )
            })?
        } else if meta.chunk_size > 0 && meta.size.div_ceil(u64::from(meta.chunk_size)) == 1 {
            meta.digest.lock().expect("digest lock").ok_or_else(|| {
                (
                    ErrorCode::IO_ERROR,
                    format!("file {} has no digest", done.file_id),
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
        self.finalize_file(&meta).await?;
        meta.finalized.store(true, Ordering::Relaxed);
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
            // Small files are verified by digest and renamed immediately; a
            // per-file fsync would dominate a directory of many small files.
            if meta.size >= meshgate_engine::LARGE_FILE_THRESHOLD {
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

    if layout.chunk_count() == 1 {
        let mut digest = meta.digest.lock().expect("digest lock");
        if digest.is_some() {
            return Err(NetError::Protocol(format!(
                "duplicate chunk at offset {offset}"
            )));
        }
        *digest = Some(file_digest_from_chunk_hashes([expected]));
    } else {
        let mut tables = state.chunk_hashes.lock().expect("hash lock");
        let hashes = tables.get_mut(&meta.file_id).ok_or_else(|| {
            NetError::Protocol(format!("file {} has no hash table", meta.file_id))
        })?;
        if hashes[index as usize].is_some() {
            return Err(NetError::Protocol(format!(
                "duplicate chunk at offset {offset}"
            )));
        }
        hashes[index as usize] = Some(expected);
    }

    if !meta.skip {
        state
            .write_at(&meta, offset, data.to_vec())
            .await
            .map_err(manifest_error)?;
    }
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
        let payload = frame.payload;
        tokio::task::spawn_blocking(move || finalize_batch(&payload, &writes))
            .await
            .map_err(|error| NetError::Protocol(format!("batch write task failed: {error}")))?
            .map_err(|error| NetError::Protocol(format!("batch write failed: {error}")))?;
    }
    for meta in metas {
        meta.finalized.store(true, Ordering::Relaxed);
    }
    Ok(acks)
}

/// One file to write after a batch has been verified.
struct BatchWrite {
    meta: Arc<FileMeta>,
    start: usize,
    end: usize,
}

/// Write and finalize a whole batch in one blocking task. Small files skip the
/// per-file fsync so a directory of tiny files is not limited by flush latency.
fn finalize_batch(payload: &[u8], writes: &[BatchWrite]) -> std::io::Result<()> {
    if let Some(first) = writes.first() {
        if let Some(parent) = first.meta.target.parent() {
            let total = writes
                .iter()
                .map(|write| (write.end - write.start) as u64)
                .sum();
            ensure_space(parent, total)?;
        }
    }
    let workers = std::thread::available_parallelism()
        .map_or(1, std::num::NonZeroUsize::get)
        .min(8)
        .min(writes.len());
    if workers <= 1 {
        for write in writes {
            write_batch_file(payload, write)?;
        }
        return Ok(());
    }

    let next = std::sync::atomic::AtomicUsize::new(0);
    let failure = std::sync::Mutex::new(None);
    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| {
                loop {
                    let index = next.fetch_add(1, Ordering::Relaxed);
                    let Some(write) = writes.get(index) else {
                        break;
                    };
                    if let Err(error) = write_batch_file(payload, write) {
                        *failure.lock().expect("batch failure lock") = Some(error);
                        break;
                    }
                }
            });
        }
    });
    match failure.into_inner().expect("batch failure lock") {
        Some(error) => Err(error),
        None => Ok(()),
    }
}

fn write_batch_file(payload: &[u8], write: &BatchWrite) -> std::io::Result<()> {
    let meta = &write.meta;
    if let Some(parent) = meta.target.parent() {
        std::fs::create_dir_all(parent)?;
    }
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
    class: meshgate_engine::DeviceClass,
) -> Result<u32, NetError> {
    let chunk = if let Some(value) = override_size {
        u32::try_from(value)
            .map_err(|_| NetError::Protocol("chunk size does not fit in 32 bits".into()))?
    } else {
        let auto = meshgate_engine::chunk_size_for(size, class);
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
    if chunk as usize > meshgate_proto::MAX_PAYLOAD_LEN - HASH_LEN {
        return Err(NetError::Protocol(format!(
            "chunk size {chunk} exceeds the frame limit"
        )));
    }
    Ok(chunk)
}

const fn platform_chunk(class: meshgate_engine::DeviceClass) -> u32 {
    match class {
        meshgate_engine::DeviceClass::Desktop => meshgate_engine::DESKTOP_CHUNK,
        meshgate_engine::DeviceClass::Mobile => meshgate_engine::MOBILE_CHUNK,
    }
}

fn current_class() -> meshgate_engine::DeviceClass {
    if cfg!(any(target_os = "android", target_os = "ios")) {
        meshgate_engine::DeviceClass::Mobile
    } else {
        meshgate_engine::DeviceClass::Desktop
    }
}

const fn max_streams(class: meshgate_engine::DeviceClass) -> usize {
    match class {
        meshgate_engine::DeviceClass::Desktop => MAX_STREAMS_DESKTOP,
        meshgate_engine::DeviceClass::Mobile => MAX_STREAMS_MOBILE,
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

fn hello_for(identity: &Identity, name: &str) -> Hello {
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

fn check_version(hello: &Hello) -> Result<(), NetError> {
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

fn peer_fingerprint(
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
