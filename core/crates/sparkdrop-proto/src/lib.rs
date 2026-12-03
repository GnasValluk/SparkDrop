//! SparkDrop wire protocol.
//!
//! This crate owns the byte-level format shared by every platform. It has no
//! I/O and no platform dependencies so it can be fuzzed in isolation.
//!
//! The specification lives in `docs/protocol.md`; this code is the executable
//! source of truth.

pub mod batch;
pub mod control;
pub mod frame;

pub use batch::{
    BATCH_ENTRY_LEN, BatchEntry, BatchError, MAX_BATCH_BYTES, MAX_BATCH_FILES, decode_batch,
    encode_batch,
};
pub use control::{
    Accept, CAPABILITIES, ChunkAckEntry, ConflictPolicy, ControlMessage, ErrorCode, FileDone,
    Hello, MAX_MANIFEST_ITEMS, MAX_MANIFEST_PAGE, MAX_RESUME_PAGE, ManifestEntry,
    ManifestEntryKind, ManifestPage, MessageError, Offer, PairRequest, PairResponse, Platform,
    ResumeEntry, ResumeQuery, ResumeStatePage, SessionDone, SessionResult,
};
pub use frame::{Frame, FrameError, FrameHeader, FrameType, HEADER_LEN, MAX_PAYLOAD_LEN};

/// Protocol version carried in `HELLO` / `HELLO_ACK`.
///
/// v5 (M5): discovery metadata and the PIN/QR pairing handshake.
/// v4 (M4): durable resume with `RESUME_QUERY` / `RESUME_STATE`, session ids,
/// pause/cancel control and the `CAP_RESUME` capability.
pub const PROTOCOL_VERSION: u16 = 5;

/// mDNS service type used for discovery.
pub const MDNS_SERVICE: &str = "_sparkdrop._tcp.local.";
