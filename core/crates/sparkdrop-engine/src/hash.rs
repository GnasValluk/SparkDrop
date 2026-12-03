//! Integrity primitives.
//!
//! A chunk is hashed with BLAKE3 and the 32-byte digest travels with the chunk.
//! The per-file digest is BLAKE3 over the *concatenated chunk hashes*, so the
//! receiver can verify a file without re-reading its contents.

/// Length of a BLAKE3 digest in bytes.
pub const HASH_LEN: usize = 32;

/// Hash a single chunk payload.
#[must_use]
pub fn chunk_hash(data: &[u8]) -> [u8; HASH_LEN] {
    *blake3::hash(data).as_bytes()
}

/// Hash a byte range without copying it into a temporary buffer.
pub fn chunk_hash_reader<R: std::io::Read>(
    reader: &mut R,
    buffer: &mut [u8],
) -> std::io::Result<Option<([u8; HASH_LEN], usize)>> {
    let read = read_full(reader, buffer)?;
    if read == 0 {
        return Ok(None);
    }
    Ok(Some((chunk_hash(&buffer[..read]), read)))
}

/// File digest from chunk hashes already in transfer order.
#[must_use]
pub fn file_digest_from_chunk_hashes(
    hashes: impl IntoIterator<Item = [u8; HASH_LEN]>,
) -> [u8; HASH_LEN] {
    let mut hasher = blake3::Hasher::new();
    for hash in hashes {
        hasher.update(&hash);
    }
    *hasher.finalize().as_bytes()
}

/// Compute the file digest of a file on disk, chunking it in `chunk_size`
/// blocks. Used by tests and future verification passes.
pub fn file_digest(path: &std::path::Path, chunk_size: usize) -> std::io::Result<[u8; HASH_LEN]> {
    let mut file = std::fs::File::open(path)?;
    let mut buffer = vec![0_u8; chunk_size.max(1)];
    let mut hashes = Vec::new();
    while let Some((hash, _)) = chunk_hash_reader(&mut file, &mut buffer)? {
        hashes.push(hash);
    }
    Ok(file_digest_from_chunk_hashes(hashes))
}

fn read_full<R: std::io::Read>(reader: &mut R, buffer: &mut [u8]) -> std::io::Result<usize> {
    let mut filled = 0;
    while filled < buffer.len() {
        match reader.read(&mut buffer[filled..])? {
            0 => break,
            read => filled += read,
        }
    }
    Ok(filled)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn empty_file_digest_is_blake3_of_nothing() {
        let digest = file_digest_from_chunk_hashes(std::iter::empty());
        assert_eq!(digest, *blake3::hash(b"").as_bytes());
    }

    #[test]
    fn digest_covers_chunk_order() {
        let a = chunk_hash(b"a");
        let b = chunk_hash(b"b");
        assert_ne!(
            file_digest_from_chunk_hashes([a, b]),
            file_digest_from_chunk_hashes([b, a])
        );
    }

    #[test]
    fn file_digest_matches_streamed_hashes() {
        let dir = tempfile::tempdir().expect("temp dir");
        let path = dir.path().join("payload.bin");
        let mut file = std::fs::File::create(&path).expect("create");
        let data: Vec<u8> = (0..10_000).map(|index| (index % 251) as u8).collect();
        file.write_all(&data).expect("write");
        drop(file);

        let expected: Vec<[u8; HASH_LEN]> = data.chunks(4096).map(chunk_hash).collect();
        assert_eq!(
            file_digest(&path, 4096).expect("digest"),
            file_digest_from_chunk_hashes(expected)
        );
    }
}
