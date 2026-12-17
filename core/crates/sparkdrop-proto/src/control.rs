//! Control-plane messages carried by the frame types in [`crate::frame`].
//!
//! Control payloads are `postcard`-encoded (compact, no schema at runtime, easy
//! to fuzz). The layout mirrors `docs/protocol.md` §3–§7. This is still the v1
//! draft: adding a variant is compatible only while both peers advertise the
//! matching capability, so keep [`PROTOCOL_VERSION`](crate::PROTOCOL_VERSION)
//! and the capability flags in sync with the document.

use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::frame::FrameType;

/// Capability: receiver batches small files.
pub const CAP_BATCH: u32 = 0x0001;
/// Capability: zstd compression for chunks and manifest pages.
pub const CAP_ZSTD: u32 = 0x0002;
/// Capability: durable resume after reconnect or restart.
pub const CAP_RESUME: u32 = 0x0004;
/// Capability: adaptive thread count.
pub const CAP_ADAPTIVE_THREADS: u32 = 0x0008;
/// Capability: QR-assisted pairing.
pub const CAP_QR_PAIRING: u32 = 0x0010;
/// Capability: PIN/QR pairing handshake and trust-store integration.
pub const CAP_PAIRING: u32 = 0x0020;
/// Capability: bidirectional chat messages on the control connection (v6).
pub const CAP_CHAT: u32 = 0x0040;

/// Capabilities implemented by this build.
pub const CAPABILITIES: u32 =
    CAP_BATCH | CAP_ADAPTIVE_THREADS | CAP_RESUME | CAP_QR_PAIRING | CAP_PAIRING | CAP_CHAT;

/// Largest manifest page accepted from a peer. Keeping pages small bounds the
/// control frame and lets the receiver apply limits incrementally.
pub const MAX_MANIFEST_PAGE: usize = 1000;

/// Largest number of files in one `RESUME_STATE` page. Resume state is paged so
/// a million-file session never needs one giant control frame.
pub const MAX_RESUME_PAGE: usize = 4096;

/// Largest number of manifest entries in one session (`plan.md` §4.5).
pub const MAX_MANIFEST_ITEMS: u64 = 5_000_000;

/// Device form factor advertised in [`Hello`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Platform {
    Windows,
    Macos,
    Android,
    Ios,
    Unknown,
}

/// Handshake payload (`HELLO` and `HELLO_ACK`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Hello {
    /// Highest protocol version supported by the sender.
    pub version: u16,
    /// Lowest protocol version the sender is willing to speak.
    pub min_supported: u16,
    /// Bitmask of [`CAP_*`] flags.
    pub capabilities: u32,
    pub platform: Platform,
    pub name: String,
    /// SHA-256 of the peer certificate in DER form.
    pub fingerprint: [u8; 32],
    /// First 16 bytes of `fingerprint`.
    pub device_id: [u8; 16],
}

/// Offer summary. The file list follows in paged [`ManifestPage`] messages.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Offer {
    /// Stable identifier of this transfer, reused by every resume attempt.
    pub session_id: [u8; 16],
    /// True when the sender wants to continue an existing session.
    pub resume: bool,
    pub session_name: String,
    /// True while the sender is still scanning a directory.
    pub scanning: bool,
    /// Best-effort total size; `0` when the sender has not scanned yet.
    pub estimated_bytes: u64,
    /// Best-effort item count; `0` when the sender has not scanned yet.
    pub estimated_items: u64,
}

/// Kind of manifest entry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ManifestEntryKind {
    File,
    Dir,
}

/// One file or directory in the session manifest (`plan.md` §4.5).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ManifestEntry {
    /// Session-wide identifier, assigned in manifest order.
    pub file_id: u32,
    /// Normalized path relative to the receive root, using `/`.
    pub rel_path: String,
    pub kind: ManifestEntryKind,
    /// File size in bytes; `0` for directories.
    pub size: u64,
    /// Unix mtime in seconds, or `0` when unknown.
    pub mtime: i64,
    /// Bytes per chunk; `0` for directories, empty files and batched files.
    pub chunk_size: u32,
    /// Batch this file belongs to, or `0` for a standalone chunked file.
    pub batch_id: u32,
}

/// One page of the session manifest. `last` marks the final page.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ManifestPage {
    pub entries: Vec<ManifestEntry>,
    pub last: bool,
}

/// Conflict policy requested by the receiver.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ConflictPolicy {
    Ask,
    Skip,
    Overwrite,
    Rename,
    SkipIdentical,
}

/// Receiver acceptance (`ACCEPT`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Accept {
    /// Token that M2 data connections must present. Unused in M1.
    pub session_token: [u8; 32],
    /// Echoes [`Offer::session_id`] so a stale resume cannot attach by mistake.
    pub session_id: [u8; 16],
    pub conflict_policy: ConflictPolicy,
}

/// Sender asks the receiver which chunks survived a disconnect (`RESUME_QUERY`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResumeQuery {
    pub session_id: [u8; 16],
}

/// Per-file resume information. Multi-chunk files carry a bitmap plus the
/// BLAKE3 hash of every chunk already written; completed files carry the final
/// digest so the sender can rebuild the session digest without re-reading.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResumeEntry {
    pub file_id: u32,
    pub completed: bool,
    /// Final file digest when `completed` is true.
    pub digest: Option<[u8; 32]>,
    /// One bit per chunk, least-significant bit first. Empty for files that are
    /// batched, empty or fit in a single chunk.
    pub chunks: Vec<u8>,
    /// Hash for each chunk index; `[0; 32]` marks a chunk that is not present.
    pub hashes: Vec<[u8; 32]>,
}

/// One page of receiver resume state (`RESUME_STATE`). `last` ends the stream.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResumeStatePage {
    pub session_id: [u8; 16],
    pub entries: Vec<ResumeEntry>,
    pub last: bool,
}

/// First pairing message (`PAIR_REQUEST`). The sender proves knowledge of the
/// receiver's one-time secret either by scanning the QR `token` or by typing
/// the short `pin` shown on the receiver.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairRequest {
    pub pin: Option<String>,
    pub token: Option<[u8; 32]>,
}

/// Response to [`PairRequest`] (`PAIR_RESPONSE`). `sas` is the 6-digit short
/// authentication string both users compare out of band.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairResponse {
    pub accepted: bool,
    pub code: ErrorCode,
    pub message: String,
    pub sas: u32,
}

/// One file sent alongside a chat message. The attachment bytes travel over a
/// normal transfer; this descriptor only records what the message references
/// so both devices render the same media card.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChatAttachment {
    /// Display name of the attached file.
    pub name: String,
    /// File size in bytes.
    pub size: u64,
    /// Media kind (`image`, `video`, `audio`, `file`).
    pub kind: String,
    /// Session id of the transfer that carried the bytes, when known.
    pub transfer_id: String,
}

/// A chat message delivered over the control connection after `HELLO_ACK`
/// (v6). Message ids are generated by the sender so retries deduplicate.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChatMessage {
    pub message_id: [u8; 16],
    /// Unix milliseconds when the sender created the message.
    pub sent_at: i64,
    pub text: String,
    pub attachments: Vec<ChatAttachment>,
}

/// Sender's per-file completion proof.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileDone {
    pub file_id: u32,
    /// BLAKE3 over the concatenated chunk hashes, in chunk order.
    pub digest: [u8; 32],
}

/// Sender session summary (`SESSION_DONE`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionDone {
    /// Number of regular files offered.
    pub files: u64,
    /// Total offered file bytes.
    pub bytes: u64,
    /// Files the receiver said it would skip.
    pub skipped_files: u64,
    /// Bytes belonging to skipped files.
    pub skipped_bytes: u64,
}

/// One acknowledged chunk (`CHUNK_ACK`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChunkAckEntry {
    pub file_id: u32,
    /// Byte offset of the chunk inside the file.
    pub offset: u64,
    /// Number of data bytes in the chunk (the hash is not counted).
    pub len: u32,
}

/// Receiver summary (`SESSION_RESULT`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionResult {
    /// Number of files written.
    pub files: u64,
    /// Bytes written.
    pub bytes: u64,
    /// Files skipped because they already existed.
    pub skipped_files: u64,
    /// Bytes belonging to skipped files.
    pub skipped_bytes: u64,
    /// BLAKE3 over every file digest in manifest order.
    pub digest: [u8; 32],
    pub elapsed_ms: u64,
}

/// Standard wire error codes from `docs/protocol.md` §7.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ErrorCode(pub u16);

impl ErrorCode {
    pub const REJECTED: Self = Self(1);
    pub const VERSION_MISMATCH: Self = Self(2);
    pub const AUTH_FAILED: Self = Self(3);
    pub const DISK_FULL: Self = Self(4);
    pub const PATH_INVALID: Self = Self(5);
    pub const LIMIT_EXCEEDED: Self = Self(6);
    pub const HASH_MISMATCH: Self = Self(7);
    pub const IO_ERROR: Self = Self(8);
    pub const CANCELLED: Self = Self(9);
    pub const TIMEOUT: Self = Self(10);
}

impl std::fmt::Display for ErrorCode {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let name = match *self {
            Self::REJECTED => "REJECTED",
            Self::VERSION_MISMATCH => "VERSION_MISMATCH",
            Self::AUTH_FAILED => "AUTH_FAILED",
            Self::DISK_FULL => "DISK_FULL",
            Self::PATH_INVALID => "PATH_INVALID",
            Self::LIMIT_EXCEEDED => "LIMIT_EXCEEDED",
            Self::HASH_MISMATCH => "HASH_MISMATCH",
            Self::IO_ERROR => "IO_ERROR",
            Self::CANCELLED => "CANCELLED",
            Self::TIMEOUT => "TIMEOUT",
            _ => return write!(f, "ERROR_{}", self.0),
        };
        f.write_str(name)
    }
}

/// A control-plane message. Variant order is part of the postcard encoding;
/// append new variants instead of reordering existing ones.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ControlMessage {
    Hello(Hello),
    HelloAck(Hello),
    /// First message on a data connection: proves the sender saw `ACCEPT`.
    DataHello {
        session_token: [u8; 32],
    },
    DataReady,
    Offer(Offer),
    Accept(Accept),
    Reject {
        code: ErrorCode,
        message: String,
    },
    ManifestPage(ManifestPage),
    FileDone(FileDone),
    /// Coalesced acknowledgements for chunks written by the receiver.
    ChunkAck {
        acks: Vec<ChunkAckEntry>,
    },
    SessionDone(SessionDone),
    SessionResult(SessionResult),
    Pause {
        session_id: String,
    },
    Resume {
        session_id: String,
    },
    Cancel {
        reason: String,
    },
    Error {
        code: ErrorCode,
        message: String,
    },
    Ping {
        nonce: u64,
    },
    Pong {
        nonce: u64,
    },
    /// Completion proofs for every file in one batch. Appended in v3 to avoid
    /// one control frame per tiny file.
    FilesDone {
        files: Vec<FileDone>,
    },
    /// Sender asks for the durable state of a previous attempt (v4).
    ResumeQuery(ResumeQuery),
    /// Receiver answers [`ControlMessage::ResumeQuery`] page by page (v4).
    ResumeStatePage(ResumeStatePage),
    /// Client proves the one-time pairing secret (v5).
    PairRequest(PairRequest),
    /// Server accepts or rejects [`ControlMessage::PairRequest`] (v5).
    PairResponse(PairResponse),
    /// Each side confirms that the displayed SAS matches (v5).
    PairConfirm {
        sas_ok: bool,
    },
    /// Client asks the receiver to read `bytes` raw payload bytes that follow
    /// this frame. Used by the diagnostics throughput probe (v5).
    Probe {
        nonce: u64,
        bytes: u64,
    },
    /// Receiver confirms it consumed the probe payload (v5).
    ProbeAck {
        nonce: u64,
    },
    /// One chat message on an authenticated control connection (v6).
    Chat(ChatMessage),
    /// Receiver persisted [`ControlMessage::Chat`] (v6).
    ChatAck {
        message_id: [u8; 16],
    },
}

impl ControlMessage {
    /// Frame type used to carry this message.
    #[must_use]
    pub const fn frame_type(&self) -> FrameType {
        match self {
            Self::Hello(_) | Self::HelloAck(_) | Self::DataHello { .. } | Self::DataReady => {
                FrameType::Hello
            }
            Self::Offer(_) | Self::Accept(_) | Self::Reject { .. } => FrameType::Offer,
            Self::ManifestPage(_) => FrameType::ManifestPage,
            Self::FileDone(_) | Self::FilesDone { .. } => FrameType::FileDone,
            Self::ChunkAck { .. } => FrameType::ChunkAck,
            Self::SessionDone(_) | Self::SessionResult(_) => FrameType::SessionDone,
            Self::Pause { .. } | Self::Resume { .. } => FrameType::Pause,
            Self::ResumeQuery(_) | Self::ResumeStatePage(_) => FrameType::Resume,
            Self::PairRequest(_) | Self::PairResponse(_) | Self::PairConfirm { .. } => {
                FrameType::Pairing
            }
            Self::Cancel { .. } => FrameType::Cancel,
            Self::Error { .. } => FrameType::Error,
            Self::Ping { .. } | Self::Pong { .. } | Self::Probe { .. } | Self::ProbeAck { .. } => {
                FrameType::Ping
            }
            Self::Chat(_) | Self::ChatAck { .. } => FrameType::Chat,
        }
    }

    /// Encode the message for a frame payload.
    pub fn encode(&self) -> Result<Vec<u8>, MessageError> {
        postcard::to_allocvec(self).map_err(MessageError::Encode)
    }

    /// Decode a frame payload produced by [`Self::encode`].
    pub fn decode(bytes: &[u8]) -> Result<Self, MessageError> {
        postcard::from_bytes(bytes).map_err(MessageError::Decode)
    }
}

#[derive(Debug, Error)]
pub enum MessageError {
    #[error("failed to encode control message: {0}")]
    Encode(postcard::Error),
    #[error("failed to decode control message: {0}")]
    Decode(postcard::Error),
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hello(name: &str) -> Hello {
        Hello {
            version: crate::PROTOCOL_VERSION,
            min_supported: 1,
            capabilities: CAPABILITIES,
            platform: Platform::Windows,
            name: name.to_owned(),
            fingerprint: [0xAB; 32],
            device_id: [0xCD; 16],
        }
    }

    fn sample_messages() -> Vec<ControlMessage> {
        vec![
            ControlMessage::Hello(hello("laptop")),
            ControlMessage::HelloAck(hello("phone")),
            ControlMessage::DataHello {
                session_token: [3; 32],
            },
            ControlMessage::DataReady,
            ControlMessage::Offer(Offer {
                session_id: [2; 16],
                resume: false,
                session_name: "photos".into(),
                scanning: false,
                estimated_bytes: 42,
                estimated_items: 1,
            }),
            ControlMessage::Accept(Accept {
                session_token: [7; 32],
                session_id: [2; 16],
                conflict_policy: ConflictPolicy::Overwrite,
            }),
            ControlMessage::Reject {
                code: ErrorCode::REJECTED,
                message: "no thanks".into(),
            },
            ControlMessage::ManifestPage(ManifestPage {
                entries: vec![ManifestEntry {
                    file_id: 1,
                    rel_path: "photos/photo.jpg".into(),
                    kind: ManifestEntryKind::File,
                    size: 42,
                    mtime: 1_700_000_000,
                    chunk_size: 4,
                    batch_id: 0,
                }],
                last: true,
            }),
            ControlMessage::FileDone(FileDone {
                file_id: 1,
                digest: [9; 32],
            }),
            ControlMessage::ChunkAck {
                acks: vec![ChunkAckEntry {
                    file_id: 1,
                    offset: 0,
                    len: 4,
                }],
            },
            ControlMessage::SessionDone(SessionDone {
                files: 1,
                bytes: 42,
                skipped_files: 0,
                skipped_bytes: 0,
            }),
            ControlMessage::SessionResult(SessionResult {
                files: 1,
                bytes: 42,
                skipped_files: 0,
                skipped_bytes: 0,
                digest: [4; 32],
                elapsed_ms: 5,
            }),
            ControlMessage::Pause {
                session_id: "s-1".into(),
            },
            ControlMessage::Resume {
                session_id: "s-1".into(),
            },
            ControlMessage::Cancel {
                reason: "user".into(),
            },
            ControlMessage::Error {
                code: ErrorCode::IO_ERROR,
                message: "disk".into(),
            },
            ControlMessage::Ping { nonce: 1 },
            ControlMessage::Pong { nonce: 1 },
            ControlMessage::Probe {
                nonce: 2,
                bytes: 4096,
            },
            ControlMessage::ProbeAck { nonce: 2 },
            ControlMessage::FilesDone {
                files: vec![FileDone {
                    file_id: 2,
                    digest: [5; 32],
                }],
            },
            ControlMessage::ResumeQuery(ResumeQuery {
                session_id: [2; 16],
            }),
            ControlMessage::ResumeStatePage(ResumeStatePage {
                session_id: [2; 16],
                entries: vec![ResumeEntry {
                    file_id: 1,
                    completed: false,
                    digest: None,
                    chunks: vec![0b0000_0101],
                    hashes: vec![[1; 32], [0; 32], [3; 32]],
                }],
                last: true,
            }),
            ControlMessage::PairRequest(PairRequest {
                pin: Some("123456".into()),
                token: Some([6; 32]),
            }),
            ControlMessage::PairResponse(PairResponse {
                accepted: true,
                code: ErrorCode::REJECTED,
                message: "ok".into(),
                sas: 123_456,
            }),
            ControlMessage::PairConfirm { sas_ok: true },
            ControlMessage::Chat(ChatMessage {
                message_id: [7; 16],
                sent_at: 1_700_000_000_000,
                text: "xin chào".into(),
                attachments: vec![ChatAttachment {
                    name: "photo.jpg".into(),
                    size: 42,
                    kind: "image".into(),
                    transfer_id: "s-1".into(),
                }],
            }),
            ControlMessage::ChatAck {
                message_id: [7; 16],
            },
        ]
    }

    #[test]
    fn control_messages_roundtrip() {
        for message in sample_messages() {
            let bytes = message.encode().expect("encode");
            let decoded = ControlMessage::decode(&bytes).expect("decode");
            assert_eq!(decoded, message);
        }
    }

    #[test]
    fn every_message_has_a_frame_type() {
        for message in sample_messages() {
            let frame_type = message.frame_type();
            assert_eq!(FrameType::from_u8(frame_type.as_u8()), Ok(frame_type));
        }
    }

    #[test]
    fn truncated_payload_is_rejected() {
        let bytes = ControlMessage::Hello(hello("laptop"))
            .encode()
            .expect("encode");
        assert!(matches!(
            ControlMessage::decode(&bytes[..bytes.len() / 2]),
            Err(MessageError::Decode(_))
        ));
    }
}
