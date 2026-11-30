//! Meshgate wire protocol.
//!
//! This crate owns the byte-level format shared by every platform. It has no
//! I/O and no platform dependencies so it can be fuzzed in isolation.
//!
//! The specification lives in `docs/protocol.md`; this code is the executable
//! source of truth.

pub mod control;
pub mod frame;

pub use control::{
    Accept, CAPABILITIES, ChunkAckEntry, ConflictPolicy, ControlMessage, ErrorCode, FileDone,
    Hello, MessageError, Offer, Platform, SessionDone, SessionResult,
};
pub use frame::{Frame, FrameError, FrameHeader, FrameType, HEADER_LEN, MAX_PAYLOAD_LEN};

/// Protocol version carried in `HELLO` / `HELLO_ACK`.
///
/// v2 (M2): data connections, `DATA_HELLO`, `CHUNK_ACK`, and the chunk layout
/// carried in `OFFER`.
pub const PROTOCOL_VERSION: u16 = 2;

/// mDNS service type used for discovery.
pub const MDNS_SERVICE: &str = "_meshgate._tcp.local.";
