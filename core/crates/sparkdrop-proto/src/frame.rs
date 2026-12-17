//! Binary frame layout.
//!
//! ```text
//! Header (20 bytes, little-endian)
//! type u8 | flags u8 | reserved u16 | file_id u32 | offset u64 | payload_len u32
//! ```
//!
//! Every data connection carries a sequence of these frames. Parsing is
//! defensive: lengths are validated before any allocation, and unknown frame
//! types are rejected for the current protocol version.

use thiserror::Error;

/// Size of a frame header in bytes.
pub const HEADER_LEN: usize = 20;

/// Hard ceiling for a single frame payload: 16 MiB of data + 64 bytes of
/// per-chunk metadata (e.g. the BLAKE3 digest).
pub const MAX_PAYLOAD_LEN: usize = 16 * 1024 * 1024 + 64;

/// Frame discriminants from `docs/protocol.md` §4.4.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum FrameType {
    Hello = 0x01,
    Offer = 0x02,
    ManifestPage = 0x03,
    Chunk = 0x04,
    Batch = 0x05,
    ChunkAck = 0x06,
    FileDone = 0x07,
    Resume = 0x08,
    Pause = 0x09,
    Cancel = 0x0A,
    Error = 0x0B,
    Ping = 0x0C,
    SessionDone = 0x0D,
    /// Pairing handshake (`PAIR_REQUEST`, `PAIR_RESPONSE`, `PAIR_CONFIRM`).
    Pairing = 0x0E,
    /// Chat messages (`CHAT`, `CHAT_ACK`) on the control connection.
    Chat = 0x0F,
}

impl FrameType {
    /// Numeric discriminant written on the wire.
    #[must_use]
    pub const fn as_u8(self) -> u8 {
        self as u8
    }

    /// Parse a discriminant, rejecting values that are not part of v1.
    pub const fn from_u8(value: u8) -> Result<Self, FrameError> {
        match value {
            0x01 => Ok(Self::Hello),
            0x02 => Ok(Self::Offer),
            0x03 => Ok(Self::ManifestPage),
            0x04 => Ok(Self::Chunk),
            0x05 => Ok(Self::Batch),
            0x06 => Ok(Self::ChunkAck),
            0x07 => Ok(Self::FileDone),
            0x08 => Ok(Self::Resume),
            0x09 => Ok(Self::Pause),
            0x0A => Ok(Self::Cancel),
            0x0B => Ok(Self::Error),
            0x0C => Ok(Self::Ping),
            0x0D => Ok(Self::SessionDone),
            0x0E => Ok(Self::Pairing),
            0x0F => Ok(Self::Chat),
            other => Err(FrameError::UnknownType(other)),
        }
    }
}

/// Parsed 20-byte header. Kept separate from the payload so callers can apply
/// backpressure before reading the body.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FrameHeader {
    pub frame_type: FrameType,
    pub flags: u8,
    pub reserved: u16,
    pub file_id: u32,
    pub offset: u64,
    pub payload_len: u32,
}

impl FrameHeader {
    /// Validate and parse a header.
    pub fn parse(bytes: &[u8]) -> Result<Self, FrameError> {
        let bytes: &[u8; HEADER_LEN] = bytes
            .get(..HEADER_LEN)
            .and_then(|slice| slice.try_into().ok())
            .ok_or(FrameError::TruncatedHeader { got: bytes.len() })?;

        let frame_type = FrameType::from_u8(bytes[0])?;
        let flags = bytes[1];
        let reserved = u16::from_le_bytes([bytes[2], bytes[3]]);
        let file_id = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
        let offset = u64::from_le_bytes([
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15],
        ]);
        let payload_len = u32::from_le_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]);

        if payload_len as usize > MAX_PAYLOAD_LEN {
            return Err(FrameError::PayloadTooLarge {
                len: payload_len as usize,
            });
        }

        Ok(Self {
            frame_type,
            flags,
            reserved,
            file_id,
            offset,
            payload_len,
        })
    }

    /// Serialize this header.
    #[must_use]
    pub fn to_bytes(self) -> [u8; HEADER_LEN] {
        let mut out = [0_u8; HEADER_LEN];
        out[0] = self.frame_type.as_u8();
        out[1] = self.flags;
        out[2..4].copy_from_slice(&self.reserved.to_le_bytes());
        out[4..8].copy_from_slice(&self.file_id.to_le_bytes());
        out[8..16].copy_from_slice(&self.offset.to_le_bytes());
        out[16..20].copy_from_slice(&self.payload_len.to_le_bytes());
        out
    }
}

/// A complete frame: header plus owned payload.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub header: FrameHeader,
    pub payload: Vec<u8>,
}

impl Frame {
    /// Build a frame, checking the payload ceiling up front.
    pub fn new(
        frame_type: FrameType,
        flags: u8,
        file_id: u32,
        offset: u64,
        payload: Vec<u8>,
    ) -> Result<Self, FrameError> {
        if payload.len() > MAX_PAYLOAD_LEN {
            return Err(FrameError::PayloadTooLarge { len: payload.len() });
        }
        let payload_len = u32::try_from(payload.len())
            .map_err(|_| FrameError::PayloadTooLarge { len: payload.len() })?;
        Ok(Self {
            header: FrameHeader {
                frame_type,
                flags,
                reserved: 0,
                file_id,
                offset,
                payload_len,
            },
            payload,
        })
    }

    /// Encode header and payload into a contiguous buffer.
    #[must_use]
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(HEADER_LEN + self.payload.len());
        out.extend_from_slice(&self.header.to_bytes());
        out.extend_from_slice(&self.payload);
        out
    }

    /// Parse one complete frame. Rejects trailing bytes: the caller is
    /// responsible for framing the stream.
    pub fn parse(bytes: &[u8]) -> Result<Self, FrameError> {
        let header = FrameHeader::parse(bytes)?;
        let expected = HEADER_LEN.checked_add(header.payload_len as usize).ok_or(
            FrameError::PayloadTooLarge {
                len: header.payload_len as usize,
            },
        )?;
        if bytes.len() != expected {
            return Err(FrameError::LengthMismatch {
                expected,
                got: bytes.len(),
            });
        }
        Ok(Self {
            header,
            payload: bytes[HEADER_LEN..].to_vec(),
        })
    }
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum FrameError {
    #[error("truncated frame header: got {got} bytes, need {HEADER_LEN}")]
    TruncatedHeader { got: usize },

    #[error("unknown frame type 0x{0:02X}")]
    UnknownType(u8),

    #[error("payload length {len} exceeds the {MAX_PAYLOAD_LEN} byte limit")]
    PayloadTooLarge { len: usize },

    #[error("frame length mismatch: expected {expected} bytes, got {got}")]
    LengthMismatch { expected: usize, got: usize },
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn header_roundtrip() {
        let frame = Frame::new(
            FrameType::Chunk,
            0b1010_0001,
            7,
            4 * 1024 * 1024,
            vec![9; 32],
        )
        .expect("valid frame");
        let bytes = frame.to_bytes();
        let parsed = Frame::parse(&bytes).expect("roundtrip");
        assert_eq!(parsed, frame);
        assert_eq!(parsed.header.payload_len, 32);
    }

    #[test]
    fn all_frame_types_roundtrip() {
        for value in 0x01..=0x0F {
            let parsed = FrameType::from_u8(value).expect("known type");
            assert_eq!(parsed.as_u8(), value);
        }
    }

    #[test]
    fn unknown_type_is_rejected() {
        let mut bytes = [0_u8; HEADER_LEN];
        bytes[0] = 0x7F;
        assert_eq!(
            FrameHeader::parse(&bytes),
            Err(FrameError::UnknownType(0x7F))
        );
    }

    #[test]
    fn oversized_payload_is_rejected_before_allocation() {
        let mut bytes = [0_u8; HEADER_LEN];
        bytes[0] = FrameType::Chunk.as_u8();
        bytes[16..20].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(matches!(
            FrameHeader::parse(&bytes),
            Err(FrameError::PayloadTooLarge { .. })
        ));
    }

    #[test]
    fn truncated_header_is_rejected() {
        let bytes = [0_u8; 4];
        assert_eq!(
            FrameHeader::parse(&bytes),
            Err(FrameError::TruncatedHeader { got: 4 })
        );
    }

    #[test]
    fn trailing_bytes_are_rejected() {
        let frame = Frame::new(FrameType::Ping, 0, 0, 0, vec![]).expect("valid");
        let mut bytes = frame.to_bytes();
        bytes.push(0);
        assert!(matches!(
            Frame::parse(&bytes),
            Err(FrameError::LengthMismatch { .. })
        ));
    }

    #[test]
    fn max_payload_is_accepted() {
        let frame =
            Frame::new(FrameType::Chunk, 0, 1, 0, vec![0; MAX_PAYLOAD_LEN]).expect("at limit");
        assert_eq!(frame.payload.len(), MAX_PAYLOAD_LEN);
    }
}
