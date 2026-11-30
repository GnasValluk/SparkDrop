//! M2 transfer session: one control connection plus N data connections.
//!
//! The wire sequence follows `docs/protocol.md` §1. Control frames travel on the
//! control connection; chunks and coalesced `CHUNK_ACK` frames travel on data
//! connections. Each data connection authenticates with the `session_token`
//! handed out in `ACCEPT` and must present the same certificate as the control
//! connection.
//!
//! Backpressure is byte-based: a connection may have at most
//! `2 × chunk_size` unacknowledged payload bytes outstanding. Work is pulled
//! from a shared queue, so slow connections simply take fewer chunks.

use std::{
    fmt,
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, AtomicUsize, Ordering},
    },
    time::{Duration, Instant, UNIX_EPOCH},
};

use meshgate_engine::{
    AdaptiveStreams, ChunkLayout, HASH_LEN, InFlight, StreamDecision, chunk_hash,
    file_digest_from_chunk_hashes,
};
use meshgate_proto::{
    Accept, CAPABILITIES, ChunkAckEntry, ConflictPolicy, ControlMessage, ErrorCode, FileDone,
    Frame, FrameType, Hello, Offer, PROTOCOL_VERSION, Platform, SessionDone, SessionResult,
};
use tokio::{
    fs::File,
    io::{AsyncRead, AsyncReadExt, AsyncSeekExt, AsyncWrite, SeekFrom},
    net::{TcpListener, TcpStream},
    sync::{Notify, mpsc},
    task::JoinSet,
    time::timeout,
};
use tokio_rustls::{TlsAcceptor, TlsConnector, client};

use crate::{
    AddrError, NetError, PeerAddr,
    framed::{read_control, read_frame, write_control, write_frame},
    tls::{Identity, SERVER_NAME, fingerprint, hex_fingerprint},
};

/// File id used by the single-file session.
pub const FILE_ID: u32 = 1;

/// Frame flag: this is the last chunk of the file.
pub const FLAG_LAST: u8 = 0b0000_0010;

/// Default ceiling for one offered file (1 TiB). Callers can lower it.
pub const DEFAULT_MAX_BYTES: u64 = 1024 * 1024 * 1024 * 1024;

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

/// Shared byte counter used by the CLI to render progress without the engine
/// knowing anything about the UI.
pub type Progress = Arc<AtomicU64>;

/// Callback invoked with the offer before a transfer is accepted.
pub type ConfirmFn = Box<dyn Fn(&Offer) -> bool + Send + Sync>;

/// Options for [`send_file`].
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
    pub overwrite: bool,
    /// Reject offers larger than this many bytes.
    pub max_bytes: u64,
    pub confirm: ConfirmFn,
    pub progress: Option<Progress>,
}

impl fmt::Debug for ReceiveOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ReceiveOptions")
            .field("device_name", &self.device_name)
            .field("out_dir", &self.out_dir)
            .field("expected_fingerprint", &self.expected_fingerprint)
            .field("overwrite", &self.overwrite)
            .field("max_bytes", &self.max_bytes)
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
            overwrite: false,
            max_bytes: DEFAULT_MAX_BYTES,
            confirm: Box::new(|_| true),
            progress: None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct SendReport {
    pub bytes: u64,
    pub elapsed: Duration,
    pub digest: [u8; 32],
    pub peer_fingerprint: [u8; 32],
    /// Number of data connections used (including adaptively added ones).
    pub streams: usize,
}

#[derive(Debug, Clone)]
pub struct ReceiveReport {
    pub path: PathBuf,
    pub bytes: u64,
    pub elapsed: Duration,
    pub digest: [u8; 32],
    pub peer_fingerprint: [u8; 32],
}

/// Connect to `addr`, offer `file`, stream it over N data connections, and
/// wait for the receiver's summary.
pub async fn send_file(
    addr: &PeerAddr,
    file: &Path,
    identity: &Identity,
    options: SendOptions,
) -> Result<SendReport, NetError> {
    let metadata = tokio::fs::metadata(file).await.map_err(NetError::Io)?;
    if !metadata.is_file() {
        return Err(NetError::NotAFile(file.display().to_string()));
    }
    let size = metadata.len();
    let file_name = file
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| NetError::MissingFileName(file.display().to_string()))?
        .to_owned();
    meshgate_engine::validate_rel_path(&file_name)?;
    let mtime = metadata
        .modified()
        .ok()
        .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
        .map_or(0, |duration| duration.as_secs() as i64);

    let class = current_class();
    let chunk_size = chunk_size_for(size, options.chunk_size, class)?;
    let layout = ChunkLayout::new(size, chunk_size);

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
            session_name: file_name.clone(),
            scanning: false,
            estimated_bytes: size,
            estimated_items: 1,
            rel_path: file_name,
            mtime,
            chunk_size: layout.chunk_size(),
            chunk_count: layout.chunk_count(),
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
    let hashes = Arc::new(Mutex::new(vec![None; layout.chunk_count() as usize]));
    let streams = if layout.chunk_count() == 0 {
        0
    } else {
        let max = max_streams(class);
        let worker = SenderWorker {
            addr: addr.clone(),
            path: file.to_path_buf(),
            identity: identity.clone(),
            expected: Some(options.expected_fingerprint.unwrap_or(peer_fingerprint)),
            token,
            layout,
            queue: Arc::new(AtomicU64::new(0)),
            hashes: Arc::clone(&hashes),
            progress: Arc::clone(&progress),
        };
        let initial = options.streams.unwrap_or(START_STREAMS).clamp(1, max);
        let fixed = options.streams.is_some();
        run_stream_pool(worker, initial, max, fixed, layout.chunk_count(), progress).await?
    };

    let digest = {
        let hashes = hashes.lock().expect("hash table lock");
        let mut ordered = Vec::with_capacity(hashes.len());
        for (index, hash) in hashes.iter().enumerate() {
            let hash = hash.ok_or_else(|| {
                NetError::Protocol(format!("chunk {index} was never acknowledged"))
            })?;
            ordered.push(hash);
        }
        file_digest_from_chunk_hashes(ordered)
    };

    write_control(
        &mut control,
        &ControlMessage::FileDone(FileDone {
            file_id: FILE_ID,
            digest,
        }),
    )
    .await?;
    write_control(
        &mut control,
        &ControlMessage::SessionDone(SessionDone {
            files: 1,
            bytes: size,
        }),
    )
    .await?;

    loop {
        match read_control(&mut control).await? {
            ControlMessage::SessionResult(result) => {
                if result.bytes != size {
                    return Err(NetError::Protocol(format!(
                        "receiver reported {} bytes, sent {size}",
                        result.bytes
                    )));
                }
                return Ok(SendReport {
                    bytes: size,
                    elapsed: started.elapsed(),
                    digest,
                    peer_fingerprint,
                    streams,
                });
            }
            ControlMessage::Ping { nonce } => {
                write_control(&mut control, &ControlMessage::Pong { nonce }).await?;
            }
            ControlMessage::Error { code, message } => {
                return Err(NetError::Peer { code, message });
            }
            other => {
                return Err(NetError::Protocol(format!(
                    "expected SESSION_RESULT, got {other:?}"
                )));
            }
        }
    }
}

/// Accept one control connection, negotiate one file, accept data connections
/// until the sender is done, and verify the result.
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

    let target = match meshgate_engine::safe_join(&options.out_dir, &offer.rel_path) {
        Ok(target) => target,
        Err(error) => {
            reject(&mut control, ErrorCode::PATH_INVALID, &error.to_string()).await?;
            return Err(NetError::Path(error));
        }
    };
    if target.exists() && !options.overwrite {
        let message = format!("destination already exists: {}", target.display());
        reject(&mut control, ErrorCode::REJECTED, &message).await?;
        return Err(NetError::DestinationExists(target.display().to_string()));
    }
    if !(options.confirm)(&offer) {
        reject(
            &mut control,
            ErrorCode::REJECTED,
            "declined by the receiver",
        )
        .await?;
        return Err(NetError::Rejected {
            code: ErrorCode::REJECTED,
            message: "declined by the receiver".into(),
        });
    }

    if let Some(parent) = target.parent() {
        tokio::fs::create_dir_all(parent)
            .await
            .map_err(NetError::Io)?;
    }
    let part = meshgate_engine::part_path(&target);
    if part.exists() {
        tokio::fs::remove_file(&part).await.map_err(NetError::Io)?;
    }
    {
        let handle = tokio::fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&part)
            .await
            .map_err(NetError::Io)?;
        handle
            .set_len(offer.estimated_bytes)
            .await
            .map_err(NetError::Io)?;
    }
    let part_file = Arc::new(
        std::fs::OpenOptions::new()
            .write(true)
            .open(&part)
            .map_err(NetError::Io)?,
    );
    let layout = ChunkLayout::new(offer.estimated_bytes, offer.chunk_size);
    let state = Arc::new(ReceiveState {
        layout,
        hashes: Mutex::new(vec![None; layout.chunk_count() as usize]),
        received: AtomicU64::new(0),
        file: part_file,
        progress: options.progress.clone(),
    });

    let mut token = [0_u8; 32];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut token)
        .map_err(|_| NetError::Protocol("secure random source failed".into()))?;
    write_control(
        &mut control,
        &ControlMessage::Accept(Accept {
            session_token: token,
            conflict_policy: if options.overwrite {
                ConflictPolicy::Overwrite
            } else {
                ConflictPolicy::Ask
            },
        }),
    )
    .await?;

    let (mut control_reader, mut control_writer) = tokio::io::split(control);
    let (message_tx, mut message_rx) = mpsc::channel(8);
    let control_task = tokio::spawn(async move {
        while let Ok(message) = read_control(&mut control_reader).await {
            if message_tx.send(message).await.is_err() {
                break;
            }
        }
    });

    // Data connections must use the *same* certificate as the control
    // connection, even when the caller did not pin a fingerprint.
    let data_config = identity.server_config(Some(peer_fingerprint))?;
    let data_acceptor = TlsAcceptor::from(data_config);

    let mut data_tasks = JoinSet::new();
    let mut file_done: Option<FileDone> = None;

    loop {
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
                if let Some(joined) = joined {
                    match joined {
                        Ok(Ok(())) => {}
                        Ok(Err(error)) => return Err(error),
                        Err(error) => {
                            return Err(NetError::Protocol(format!("data task failed: {error}")));
                        }
                    }
                }
            }
            message = message_rx.recv() => {
                match message {
                    Some(ControlMessage::FileDone(done)) => {
                        if file_done.is_some() {
                            return Err(NetError::Protocol("duplicate FILE_DONE".into()));
                        }
                        file_done = Some(done);
                    }
                    Some(ControlMessage::SessionDone(done)) => {
                        if done.bytes != offer.estimated_bytes {
                            return Err(NetError::Protocol(format!(
                                "sender reported {} bytes, offered {}",
                                done.bytes, offer.estimated_bytes
                            )));
                        }
                        break;
                    }
                    Some(ControlMessage::Ping { nonce }) => {
                        write_control(&mut control_writer, &ControlMessage::Pong { nonce }).await?;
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
                    Some(_) => {}
                    None => {
                        return Err(NetError::Protocol(
                            "control connection closed before SESSION_DONE".into(),
                        ));
                    }
                }
            }
        }
    }

    while let Some(joined) = data_tasks.join_next().await {
        match joined {
            Ok(Ok(())) => {}
            Ok(Err(error)) => return Err(error),
            Err(error) => {
                return Err(NetError::Protocol(format!("data task failed: {error}")));
            }
        }
    }

    let done = file_done
        .ok_or_else(|| NetError::Protocol("SESSION_DONE arrived before FILE_DONE".into()))?;
    if done.file_id != FILE_ID {
        return Err(NetError::Protocol(format!(
            "FILE_DONE names file {}, expected {FILE_ID}",
            done.file_id
        )));
    }

    let received = state.received.load(Ordering::Relaxed);
    if received != offer.estimated_bytes {
        return Err(NetError::Protocol(format!(
            "received {received} bytes, expected {}",
            offer.estimated_bytes
        )));
    }
    let digest = {
        let hashes = state.hashes.lock().expect("hash table lock");
        let mut ordered = Vec::with_capacity(hashes.len());
        for (index, hash) in hashes.iter().enumerate() {
            let hash = hash.ok_or_else(|| NetError::Protocol(format!("missing chunk {index}")))?;
            ordered.push(hash);
        }
        file_digest_from_chunk_hashes(ordered)
    };
    if digest != done.digest {
        let message = format!(
            "file digest mismatch: expected {}, got {}",
            hex_fingerprint(done.digest),
            hex_fingerprint(digest)
        );
        let _ = write_control(
            &mut control_writer,
            &ControlMessage::Error {
                code: ErrorCode::HASH_MISMATCH,
                message: message.clone(),
            },
        )
        .await;
        return Err(NetError::DigestMismatch {
            expected: hex_fingerprint(done.digest),
            got: hex_fingerprint(digest),
        });
    }

    {
        let file = Arc::clone(&state.file);
        tokio::task::spawn_blocking(move || file.sync_all())
            .await
            .map_err(|error| NetError::Protocol(format!("sync task failed: {error}")))?
            .map_err(NetError::Io)?;
    }
    control_task.abort();
    drop(state);
    if target.exists() {
        tokio::fs::remove_file(&target)
            .await
            .map_err(NetError::Io)?;
    }
    tokio::fs::rename(&part, &target)
        .await
        .map_err(NetError::Io)?;

    write_control(
        &mut control_writer,
        &ControlMessage::SessionResult(SessionResult {
            files: 1,
            bytes: received,
            elapsed_ms: started.elapsed().as_millis() as u64,
        }),
    )
    .await?;

    Ok(ReceiveReport {
        path: target,
        bytes: received,
        elapsed: started.elapsed(),
        digest,
        peer_fingerprint,
    })
}

struct ReceiveState {
    layout: ChunkLayout,
    hashes: Mutex<Vec<Option<[u8; 32]>>>,
    received: AtomicU64,
    file: Arc<std::fs::File>,
    progress: Option<Progress>,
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
                        if frame.header.frame_type != FrameType::Chunk {
                            break Err(NetError::Protocol(format!(
                                "unexpected {:?} frame on a data connection",
                                frame.header.frame_type
                            )));
                        }
                        let offset = frame.header.offset;
                        let len = process_chunk(frame, &state).await?;
                        pending.push(ChunkAckEntry {
                            file_id: FILE_ID,
                            offset,
                            len,
                        });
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

async fn process_chunk(frame: Frame, state: &Arc<ReceiveState>) -> Result<u32, NetError> {
    if frame.payload.len() < HASH_LEN {
        return Err(NetError::Protocol("chunk shorter than its hash".into()));
    }
    let split = frame.payload.len() - HASH_LEN;
    let (data, hash) = frame.payload.split_at(split);
    let offset = frame.header.offset;
    let index = state
        .layout
        .index_of(offset)
        .ok_or_else(|| NetError::Protocol(format!("chunk at invalid offset {offset}")))?;
    let (start, end) = state
        .layout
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
        let mut hashes = state.hashes.lock().expect("hash table lock");
        if hashes[index as usize].is_some() {
            return Err(NetError::Protocol(format!(
                "duplicate chunk at offset {offset}"
            )));
        }
        hashes[index as usize] = Some(expected);
    }

    let file = Arc::clone(&state.file);
    let data = data.to_vec();
    let len = data.len() as u32;
    tokio::task::spawn_blocking(move || write_all_at(&file, &data, offset))
        .await
        .map_err(|error| NetError::Protocol(format!("write task failed: {error}")))?
        .map_err(NetError::Io)?;

    state.received.fetch_add(u64::from(len), Ordering::Relaxed);
    if let Some(progress) = &state.progress {
        progress.fetch_add(u64::from(len), Ordering::Relaxed);
    }
    Ok(len)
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

    async fn reserve(&self, offset: u64, len: u32) -> Result<(), NetError> {
        loop {
            let notified = self.notify.notified();
            {
                let mut state = self.state.lock().expect("in-flight lock");
                if let Some(reason) = self.failure.lock().expect("failure lock").clone() {
                    return Err(NetError::Protocol(reason));
                }
                if state.try_reserve(offset, len) {
                    return Ok(());
                }
            }
            timeout(ACK_TIMEOUT, notified)
                .await
                .map_err(|_| NetError::Protocol("timed out waiting for CHUNK_ACK".into()))?;
        }
    }

    fn acknowledge(&self, offset: u64) {
        let acked = self
            .state
            .lock()
            .expect("in-flight lock")
            .ack(offset)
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
                    flow.acknowledge(entry.offset);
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

#[derive(Clone)]
struct SenderWorker {
    addr: PeerAddr,
    path: PathBuf,
    identity: Identity,
    expected: Option<[u8; 32]>,
    token: [u8; 32],
    layout: ChunkLayout,
    queue: Arc<AtomicU64>,
    hashes: Arc<Mutex<Vec<Option<[u8; 32]>>>>,
    progress: Progress,
}

async fn run_stream_pool(
    worker: SenderWorker,
    initial: usize,
    max: usize,
    fixed: bool,
    chunk_count: u64,
    progress: Progress,
) -> Result<usize, NetError> {
    let start = initial.min(chunk_count as usize).max(1);
    let target = Arc::new(AtomicUsize::new(start));
    let mut next_id = 0;
    let mut tasks = JoinSet::new();
    for _ in 0..start {
        let id = next_id;
        next_id += 1;
        tasks.spawn(run_sender_worker(worker.clone(), Arc::clone(&target), id));
    }

    let mut adaptive = AdaptiveStreams::new(start, max);
    let mut ticker = tokio::time::interval(ADAPT_INTERVAL);
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    // The first interval tick fires immediately; consume it so the first
    // throughput sample is a real 2-second measurement instead of zero.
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
                    Some(Ok(Err(error))) => return Err(error),
                    Some(Err(error)) => {
                        return Err(NetError::Protocol(format!("worker task failed: {error}")));
                    }
                    None => break,
                }
            }
            _ = ticker.tick(), if !fixed && tasks.len() <= max => {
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
    let flow = Arc::new(Flow::new(
        u64::from(worker.layout.chunk_size()).saturating_mul(2),
    ));
    let drain = tokio::spawn({
        let flow = Arc::clone(&flow);
        async move { drain_acks(&mut reader, flow).await }
    });

    let mut file = File::open(&worker.path).await.map_err(NetError::Io)?;
    let result = async {
        loop {
            if id >= target.load(Ordering::Relaxed) {
                break;
            }
            let index = worker.queue.fetch_add(1, Ordering::Relaxed);
            if index >= worker.layout.chunk_count() {
                break;
            }
            let (start, end) = worker
                .layout
                .range(index)
                .ok_or_else(|| NetError::Protocol(format!("chunk {index} has no range")))?;
            let len = (end - start) as usize;
            flow.reserve(start, len as u32).await?;

            let mut buffer = vec![0_u8; len];
            file.seek(SeekFrom::Start(start))
                .await
                .map_err(NetError::Io)?;
            file.read_exact(&mut buffer).await.map_err(NetError::Io)?;
            let hash = chunk_hash(&buffer);
            {
                let mut hashes = worker.hashes.lock().expect("hash table lock");
                hashes[index as usize] = Some(hash);
            }

            let mut payload = Vec::with_capacity(len + HASH_LEN);
            payload.extend_from_slice(&buffer);
            payload.extend_from_slice(&hash);
            let flags = if end == worker.layout.file_size() {
                FLAG_LAST
            } else {
                0
            };
            let frame = Frame::new(FrameType::Chunk, flags, FILE_ID, start, payload)?;
            write_frame(&mut writer, &frame).await?;
            worker.progress.fetch_add(len as u64, Ordering::Relaxed);
        }
        flow.wait_idle().await
    }
    .await;

    drain.abort();
    result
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

fn validate_offer(offer: &Offer, options: &ReceiveOptions) -> Result<(), (ErrorCode, String)> {
    if offer.scanning || offer.estimated_items > 1 {
        return Err((
            ErrorCode::LIMIT_EXCEEDED,
            "M2 accepts exactly one file per session".to_owned(),
        ));
    }
    if offer.estimated_bytes > options.max_bytes {
        return Err((
            ErrorCode::LIMIT_EXCEEDED,
            format!(
                "offer of {} bytes exceeds the {} byte limit",
                offer.estimated_bytes, options.max_bytes
            ),
        ));
    }
    if offer.estimated_bytes == 0 {
        if offer.chunk_size != 0 || offer.chunk_count != 0 {
            return Err((
                ErrorCode::IO_ERROR,
                "empty offer must have no chunks".to_owned(),
            ));
        }
        return Ok(());
    }
    if offer.chunk_size == 0 {
        return Err((ErrorCode::IO_ERROR, "offer has no chunk size".to_owned()));
    }
    if offer.chunk_size as usize > meshgate_proto::MAX_PAYLOAD_LEN - HASH_LEN {
        return Err((ErrorCode::LIMIT_EXCEEDED, "chunk size too large".to_owned()));
    }
    let layout = ChunkLayout::new(offer.estimated_bytes, offer.chunk_size);
    if layout.chunk_count() != offer.chunk_count {
        return Err((
            ErrorCode::IO_ERROR,
            format!(
                "chunk layout mismatch: {} chunks advertised, {} implied",
                offer.chunk_count,
                layout.chunk_count()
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
        if auto == 0 && size > 0 {
            u64::from(meshgate_engine::DESKTOP_CHUNK).min(size) as u32
        } else {
            auto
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
