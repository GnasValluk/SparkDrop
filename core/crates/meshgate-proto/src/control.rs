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

/// Capabilities implemented by this build. Resume lands in M4; do not
/// advertise it until the state machine exists.
pub const CAPABILITIES: u32 = CAP_ADAPTIVE_THREADS;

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

/// Offer summary. For v2/M2 the session carries exactly one file, so the
/// summary also names it; M3 replaces this with paged manifests.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Offer {
    pub session_name: String,
    /// True while the sender is still scanning.
    pub scanning: bool,
    pub estimated_bytes: u64,
    pub estimated_items: u64,
    /// Path of the single file relative to the receive root.
    pub rel_path: String,
    /// Unix mtime in seconds, or `0` when unknown.
    pub mtime: i64,
    /// Bytes per chunk. Chunks are contiguous and equal-sized except the last.
    pub chunk_size: u32,
    /// Number of chunks; `0` for an empty file.
    pub chunk_count: u64,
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
    pub conflict_policy: ConflictPolicy,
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
    pub files: u64,
    pub bytes: u64,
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
    pub files: u64,
    pub bytes: u64,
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
            Self::FileDone(_) => FrameType::FileDone,
            Self::ChunkAck { .. } => FrameType::ChunkAck,
            Self::SessionDone(_) | Self::SessionResult(_) => FrameType::SessionDone,
            Self::Pause { .. } | Self::Resume { .. } => FrameType::Pause,
            Self::Cancel { .. } => FrameType::Cancel,
            Self::Error { .. } => FrameType::Error,
            Self::Ping { .. } | Self::Pong { .. } => FrameType::Ping,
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
                session_name: "photos".into(),
                scanning: false,
                estimated_bytes: 42,
                estimated_items: 1,
                rel_path: "photo.jpg".into(),
                mtime: 1_700_000_000,
                chunk_size: 4,
                chunk_count: 11,
            }),
            ControlMessage::Accept(Accept {
                session_token: [7; 32],
                conflict_policy: ConflictPolicy::Overwrite,
            }),
            ControlMessage::Reject {
                code: ErrorCode::REJECTED,
                message: "no thanks".into(),
            },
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
            }),
            ControlMessage::SessionResult(SessionResult {
                files: 1,
                bytes: 42,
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
