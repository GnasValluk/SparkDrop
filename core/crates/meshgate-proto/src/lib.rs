//! Meshgate wire protocol.
//!
//! This crate owns the byte-level format shared by every platform. It has no
//! I/O and no platform dependencies so it can be fuzzed in isolation.
//!
//! The specification lives in `docs/protocol.md`; this code is the executable
//! source of truth.

pub mod frame;

pub use frame::{Frame, FrameError, FrameType, HEADER_LEN, MAX_PAYLOAD_LEN};

/// Protocol version carried in `HELLO` / `HELLO_ACK`.
pub const PROTOCOL_VERSION: u16 = 1;

/// mDNS service type used for discovery.
pub const MDNS_SERVICE: &str = "_meshgate._tcp.local.";
