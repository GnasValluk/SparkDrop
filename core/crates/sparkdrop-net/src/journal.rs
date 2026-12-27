//! Durable receiver state for resume (`docs/protocol.md` §4.7).
//!
//! One append-only journal per session lives under
//! `<receive-root>/.sparkdrop-state/<session-id>.journal`. Each record is
//! length-prefixed and carries a BLAKE3 checksum, so a torn tail from a crash
//! is detected and ignored. Records are buffered and flushed every 32 records
//! or one second; disconnects, pauses and cancels force a flush.

use std::{
    collections::{BTreeMap, HashMap},
    fs::{File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};
use sparkdrop_proto::ErrorCode;

/// Stable identifier of one transfer attempt chain.
pub type SessionId = [u8; 16];

const MAGIC: &[u8; 6] = b"MGSJ1\0";
const HEADER_LEN: usize = MAGIC.len() + 16;
const HASH_LEN: usize = 32;
const FLUSH_RECORDS: usize = 32;
const FLUSH_INTERVAL: Duration = Duration::from_secs(1);

/// Directory (inside the receive root) that holds session journals.
pub const STATE_DIR: &str = ".sparkdrop-state";

/// One durable event. Variant order is part of the on-disk format; append new
/// variants instead of reordering.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum JournalRecord {
    /// The destination chosen for a file, recorded before any data arrives so a
    /// resume writes to the same path even if the conflict policy would rename.
    Target {
        file_id: u32,
        rel_path: String,
        rel_target: String,
        size: u64,
        chunk_size: u32,
        batch_id: u32,
        skip: bool,
    },
    /// One verified chunk of a chunked file.
    Chunk {
        file_id: u32,
        index: u32,
        hash: [u8; 32],
    },
    /// A file reached its final name and digest.
    FileComplete { file_id: u32, digest: [u8; 32] },
    /// Forget earlier chunks for a file whose part file disappeared.
    Reset { file_id: u32 },
}

/// Replayed journal contents.
#[derive(Debug, Clone, Default)]
pub struct JournalState {
    pub targets: HashMap<u32, TargetRecord>,
    pub chunks: HashMap<u32, BTreeMap<u32, [u8; 32]>>,
    pub completed: HashMap<u32, [u8; 32]>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TargetRecord {
    pub rel_path: String,
    pub rel_target: String,
    pub size: u64,
    pub chunk_size: u32,
    pub batch_id: u32,
    pub skip: bool,
}

impl JournalState {
    fn apply(&mut self, record: JournalRecord) {
        match record {
            JournalRecord::Target {
                file_id,
                rel_path,
                rel_target,
                size,
                chunk_size,
                batch_id,
                skip,
            } => {
                self.targets.insert(
                    file_id,
                    TargetRecord {
                        rel_path,
                        rel_target,
                        size,
                        chunk_size,
                        batch_id,
                        skip,
                    },
                );
            }
            JournalRecord::Chunk {
                file_id,
                index,
                hash,
            } => {
                self.chunks.entry(file_id).or_default().insert(index, hash);
            }
            JournalRecord::FileComplete { file_id, digest } => {
                self.completed.insert(file_id, digest);
            }
            JournalRecord::Reset { file_id } => {
                self.chunks.remove(&file_id);
                self.completed.remove(&file_id);
            }
        }
    }
}

/// Handle used by the receive state to append records and force flushes.
pub struct Journal {
    path: PathBuf,
    inner: Mutex<JournalInner>,
}

struct JournalInner {
    file: File,
    buffer: Vec<u8>,
    pending: usize,
    last_flush: Instant,
    failed: Option<String>,
}

impl std::fmt::Debug for Journal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Journal").field("path", &self.path).finish()
    }
}

impl Journal {
    /// Create a new journal for `session_id`, replacing any stale file.
    pub fn create(root: &Path, session_id: SessionId) -> io::Result<Self> {
        let path = journal_path(root, session_id);
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let mut file = OpenOptions::new()
            .create(true)
            .truncate(true)
            .read(true)
            .write(true)
            .open(&path)?;
        file.write_all(MAGIC)?;
        file.write_all(&session_id)?;
        file.sync_data()?;
        Ok(Self {
            path,
            inner: Mutex::new(JournalInner {
                file,
                buffer: Vec::new(),
                pending: 0,
                last_flush: Instant::now(),
                failed: None,
            }),
        })
    }

    /// Load an existing journal. Returns `Ok(None)` when it does not exist or
    /// its header belongs to another session.
    pub fn load(root: &Path, session_id: SessionId) -> io::Result<Option<JournalState>> {
        let path = journal_path(root, session_id);
        Ok(scan(&path, session_id)?.map(|(state, _)| state))
    }

    /// Open an existing journal for appending. A torn tail left by a crash is
    /// truncated first so new records stay reachable.
    pub fn open_append(root: &Path, session_id: SessionId) -> io::Result<Self> {
        let path = journal_path(root, session_id);
        let valid = scan(&path, session_id)?.map_or(HEADER_LEN as u64, |(_, valid)| valid);
        let file = OpenOptions::new().read(true).write(true).open(&path)?;
        file.set_len(valid)?;
        let mut file = file;
        std::io::Seek::seek(&mut file, std::io::SeekFrom::End(0))?;
        Ok(Self {
            path,
            inner: Mutex::new(JournalInner {
                file,
                buffer: Vec::new(),
                pending: 0,
                last_flush: Instant::now(),
                failed: None,
            }),
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Buffer one record. Flushes when 32 records or one second have passed.
    pub fn record(&self, record: &JournalRecord) -> Result<(), (ErrorCode, String)> {
        self.record_many(std::slice::from_ref(record))
    }

    /// Buffer several records with a single lock acquisition. `process_batch`
    /// uses this so a 1024-file batch does not take the journal mutex 1024
    /// times.
    pub fn record_many(&self, records: &[JournalRecord]) -> Result<(), (ErrorCode, String)> {
        if records.is_empty() {
            return Ok(());
        }
        let mut inner = self.inner.lock().expect("journal lock");
        if let Some(reason) = &inner.failed {
            return Err((ErrorCode::IO_ERROR, reason.clone()));
        }
        for record in records {
            let payload = postcard::to_allocvec(record)
                .map_err(|error| (ErrorCode::IO_ERROR, format!("journal encode: {error}")))?;
            let len = u32::try_from(payload.len())
                .map_err(|_| (ErrorCode::IO_ERROR, "journal record too large".to_owned()))?;
            inner.buffer.extend_from_slice(&len.to_le_bytes());
            inner.buffer.extend_from_slice(&payload);
            inner
                .buffer
                .extend_from_slice(blake3::hash(&payload).as_bytes());
            inner.pending += 1;
        }
        // Flush once per call rather than once per 32 records. A 1024-file
        // batch used to trigger 32 separate `sync_data` stalls in the middle
        // of receiving a single frame, which dominated small-file transfers
        // on slow flash storage.
        if inner.pending >= FLUSH_RECORDS || inner.last_flush.elapsed() >= FLUSH_INTERVAL {
            flush_locked(&mut inner).map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))?;
        }
        Ok(())
    }

    /// Force the buffered records to disk.
    pub fn flush(&self) -> Result<(), (ErrorCode, String)> {
        let mut inner = self.inner.lock().expect("journal lock");
        flush_locked(&mut inner).map_err(|error| (ErrorCode::IO_ERROR, error.to_string()))
    }

    /// Flush and delete the journal at the end of a successful session.
    pub fn remove(&self) -> io::Result<()> {
        {
            let mut inner = self.inner.lock().expect("journal lock");
            flush_locked(&mut inner)?;
        }
        std::fs::remove_file(&self.path)?;
        if let Some(parent) = self.path.parent() {
            let _ = std::fs::remove_dir(parent);
        }
        Ok(())
    }
}

/// Replay valid records and report the byte offset after the last one.
fn scan(path: &Path, session_id: SessionId) -> io::Result<Option<(JournalState, u64)>> {
    let mut file = match File::open(path) {
        Ok(file) => file,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error),
    };
    let mut header = [0_u8; HEADER_LEN];
    if file.read_exact(&mut header).is_err() {
        return Ok(None);
    }
    if &header[..MAGIC.len()] != MAGIC || header[MAGIC.len()..] != session_id {
        return Ok(None);
    }

    let mut state = JournalState::default();
    let mut valid = HEADER_LEN as u64;
    let mut length = [0_u8; 4];
    loop {
        match file.read_exact(&mut length) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::UnexpectedEof => break,
            Err(error) => return Err(error),
        }
        let len = u32::from_le_bytes(length) as usize;
        if len == 0 || len > 64 * 1024 * 1024 {
            break;
        }
        let mut payload = vec![0_u8; len];
        let mut checksum = [0_u8; HASH_LEN];
        if file.read_exact(&mut payload).is_err() || file.read_exact(&mut checksum).is_err() {
            break;
        }
        if *blake3::hash(&payload).as_bytes() != checksum {
            break;
        }
        match postcard::from_bytes::<JournalRecord>(&payload) {
            Ok(record) => state.apply(record),
            Err(_) => break,
        }
        valid += 4 + len as u64 + HASH_LEN as u64;
    }
    Ok(Some((state, valid)))
}

fn flush_locked(inner: &mut JournalInner) -> io::Result<()> {
    if inner.buffer.is_empty() {
        return Ok(());
    }
    if let Err(error) = inner.file.write_all(&inner.buffer) {
        inner.failed = Some(error.to_string());
        return Err(error);
    }
    if let Err(error) = inner.file.sync_data() {
        inner.failed = Some(error.to_string());
        return Err(error);
    }
    inner.buffer.clear();
    inner.pending = 0;
    inner.last_flush = Instant::now();
    Ok(())
}

/// Journal path for a session under `root`.
#[must_use]
pub fn journal_path(root: &Path, session_id: SessionId) -> PathBuf {
    root.join(STATE_DIR)
        .join(format!("{}.journal", hex_session(&session_id)))
}

#[must_use]
pub fn hex_session(session_id: &SessionId) -> String {
    let mut out = String::with_capacity(32);
    for byte in session_id {
        use std::fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

/// Parse a 32-character hexadecimal session id.
pub fn parse_session(input: &str) -> Result<SessionId, String> {
    let input = input.trim();
    if input.len() != 32 {
        return Err("session id must be 32 hexadecimal characters".to_owned());
    }
    let mut out = [0_u8; 16];
    for (index, chunk) in input.as_bytes().chunks_exact(2).enumerate() {
        let text = std::str::from_utf8(chunk).map_err(|_| "invalid session id".to_owned())?;
        out[index] = u8::from_str_radix(text, 16).map_err(|_| "invalid session id".to_owned())?;
    }
    Ok(out)
}

/// Generate a random session id.
pub fn random_session() -> Result<SessionId, (ErrorCode, String)> {
    let mut id = [0_u8; 16];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut id)
        .map_err(|_| {
            (
                ErrorCode::IO_ERROR,
                "secure random source failed".to_owned(),
            )
        })?;
    Ok(id)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_root() -> tempfile::TempDir {
        tempfile::tempdir().expect("temp dir")
    }

    #[test]
    fn records_survive_reopen() {
        let root = temp_root();
        let id = [7_u8; 16];
        let journal = Journal::create(root.path(), id).expect("create");
        journal
            .record(&JournalRecord::Target {
                file_id: 1,
                rel_path: "a/b.bin".into(),
                rel_target: "a/b.bin".into(),
                size: 10,
                chunk_size: 4,
                batch_id: 0,
                skip: false,
            })
            .expect("target");
        journal
            .record(&JournalRecord::Chunk {
                file_id: 1,
                index: 0,
                hash: [3; 32],
            })
            .expect("chunk");
        journal
            .record(&JournalRecord::FileComplete {
                file_id: 1,
                digest: [9; 32],
            })
            .expect("complete");
        journal.flush().expect("flush");
        drop(journal);

        let state = Journal::load(root.path(), id)
            .expect("load")
            .expect("present");
        assert_eq!(state.targets[&1].rel_target, "a/b.bin");
        assert_eq!(state.chunks[&1][&0], [3; 32]);
        assert_eq!(state.completed[&1], [9; 32]);
    }

    #[test]
    fn torn_tail_is_ignored() {
        let root = temp_root();
        let id = [4_u8; 16];
        let journal = Journal::create(root.path(), id).expect("create");
        journal
            .record(&JournalRecord::FileComplete {
                file_id: 2,
                digest: [1; 32],
            })
            .expect("complete");
        journal.flush().expect("flush");
        drop(journal);

        let path = journal_path(root.path(), id);
        let mut bytes = std::fs::read(&path).expect("read");
        bytes.extend_from_slice(&[9, 9, 9, 9, 1, 2, 3]);
        std::fs::write(&path, bytes).expect("write");

        let state = Journal::load(root.path(), id)
            .expect("load")
            .expect("present");
        assert_eq!(state.completed[&2], [1; 32]);
    }

    #[test]
    fn reset_forgets_a_file() {
        let root = temp_root();
        let id = [5_u8; 16];
        let journal = Journal::create(root.path(), id).expect("create");
        journal
            .record(&JournalRecord::Chunk {
                file_id: 3,
                index: 1,
                hash: [2; 32],
            })
            .expect("chunk");
        journal
            .record(&JournalRecord::Reset { file_id: 3 })
            .expect("reset");
        journal.flush().expect("flush");
        drop(journal);

        let state = Journal::load(root.path(), id)
            .expect("load")
            .expect("present");
        assert!(!state.chunks.contains_key(&3));
    }

    #[test]
    fn record_many_flushes_the_whole_batch() {
        let root = temp_root();
        let id = [6_u8; 16];
        let journal = Journal::create(root.path(), id).expect("create");
        let records: Vec<_> = (0..40_u32)
            .map(|index| JournalRecord::Chunk {
                file_id: 9,
                index,
                hash: [index as u8; 32],
            })
            .collect();
        journal.record_many(&records).expect("record_many");
        // A single call with 40 records crosses FLUSH_RECORDS once and must
        // leave all of them on disk without a separate flush() call.
        drop(journal);

        let state = Journal::load(root.path(), id)
            .expect("load")
            .expect("present");
        assert_eq!(state.chunks[&9].len(), 40);
        for index in 0..40_u32 {
            assert_eq!(state.chunks[&9][&index], [index as u8; 32]);
        }
    }

    #[test]
    fn session_id_roundtrip() {
        let id = [0xAB_u8; 16];
        let text = hex_session(&id);
        assert_eq!(parse_session(&text).expect("parse"), id);
        assert!(parse_session("nope").is_err());
    }
}
