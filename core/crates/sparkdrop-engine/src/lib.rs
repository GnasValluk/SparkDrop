//! Transfer engine: chunk sizing, integrity, path policy, scheduling and
//! resume state.
//!
//! M1 ships the pure building blocks: chunk sizing (`docs/protocol.md` §4.6),
//! BLAKE3 integrity rules, and the receive-side path policy. M2 adds the
//! scheduler and M4 adds durable resume.

pub mod hash;
pub mod paths;
pub mod scheduler;

pub use hash::{HASH_LEN, chunk_hash, file_digest, file_digest_from_chunk_hashes};
pub use paths::{PathError, part_path, safe_join, state_path, validate_rel_path};
pub use scheduler::{AdaptiveStreams, ChunkLayout, InFlight, StreamDecision};

/// Files smaller than this are batched together.
pub const BATCH_THRESHOLD: u64 = 256 * 1024;

/// Files at or above this size are split into fixed-size chunks.
pub const LARGE_FILE_THRESHOLD: u64 = 64 * 1024 * 1024;

/// Chunk size for large files on desktop platforms.
pub const DESKTOP_CHUNK: u32 = 4 * 1024 * 1024;

/// Chunk size for large files on mobile platforms.
pub const MOBILE_CHUNK: u32 = 2 * 1024 * 1024;

/// Device class, used to pick transfer parameters.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DeviceClass {
    Desktop,
    Mobile,
}

/// Chunk size for a file. Returns `0` when the file should be sent in a batch
/// (small files carry no per-file chunking).
#[must_use]
pub const fn chunk_size_for(file_size: u64, class: DeviceClass) -> u32 {
    if file_size < BATCH_THRESHOLD {
        0
    } else if file_size < LARGE_FILE_THRESHOLD {
        // Single chunk equal to the file; safe because the size is < 64 MiB.
        file_size as u32
    } else {
        match class {
            DeviceClass::Desktop => DESKTOP_CHUNK,
            DeviceClass::Mobile => MOBILE_CHUNK,
        }
    }
}

/// Number of chunks a file will be split into, or `0` for batched files.
#[must_use]
pub const fn chunk_count(file_size: u64, class: DeviceClass) -> u64 {
    let size = chunk_size_for(file_size, class) as u64;
    match file_size.checked_div(size) {
        Some(quotient) => quotient + if file_size % size == 0 { 0 } else { 1 },
        None => 0,
    }
}

/// Byte range `[start, end)` of a chunk.
#[must_use]
pub const fn chunk_range(file_size: u64, class: DeviceClass, index: u64) -> Option<(u64, u64)> {
    let size = chunk_size_for(file_size, class) as u64;
    if size == 0 {
        return None;
    }
    let start = index * size;
    if start >= file_size {
        return None;
    }
    let end = start + size;
    Some((start, if end < file_size { end } else { file_size }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn small_files_are_batched() {
        assert_eq!(chunk_size_for(4 * 1024, DeviceClass::Desktop), 0);
        assert_eq!(chunk_count(4 * 1024, DeviceClass::Desktop), 0);
        assert_eq!(chunk_range(4 * 1024, DeviceClass::Desktop, 0), None);
    }

    #[test]
    fn medium_files_use_a_single_chunk() {
        let size = 10 * 1024 * 1024;
        assert_eq!(chunk_size_for(size, DeviceClass::Desktop), size as u32);
        assert_eq!(chunk_count(size, DeviceClass::Desktop), 1);
        assert_eq!(chunk_range(size, DeviceClass::Desktop, 0), Some((0, size)));
    }

    #[test]
    fn large_files_use_platform_chunks() {
        let size = 100 * 1024 * 1024;
        assert_eq!(chunk_size_for(size, DeviceClass::Desktop), DESKTOP_CHUNK);
        assert_eq!(chunk_size_for(size, DeviceClass::Mobile), MOBILE_CHUNK);
        assert_eq!(chunk_count(size, DeviceClass::Desktop), 25);
        assert_eq!(chunk_count(size, DeviceClass::Mobile), 50);
    }

    #[test]
    fn last_chunk_is_short() {
        let size = 64 * 1024 * 1024 + 10;
        let index = chunk_count(size, DeviceClass::Desktop) - 1;
        assert_eq!(
            chunk_range(size, DeviceClass::Desktop, index),
            Some((64 * 1024 * 1024, size))
        );
    }

    #[test]
    fn chunk_index_out_of_range_returns_none() {
        let size = 100 * 1024 * 1024;
        assert_eq!(chunk_range(size, DeviceClass::Desktop, 25), None);
    }
}
