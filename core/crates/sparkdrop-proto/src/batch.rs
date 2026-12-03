//! `BATCH` payload codec (`plan.md` §4.8).
//!
//! A batch packs many small files into one data frame. The layout is:
//!
//! ```text
//! u32 count
//! { u32 file_id, u32 len, u8[32] hash } × count
//! u8[] concatenated file data in the same order
//! ```
//!
//! The manifest already names every file, so the batch only carries ids,
//! lengths, per-file BLAKE3 hashes and the bytes themselves. Parsing is
//! defensive: the count, the header length and the total data length are all
//! checked before any slice is handed out.

use thiserror::Error;

/// Largest amount of file data a single batch may carry. Kept at 4 MiB so it
/// fits the smallest per-connection in-flight window (2 × 2 MiB on mobile).
pub const MAX_BATCH_BYTES: usize = 4 * 1024 * 1024;

/// Largest number of files a single batch may carry. Bounds header memory and
/// the number of acknowledgements produced by one frame.
pub const MAX_BATCH_FILES: usize = 4096;

/// Size of one entry in the batch header.
pub const BATCH_ENTRY_LEN: usize = 4 + 4 + 32;

/// One file inside a batch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BatchEntry {
    pub file_id: u32,
    /// Number of data bytes for this file.
    pub len: u32,
    /// BLAKE3 digest of the file data.
    pub hash: [u8; 32],
}

/// Encode a batch payload from header entries and concatenated data.
pub fn encode_batch(entries: &[BatchEntry], data: &[u8]) -> Result<Vec<u8>, BatchError> {
    if entries.len() > MAX_BATCH_FILES {
        return Err(BatchError::TooManyFiles(entries.len()));
    }
    if data.len() > MAX_BATCH_BYTES {
        return Err(BatchError::TooLarge(data.len()));
    }
    let expected: usize = entries.iter().map(|entry| entry.len as usize).sum();
    if expected != data.len() {
        return Err(BatchError::LengthMismatch {
            declared: expected,
            actual: data.len(),
        });
    }
    let mut out = Vec::with_capacity(4 + entries.len() * BATCH_ENTRY_LEN + data.len());
    out.extend_from_slice(&(entries.len() as u32).to_le_bytes());
    for entry in entries {
        out.extend_from_slice(&entry.file_id.to_le_bytes());
        out.extend_from_slice(&entry.len.to_le_bytes());
        out.extend_from_slice(&entry.hash);
    }
    out.extend_from_slice(data);
    Ok(out)
}

/// Parse a batch payload. Returns the entries and the data slice; the caller
/// validates ids against the manifest and hashes against the data.
pub fn decode_batch(payload: &[u8]) -> Result<(Vec<BatchEntry>, &[u8]), BatchError> {
    let count = read_u32(payload, 0)? as usize;
    if count > MAX_BATCH_FILES {
        return Err(BatchError::TooManyFiles(count));
    }
    let header_len = 4 + count * BATCH_ENTRY_LEN;
    let header = payload
        .get(..header_len)
        .ok_or(BatchError::Truncated { need: header_len })?;

    let mut entries = Vec::with_capacity(count);
    let mut total = 0_usize;
    for index in 0..count {
        let base = 4 + index * BATCH_ENTRY_LEN;
        let file_id = u32::from_le_bytes(header[base..base + 4].try_into().expect("4 bytes"));
        let len = u32::from_le_bytes(header[base + 4..base + 8].try_into().expect("4 bytes"));
        let mut hash = [0_u8; 32];
        hash.copy_from_slice(&header[base + 8..base + 8 + 32]);
        total = total
            .checked_add(len as usize)
            .ok_or(BatchError::TooLarge(usize::MAX))?;
        if total > MAX_BATCH_BYTES {
            return Err(BatchError::TooLarge(total));
        }
        entries.push(BatchEntry { file_id, len, hash });
    }

    let data = payload
        .get(header_len..)
        .ok_or(BatchError::Truncated { need: header_len })?;
    if data.len() != total {
        return Err(BatchError::LengthMismatch {
            declared: total,
            actual: data.len(),
        });
    }
    Ok((entries, data))
}

fn read_u32(bytes: &[u8], offset: usize) -> Result<u32, BatchError> {
    bytes
        .get(offset..offset + 4)
        .and_then(|slice| slice.try_into().ok())
        .map(u32::from_le_bytes)
        .ok_or(BatchError::Truncated { need: offset + 4 })
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum BatchError {
    #[error("batch has too many files: {0}")]
    TooManyFiles(usize),
    #[error("batch data is too large: {0} bytes")]
    TooLarge(usize),
    #[error("batch payload is truncated: need at least {need} bytes")]
    Truncated { need: usize },
    #[error("batch length mismatch: header declares {declared} bytes, got {actual}")]
    LengthMismatch { declared: usize, actual: usize },
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hash(byte: u8) -> [u8; 32] {
        [byte; 32]
    }

    #[test]
    fn batch_roundtrip() {
        let entries = [
            BatchEntry {
                file_id: 4,
                len: 3,
                hash: hash(1),
            },
            BatchEntry {
                file_id: 9,
                len: 0,
                hash: hash(2),
            },
        ];
        let payload = encode_batch(&entries, b"abc").expect("encode");
        let (decoded, data) = decode_batch(&payload).expect("decode");
        assert_eq!(decoded, entries);
        assert_eq!(data, b"abc");
    }

    #[test]
    fn rejects_truncated_header() {
        let payload = [1_u8, 0, 0, 0];
        assert!(matches!(
            decode_batch(&payload),
            Err(BatchError::Truncated { .. })
        ));
    }

    #[test]
    fn rejects_data_length_mismatch() {
        let entries = [BatchEntry {
            file_id: 1,
            len: 5,
            hash: hash(0),
        }];
        let payload = encode_batch(&entries, b"abcde").expect("encode");
        assert!(matches!(
            decode_batch(&payload[..payload.len() - 1]),
            Err(BatchError::LengthMismatch { .. })
        ));
    }

    #[test]
    fn rejects_too_many_files() {
        let entries = vec![
            BatchEntry {
                file_id: 1,
                len: 0,
                hash: hash(0),
            };
            MAX_BATCH_FILES + 1
        ];
        assert!(matches!(
            encode_batch(&entries, b""),
            Err(BatchError::TooManyFiles(_))
        ));
    }
}
