//! M1 transfer session: one control connection, one file, one stream.
//!
//! The wire sequence matches `docs/protocol.md` §1 with the M1 simplification
//! that chunks travel on the control connection (M2 moves them to N dedicated
//! data connections). Control payloads are postcard-encoded; chunk payloads
//! are `data || BLAKE3(data)`.

use std::{
    fmt,
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant, UNIX_EPOCH},
};

use meshgate_engine::{HASH_LEN, chunk_hash, file_digest_from_chunk_hashes};
use meshgate_proto::{
    Accept, CAPABILITIES, ConflictPolicy, ControlMessage, ErrorCode, FileDone, Frame, FrameType,
    Hello, Offer, PROTOCOL_VERSION, Platform, SessionDone, SessionResult,
};
use tokio::{
    fs::{File, OpenOptions},
    io::{AsyncRead, AsyncReadExt, AsyncSeekExt, AsyncWrite, AsyncWriteExt, SeekFrom},
    net::{TcpListener, TcpStream},
};
use tokio_rustls::{TlsAcceptor, TlsConnector};

use crate::{
    AddrError, NetError, PeerAddr,
    framed::{read_control, read_frame, write_control, write_frame},
    tls::{Identity, SERVER_NAME, fingerprint, hex_fingerprint},
};

/// File id used by the single-file M1 session.
pub const FILE_ID: u32 = 1;

/// Frame flag: this is the last chunk of the file.
pub const FLAG_LAST: u8 = 0b0000_0010;

const M1_CHUNK: u64 = 4 * 1024 * 1024;

/// Default ceiling for one offered file (1 TiB). Callers can lower it.
pub const DEFAULT_MAX_BYTES: u64 = 1024 * 1024 * 1024 * 1024;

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
    /// `None` to pick 4 MiB.
    pub chunk_size: Option<usize>,
}

impl fmt::Debug for SendOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SendOptions")
            .field("device_name", &self.device_name)
            .field("expected_fingerprint", &self.expected_fingerprint)
            .field("has_progress", &self.progress.is_some())
            .field("chunk_size", &self.chunk_size)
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
}

#[derive(Debug, Clone)]
pub struct ReceiveReport {
    pub path: PathBuf,
    pub bytes: u64,
    pub elapsed: Duration,
    pub digest: [u8; 32],
    pub peer_fingerprint: [u8; 32],
}

/// Connect to `addr`, offer `file`, stream it, and wait for the receiver's
/// summary. Returns after the receiver confirms the digest.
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

    let config = identity.client_config(options.expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let server_name = SERVER_NAME
        .to_owned()
        .try_into()
        .map_err(|_| NetError::Protocol("invalid TLS server name".into()))?;
    let tcp = TcpStream::connect((addr.host.as_str(), addr.port))
        .await
        .map_err(NetError::Io)?;
    tcp.set_nodelay(true).map_err(NetError::Io)?;
    let mut tls = connector
        .connect(server_name, tcp)
        .await
        .map_err(NetError::Io)?;

    let peer_fingerprint = peer_fingerprint(tls.get_ref().1.peer_certificates())?;
    let started = Instant::now();

    write_control(
        &mut tls,
        &ControlMessage::Hello(hello(identity, &options.device_name)),
    )
    .await?;
    match read_control(&mut tls).await? {
        ControlMessage::HelloAck(hello) => check_version(&hello)?,
        ControlMessage::Error { code, message } => {
            return Err(NetError::Peer { code, message });
        }
        other => {
            return Err(NetError::Protocol(format!(
                "expected HELLO_ACK, got {other:?}"
            )));
        }
    }

    write_control(
        &mut tls,
        &ControlMessage::Offer(Offer {
            session_name: file_name.clone(),
            scanning: false,
            estimated_bytes: size,
            estimated_items: 1,
            rel_path: file_name,
            mtime,
        }),
    )
    .await?;
    match read_control(&mut tls).await? {
        ControlMessage::Accept(_) => {}
        ControlMessage::Reject { code, message } => {
            return Err(NetError::Rejected { code, message });
        }
        ControlMessage::Error { code, message } => {
            return Err(NetError::Peer { code, message });
        }
        other => {
            return Err(NetError::Protocol(format!(
                "expected ACCEPT, got {other:?}"
            )));
        }
    }

    let chunk_size = options
        .chunk_size
        .unwrap_or_else(|| {
            if size == 0 {
                1
            } else {
                size.min(M1_CHUNK) as usize
            }
        })
        .max(1);
    let mut buffer = vec![0_u8; chunk_size];
    let mut file = File::open(file).await.map_err(NetError::Io)?;
    let mut hashes = Vec::new();
    let mut offset = 0_u64;

    loop {
        let read = read_full(&mut file, &mut buffer).await?;
        if read == 0 {
            break;
        }
        let data = &buffer[..read];
        let hash = chunk_hash(data);
        hashes.push(hash);

        let mut payload = Vec::with_capacity(read + HASH_LEN);
        payload.extend_from_slice(data);
        payload.extend_from_slice(&hash);

        let is_last = offset + read as u64 >= size;
        let flags = if is_last { FLAG_LAST } else { 0 };
        let frame = Frame::new(FrameType::Chunk, flags, FILE_ID, offset, payload)?;
        write_frame(&mut tls, &frame).await?;

        offset += read as u64;
        if let Some(progress) = &options.progress {
            progress.store(offset, Ordering::Relaxed);
        }
    }

    if offset != size {
        return Err(NetError::Protocol(format!(
            "file changed during transfer: offered {size} bytes, read {offset}"
        )));
    }

    let digest = file_digest_from_chunk_hashes(hashes);
    write_control(
        &mut tls,
        &ControlMessage::FileDone(FileDone {
            file_id: FILE_ID,
            digest,
        }),
    )
    .await?;
    write_control(
        &mut tls,
        &ControlMessage::SessionDone(SessionDone {
            files: 1,
            bytes: size,
        }),
    )
    .await?;

    loop {
        match read_control(&mut tls).await? {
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
                });
            }
            ControlMessage::Ping { nonce } => {
                write_control(&mut tls, &ControlMessage::Pong { nonce }).await?;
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

/// Accept one connection, negotiate one file, and write it under
/// `options.out_dir`. Returns after the receiver has verified the digest.
pub async fn receive_once(
    listener: TcpListener,
    identity: &Identity,
    options: ReceiveOptions,
) -> Result<ReceiveReport, NetError> {
    let (tcp, _peer_addr) = listener.accept().await.map_err(NetError::Io)?;
    tcp.set_nodelay(true).map_err(NetError::Io)?;

    let config = identity.server_config(options.expected_fingerprint)?;
    let acceptor = TlsAcceptor::from(config);
    let mut tls = acceptor.accept(tcp).await.map_err(NetError::Io)?;

    let peer_fingerprint = peer_fingerprint(tls.get_ref().1.peer_certificates())?;
    let started = Instant::now();

    match read_control(&mut tls).await? {
        ControlMessage::Hello(hello) => {
            check_version(&hello)?;
            write_control(
                &mut tls,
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

    let offer = match read_control(&mut tls).await? {
        ControlMessage::Offer(offer) => offer,
        ControlMessage::Error { code, message } => {
            return Err(NetError::Peer { code, message });
        }
        other => {
            return Err(NetError::Protocol(format!("expected OFFER, got {other:?}")));
        }
    };

    if offer.scanning || offer.estimated_items > 1 {
        let message = "M1 accepts exactly one file per session".to_owned();
        reject(&mut tls, ErrorCode::LIMIT_EXCEEDED, &message).await?;
        return Err(NetError::Protocol(message));
    }
    if offer.estimated_bytes > options.max_bytes {
        let message = format!(
            "offer of {} bytes exceeds the {} byte limit",
            offer.estimated_bytes, options.max_bytes
        );
        reject(&mut tls, ErrorCode::LIMIT_EXCEEDED, &message).await?;
        return Err(NetError::Protocol(message));
    }

    let target = match meshgate_engine::safe_join(&options.out_dir, &offer.rel_path) {
        Ok(target) => target,
        Err(error) => {
            reject(&mut tls, ErrorCode::PATH_INVALID, &error.to_string()).await?;
            return Err(NetError::Path(error));
        }
    };
    if target.exists() && !options.overwrite {
        let message = format!("destination already exists: {}", target.display());
        reject(&mut tls, ErrorCode::REJECTED, &message).await?;
        return Err(NetError::DestinationExists(target.display().to_string()));
    }
    if !(options.confirm)(&offer) {
        reject(&mut tls, ErrorCode::REJECTED, "declined by the receiver").await?;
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
    let mut writer = Some(
        OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&part)
            .await
            .map_err(NetError::Io)?,
    );
    writer
        .as_mut()
        .expect("writer was just created")
        .set_len(offer.estimated_bytes)
        .await
        .map_err(NetError::Io)?;

    let mut token = [0_u8; 32];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut token)
        .map_err(|_| NetError::Protocol("secure random source failed".into()))?;
    write_control(
        &mut tls,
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

    let mut hashes = Vec::new();
    let mut received = 0_u64;
    let mut finalized = false;
    let mut digest = [0_u8; HASH_LEN];

    loop {
        let frame = read_frame(&mut tls).await?;
        match frame.header.frame_type {
            FrameType::Chunk => {
                if frame.payload.len() < HASH_LEN {
                    return Err(NetError::Protocol("chunk shorter than its hash".into()));
                }
                if frame.header.offset != received {
                    return Err(NetError::Protocol(format!(
                        "out-of-order chunk: expected offset {received}, got {}",
                        frame.header.offset
                    )));
                }
                let split = frame.payload.len() - HASH_LEN;
                let (data, hash) = frame.payload.split_at(split);
                if received + data.len() as u64 > offer.estimated_bytes {
                    return Err(NetError::Protocol(format!(
                        "chunk at offset {} overruns the offered size",
                        frame.header.offset
                    )));
                }
                let expected = chunk_hash(data);
                if hash != expected {
                    return Err(NetError::Protocol(format!(
                        "chunk hash mismatch at offset {}",
                        frame.header.offset
                    )));
                }
                let file = writer
                    .as_mut()
                    .ok_or_else(|| NetError::Protocol("chunk after FILE_DONE".into()))?;
                file.seek(SeekFrom::Start(frame.header.offset))
                    .await
                    .map_err(NetError::Io)?;
                file.write_all(data).await.map_err(NetError::Io)?;
                received += data.len() as u64;
                hashes.push(expected);
                if let Some(progress) = &options.progress {
                    progress.store(received, Ordering::Relaxed);
                }
            }
            FrameType::FileDone => {
                let done = match ControlMessage::decode(&frame.payload)? {
                    ControlMessage::FileDone(done) => done,
                    other => {
                        return Err(NetError::Protocol(format!(
                            "expected FILE_DONE, got {other:?}"
                        )));
                    }
                };
                if received != offer.estimated_bytes {
                    return Err(NetError::Protocol(format!(
                        "received {received} bytes, expected {}",
                        offer.estimated_bytes
                    )));
                }
                digest = file_digest_from_chunk_hashes(hashes.drain(..));
                if digest != done.digest {
                    let message = format!(
                        "file digest mismatch: expected {}, got {}",
                        hex_fingerprint(done.digest),
                        hex_fingerprint(digest)
                    );
                    write_control(
                        &mut tls,
                        &ControlMessage::Error {
                            code: ErrorCode::HASH_MISMATCH,
                            message: message.clone(),
                        },
                    )
                    .await?;
                    return Err(NetError::DigestMismatch {
                        expected: hex_fingerprint(done.digest),
                        got: hex_fingerprint(digest),
                    });
                }
                writer
                    .as_mut()
                    .ok_or_else(|| NetError::Protocol("duplicate FILE_DONE".into()))?
                    .sync_all()
                    .await
                    .map_err(NetError::Io)?;
                // Windows refuses to rename an open file: close it first.
                writer = None;
                if target.exists() {
                    tokio::fs::remove_file(&target)
                        .await
                        .map_err(NetError::Io)?;
                }
                tokio::fs::rename(&part, &target)
                    .await
                    .map_err(NetError::Io)?;
                finalized = true;
            }
            FrameType::SessionDone => {
                if !finalized {
                    return Err(NetError::Protocol(
                        "SESSION_DONE before a verified FILE_DONE".into(),
                    ));
                }
                let done = match ControlMessage::decode(&frame.payload)? {
                    ControlMessage::SessionDone(done) => done,
                    other => {
                        return Err(NetError::Protocol(format!(
                            "expected SESSION_DONE, got {other:?}"
                        )));
                    }
                };
                write_control(
                    &mut tls,
                    &ControlMessage::SessionResult(SessionResult {
                        files: done.files,
                        bytes: done.bytes,
                        elapsed_ms: started.elapsed().as_millis() as u64,
                    }),
                )
                .await?;
                return Ok(ReceiveReport {
                    path: target,
                    bytes: received,
                    elapsed: started.elapsed(),
                    digest,
                    peer_fingerprint,
                });
            }
            FrameType::Ping => {
                let nonce = match ControlMessage::decode(&frame.payload)? {
                    ControlMessage::Ping { nonce } | ControlMessage::Pong { nonce } => nonce,
                    _ => 0,
                };
                write_control(&mut tls, &ControlMessage::Pong { nonce }).await?;
            }
            FrameType::Error => {
                if let ControlMessage::Error { code, message } =
                    ControlMessage::decode(&frame.payload)?
                {
                    return Err(NetError::Peer { code, message });
                }
                return Err(NetError::Protocol("malformed ERROR frame".into()));
            }
            other => {
                return Err(NetError::Protocol(format!(
                    "unexpected frame type {other:?} during transfer"
                )));
            }
        }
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

async fn read_full<R>(reader: &mut R, buffer: &mut [u8]) -> Result<usize, NetError>
where
    R: AsyncRead + Unpin,
{
    let mut filled = 0;
    while filled < buffer.len() {
        let read = reader
            .read(&mut buffer[filled..])
            .await
            .map_err(NetError::Io)?;
        if read == 0 {
            break;
        }
        filled += read;
    }
    Ok(filled)
}

/// Resolve `host:port` the same way the CLI does.
pub fn parse_peer(input: &str) -> Result<PeerAddr, AddrError> {
    input.parse()
}
