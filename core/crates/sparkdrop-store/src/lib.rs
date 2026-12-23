//! Durable state for SparkDrop.
//!
//! The schema is created once and migrated forward. `SCHEMA_VERSION` is stored
//! in SQLite's `user_version` pragma; a build refuses to open a database from
//! a newer major version instead of silently corrupting it.
//!
//! M5 adds the trust store used by pairing. Identities are addressed by
//! `device_id`, and a stored fingerprint that disagrees with the one presented
//! on the wire is reported as [`TrustVerdict::Changed`] so callers can block
//! the device instead of silently trusting a replacement certificate.

use std::{
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Current schema version. Bump on every migration.
pub const SCHEMA_VERSION: u32 = 6;

/// SQL executed when creating a fresh database.
pub const SCHEMA_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS trusted_devices (
    device_id   BLOB PRIMARY KEY NOT NULL,
    name        TEXT NOT NULL,
    platform    TEXT NOT NULL,
    fingerprint BLOB NOT NULL,
    paired_at   INTEGER NOT NULL,
    last_seen   INTEGER,
    auto_accept INTEGER NOT NULL DEFAULT 0,
    addresses   TEXT
);

CREATE TABLE IF NOT EXISTS transfers (
    session_id    TEXT PRIMARY KEY NOT NULL,
    peer_id       BLOB NOT NULL,
    direction     TEXT NOT NULL CHECK (direction IN ('send', 'receive')),
    state         TEXT NOT NULL,
    total_bytes   INTEGER NOT NULL DEFAULT 0,
    bytes_done    INTEGER NOT NULL DEFAULT 0,
    file_count    INTEGER NOT NULL DEFAULT 0,
    files_done    INTEGER NOT NULL DEFAULT 0,
    save_path     TEXT,
    source_paths  TEXT,
    started_at    INTEGER NOT NULL,
    finished_at   INTEGER,
    error_code    TEXT,
    items         TEXT
);

CREATE INDEX IF NOT EXISTS idx_transfers_started_at
    ON transfers (started_at DESC);

CREATE TABLE IF NOT EXISTS settings (
    key   TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS messages (
    message_id  BLOB PRIMARY KEY NOT NULL,
    peer_id     BLOB NOT NULL,
    direction   TEXT NOT NULL CHECK (direction IN ('incoming', 'outgoing')),
    sent_at     INTEGER NOT NULL,
    received_at INTEGER NOT NULL,
    local_at    INTEGER NOT NULL DEFAULT 0,
    text        TEXT NOT NULL,
    status      TEXT NOT NULL DEFAULT 'sent',
    attachments TEXT
);

CREATE INDEX IF NOT EXISTS idx_messages_peer_time
    ON messages (peer_id, sent_at ASC);

CREATE INDEX IF NOT EXISTS idx_messages_peer_local
    ON messages (peer_id, local_at ASC);
"#;

/// Paths owned by the store inside the platform app-data directory.
#[derive(Debug, Clone)]
pub struct StorePaths {
    pub database: PathBuf,
    pub state_dir: PathBuf,
    pub log_dir: PathBuf,
}

impl StorePaths {
    /// Derive store paths from an application data root.
    #[must_use]
    pub fn from_data_root(root: impl Into<PathBuf>) -> Self {
        let root = root.into();
        Self {
            database: root.join("sparkdrop.sqlite3"),
            state_dir: root.join("sessions"),
            log_dir: root.join("logs"),
        }
    }
}

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("database error: {0}")]
    Database(#[from] rusqlite::Error),
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("database schema version {found} is newer than supported version {supported}")]
    SchemaTooNew { found: u32, supported: u32 },
    #[error("corrupt trusted device row: {0}")]
    Corrupt(String),
}

/// One network path remembered for a trusted device.
///
/// Addresses are advisory: discovery refreshes them while the peer is online,
/// and they let a later session try a known USB or Wi-Fi Direct route before
/// discovery finds the peer again. Invalid or stale paths simply fail to
/// connect and are replaced on the next observation.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StoredAddress {
    pub host: String,
    pub port: u16,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kind: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub interface: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rtt_ms: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mbps: Option<f64>,
}

impl StoredAddress {
    /// Build a remembered path from its host, port and link kind.
    #[must_use]
    pub fn new(host: impl Into<String>, port: u16, kind: Option<String>) -> Self {
        Self {
            host: host.into(),
            port,
            kind,
            interface: None,
            rtt_ms: None,
            mbps: None,
        }
    }
}

/// A device the user chose to trust, as persisted in SQLite.
#[derive(Debug, Clone, PartialEq)]
pub struct TrustedDevice {
    pub device_id: [u8; 16],
    pub name: String,
    /// Form factor string (`windows`, `macos`, `android`, `ios`, `unknown`).
    pub platform: String,
    pub fingerprint: [u8; 32],
    /// Unix seconds when the device was paired.
    pub paired_at: i64,
    /// Unix seconds when the device was last seen, if known.
    pub last_seen: Option<i64>,
    /// Accept transfers from this device without asking.
    pub auto_accept: bool,
    /// Last known network paths, best first. Empty until discovery sees the
    /// device after this schema version is deployed.
    pub addresses: Vec<StoredAddress>,
}

impl TrustedDevice {
    /// Build a fresh trust record for `now`.
    #[must_use]
    pub fn new(
        device_id: [u8; 16],
        name: impl Into<String>,
        platform: impl Into<String>,
        fingerprint: [u8; 32],
        now: i64,
    ) -> Self {
        Self {
            device_id,
            name: name.into(),
            platform: platform.into(),
            fingerprint,
            paired_at: now,
            last_seen: None,
            auto_accept: false,
            addresses: Vec::new(),
        }
    }
}

/// Result of checking a presented identity against the trust store.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrustVerdict {
    /// No record for this `device_id`; pairing or SAS is required.
    Unknown,
    /// Known device with the same certificate fingerprint.
    Trusted,
    /// Known `device_id` but a different certificate fingerprint: block it.
    Changed { stored: [u8; 32] },
}

/// SQLite-backed trust store, history and settings.
#[derive(Debug)]
pub struct TrustStore {
    connection: Connection,
}

impl TrustStore {
    /// Open (and migrate) a database file, creating parent directories.
    pub fn open(path: impl AsRef<Path>) -> Result<Self, StoreError> {
        let path = path.as_ref();
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let connection = Connection::open(path)?;
        Self::from_connection(connection)
    }

    /// Open a private in-memory database. Handy for tests and previews.
    pub fn open_in_memory() -> Result<Self, StoreError> {
        let connection = Connection::open_in_memory()?;
        Self::from_connection(connection)
    }

    fn from_connection(connection: Connection) -> Result<Self, StoreError> {
        connection.busy_timeout(Duration::from_secs(5))?;
        let found: u32 = connection.query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if found > SCHEMA_VERSION {
            return Err(StoreError::SchemaTooNew {
                found,
                supported: SCHEMA_VERSION,
            });
        }
        if found < SCHEMA_VERSION {
            connection.execute_batch(SCHEMA_SQL)?;
            // Existing tables keep their old columns because `CREATE TABLE IF
            // NOT EXISTS` leaves them untouched. Apply one additive migration
            // per column, checking first so a partial/fresh database is safe.
            if !has_column(&connection, "transfers", "source_paths")? {
                connection.execute_batch("ALTER TABLE transfers ADD COLUMN source_paths TEXT;")?;
            }
            if !has_column(&connection, "trusted_devices", "addresses")? {
                connection
                    .execute_batch("ALTER TABLE trusted_devices ADD COLUMN addresses TEXT;")?;
            }
            if !has_column(&connection, "transfers", "items")? {
                connection.execute_batch("ALTER TABLE transfers ADD COLUMN items TEXT;")?;
            }
            if !has_column(&connection, "messages", "local_at")? {
                connection.execute_batch(
                    "ALTER TABLE messages ADD COLUMN local_at INTEGER NOT NULL DEFAULT 0;",
                )?;
            }
            // Older rows only know the local receive second; use it as the
            // local timeline position so a clock-skewed peer cannot reorder
            // history after the migration.
            connection.execute_batch(
                "UPDATE messages SET local_at = received_at * 1000 WHERE local_at = 0;",
            )?;
            connection.execute_batch(
                "CREATE INDEX IF NOT EXISTS idx_messages_peer_local
                     ON messages (peer_id, local_at ASC);",
            )?;
            connection.pragma_update(None, "user_version", SCHEMA_VERSION)?;
        }
        // WAL keeps readers non-blocking while a transfer updates history.
        // In-memory databases answer "memory"; that is fine.
        let _ = connection.query_row("PRAGMA journal_mode=WAL", [], |_row| Ok(()));
        connection.pragma_update(None, "foreign_keys", "ON")?;
        Ok(Self { connection })
    }

    /// Check a presented identity without modifying the store.
    pub fn check(
        &self,
        device_id: [u8; 16],
        fingerprint: [u8; 32],
    ) -> Result<TrustVerdict, StoreError> {
        let stored: Option<Vec<u8>> = self
            .connection
            .query_row(
                "SELECT fingerprint FROM trusted_devices WHERE device_id = ?1",
                params![device_id.as_slice()],
                |row| row.get(0),
            )
            .optional()?;
        let Some(stored) = stored else {
            return Ok(TrustVerdict::Unknown);
        };
        let stored = fingerprint_from_blob(&stored)?;
        if stored == fingerprint {
            Ok(TrustVerdict::Trusted)
        } else {
            Ok(TrustVerdict::Changed { stored })
        }
    }

    /// Fetch one trusted device.
    pub fn get(&self, device_id: [u8; 16]) -> Result<Option<TrustedDevice>, StoreError> {
        self.connection
            .query_row(
                "SELECT device_id, name, platform, fingerprint, paired_at, last_seen,
                        auto_accept, addresses
                 FROM trusted_devices WHERE device_id = ?1",
                params![device_id.as_slice()],
                row_to_device,
            )
            .optional()
            .map_err(StoreError::from)
    }

    /// Insert or refresh a trusted device. `paired_at` is preserved for an
    /// existing row so re-pairing does not rewrite the original date.
    pub fn upsert(&self, device: &TrustedDevice) -> Result<(), StoreError> {
        self.connection.execute(
            "INSERT INTO trusted_devices
                 (device_id, name, platform, fingerprint, paired_at, last_seen,
                  auto_accept, addresses)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(device_id) DO UPDATE SET
                 name = excluded.name,
                 platform = excluded.platform,
                 fingerprint = excluded.fingerprint,
                 last_seen = COALESCE(excluded.last_seen, trusted_devices.last_seen),
                 auto_accept = excluded.auto_accept",
            params![
                device.device_id.as_slice(),
                device.name,
                device.platform,
                device.fingerprint.as_slice(),
                device.paired_at,
                device.last_seen,
                i64::from(device.auto_accept),
                encode_addresses(&device.addresses)?,
            ],
        )?;
        Ok(())
    }

    /// Replace the remembered paths for a trusted device. The address list is
    /// advisory; callers use this after discovery observes a better path.
    pub fn set_addresses(
        &self,
        device_id: [u8; 16],
        addresses: &[StoredAddress],
    ) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE trusted_devices SET addresses = ?2 WHERE device_id = ?1",
            params![device_id.as_slice(), encode_addresses(addresses)?],
        )?;
        Ok(changed > 0)
    }

    /// Remove a trusted device. Returns whether a row was deleted.
    pub fn remove(&self, device_id: [u8; 16]) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "DELETE FROM trusted_devices WHERE device_id = ?1",
            params![device_id.as_slice()],
        )?;
        Ok(changed > 0)
    }

    /// All trusted devices, ordered by display name.
    pub fn list(&self) -> Result<Vec<TrustedDevice>, StoreError> {
        let mut statement = self.connection.prepare(
            "SELECT device_id, name, platform, fingerprint, paired_at, last_seen,
                    auto_accept, addresses
             FROM trusted_devices ORDER BY name COLLATE NOCASE, device_id",
        )?;
        let rows = statement.query_map([], row_to_device)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    /// Record that a trusted device was seen at `unix_seconds`.
    pub fn mark_seen(&self, device_id: [u8; 16], unix_seconds: i64) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE trusted_devices SET last_seen = ?2 WHERE device_id = ?1",
            params![device_id.as_slice(), unix_seconds],
        )?;
        Ok(changed > 0)
    }

    /// Change the auto-accept flag. Returns whether the device exists.
    pub fn set_auto_accept(&self, device_id: [u8; 16], enabled: bool) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE trusted_devices SET auto_accept = ?2 WHERE device_id = ?1",
            params![device_id.as_slice(), i64::from(enabled)],
        )?;
        Ok(changed > 0)
    }

    /// Read a settings value.
    pub fn setting(&self, key: &str) -> Result<Option<String>, StoreError> {
        self.connection
            .query_row(
                "SELECT value FROM settings WHERE key = ?1",
                params![key],
                |row| row.get(0),
            )
            .optional()
            .map_err(StoreError::from)
    }

    /// Insert or replace a settings value.
    pub fn set_setting(&self, key: &str, value: &str) -> Result<(), StoreError> {
        self.connection.execute(
            "INSERT INTO settings (key, value) VALUES (?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![key, value],
        )?;
        Ok(())
    }

    /// Remove a settings value. Returns whether it existed.
    pub fn remove_setting(&self, key: &str) -> Result<bool, StoreError> {
        let changed = self
            .connection
            .execute("DELETE FROM settings WHERE key = ?1", params![key])?;
        Ok(changed > 0)
    }

    /// Insert or update one transfer-history row.
    pub fn record_transfer(&self, record: &TransferRecord) -> Result<(), StoreError> {
        self.connection.execute(
            "INSERT INTO transfers (
                 session_id, peer_id, direction, state, total_bytes, bytes_done,
                 file_count, files_done, save_path, source_paths, started_at, finished_at,
                 error_code, items
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
             ON CONFLICT(session_id) DO UPDATE SET
                 state = excluded.state,
                 total_bytes = excluded.total_bytes,
                 bytes_done = excluded.bytes_done,
                 file_count = excluded.file_count,
                 files_done = excluded.files_done,
                 save_path = excluded.save_path,
                 source_paths = COALESCE(excluded.source_paths, transfers.source_paths),
                 finished_at = excluded.finished_at,
                 error_code = excluded.error_code,
                 items = COALESCE(excluded.items, transfers.items)",
            params![
                record.session_id,
                record.peer_id.as_slice(),
                record.direction.as_str(),
                record.state,
                record.total_bytes as i64,
                record.bytes_done as i64,
                record.file_count as i64,
                record.files_done as i64,
                record.save_path,
                record.source_paths,
                record.started_at,
                record.finished_at,
                record.error_code,
                record.items,
            ],
        )?;
        Ok(())
    }

    /// Mark an existing history row terminal without touching its start time.
    ///
    /// Receive sessions are recorded when the offer is accepted, so a crash or
    /// an interrupted connection still leaves a history entry. This update
    /// closes that row when the session ends without a successful report.
    pub fn finish_transfer(
        &self,
        session_id: &str,
        state: &str,
        bytes_done: u64,
        files_done: u64,
        finished_at: i64,
        error_code: Option<&str>,
    ) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE transfers
             SET state = ?2, bytes_done = ?3, files_done = ?4,
                 finished_at = ?5, error_code = ?6
             WHERE session_id = ?1",
            params![
                session_id,
                state,
                bytes_done as i64,
                files_done as i64,
                finished_at,
                error_code,
            ],
        )?;
        Ok(changed > 0)
    }

    /// Most recent transfer rows first.
    pub fn list_transfers(&self, limit: u32) -> Result<Vec<TransferRecord>, StoreError> {
        let mut statement = self.connection.prepare(
            "SELECT session_id, peer_id, direction, state, total_bytes, bytes_done,
                    file_count, files_done, save_path, source_paths, started_at, finished_at,
                    error_code, items
             FROM transfers ORDER BY started_at DESC LIMIT ?1",
        )?;
        let rows = statement.query_map(params![i64::from(limit)], row_to_transfer)?;
        let mut records = Vec::new();
        for row in rows {
            records.push(row?);
        }
        Ok(records)
    }

    /// One transfer row by session id.
    pub fn get_transfer(&self, session_id: &str) -> Result<Option<TransferRecord>, StoreError> {
        let record = self
            .connection
            .query_row(
                "SELECT session_id, peer_id, direction, state, total_bytes, bytes_done,
                        file_count, files_done, save_path, source_paths, started_at,
                        finished_at, error_code, items
                 FROM transfers WHERE session_id = ?1",
                params![session_id],
                row_to_transfer,
            )
            .optional()?;
        Ok(record)
    }

    /// Point a completed receive at the visible files it was published to.
    ///
    /// `None` leaves the existing value untouched; `items` is the serialized
    /// replacement list. Returns whether the row existed.
    pub fn relocate_transfer(
        &self,
        session_id: &str,
        save_path: Option<&str>,
        items: Option<&str>,
    ) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE transfers
             SET save_path = COALESCE(?2, save_path),
                 items = COALESCE(?3, items)
             WHERE session_id = ?1",
            params![session_id, save_path, items],
        )?;
        Ok(changed > 0)
    }

    /// Sessions that had not reached a terminal state when the app last ran.
    pub fn list_unfinished(&self, limit: u32) -> Result<Vec<TransferRecord>, StoreError> {
        let mut statement = self.connection.prepare(
            "SELECT session_id, peer_id, direction, state, total_bytes, bytes_done,
                    file_count, files_done, save_path, source_paths, started_at, finished_at,
                    error_code, items
             FROM transfers WHERE state NOT IN ('completed', 'failed', 'cancelled')
             ORDER BY started_at DESC LIMIT ?1",
        )?;
        let rows = statement.query_map(params![i64::from(limit)], row_to_transfer)?;
        let mut records = Vec::new();
        for row in rows {
            records.push(row?);
        }
        Ok(records)
    }

    /// Delete one transfer row by session id.
    ///
    /// The Media tab removes a received entry from its own list without
    /// touching the file on disk.
    pub fn remove_transfer(&self, session_id: &str) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "DELETE FROM transfers WHERE session_id = ?1",
            params![session_id],
        )?;
        Ok(changed > 0)
    }

    /// Delete transfer history rows, optionally only for one peer.
    ///
    /// Ending an ephemeral conversation calls this so the thread cannot be
    /// restored from the store on the next launch.
    pub fn clear_transfers(&self, peer_id: Option<[u8; 16]>) -> Result<usize, StoreError> {
        let changed = match peer_id {
            Some(id) => self.connection.execute(
                "DELETE FROM transfers WHERE peer_id = ?1",
                params![id.as_slice()],
            )?,
            None => self.connection.execute("DELETE FROM transfers", [])?,
        };
        Ok(changed)
    }

    /// Persist a chat message. Duplicate message ids are ignored so a retried
    /// delivery does not show up twice. Returns whether a row was inserted.
    pub fn record_message(&self, record: &ChatRecord) -> Result<bool, StoreError> {
        let attachments = if record.attachments.is_empty() {
            None
        } else {
            Some(
                serde_json::to_string(&record.attachments)
                    .map_err(|error| StoreError::Corrupt(format!("chat attachments: {error}")))?,
            )
        };
        let changed = self.connection.execute(
            "INSERT OR IGNORE INTO messages
                 (message_id, peer_id, direction, sent_at, received_at, local_at, text, status,
                  attachments)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                record.message_id.as_slice(),
                record.peer_id.as_slice(),
                record.direction.as_str(),
                record.sent_at,
                record.received_at,
                record.local_at,
                record.text,
                record.status,
                attachments,
            ],
        )?;
        Ok(changed > 0)
    }

    /// Update delivery status of one outgoing/incoming message.
    pub fn set_message_status(
        &self,
        message_id: [u8; 16],
        status: &str,
    ) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "UPDATE messages SET status = ?2 WHERE message_id = ?1",
            params![message_id.as_slice(), status],
        )?;
        Ok(changed > 0)
    }

    /// Messages for one peer (or all peers), oldest first. At most `limit` of
    /// the most recent messages are returned.
    pub fn list_messages(
        &self,
        peer_id: Option<[u8; 16]>,
        limit: u32,
    ) -> Result<Vec<ChatRecord>, StoreError> {
        let peer_blob = peer_id.map(|id| id.to_vec());
        let mut statement = self.connection.prepare(
            "SELECT message_id, peer_id, direction, sent_at, received_at, local_at, text, status,
                    attachments
             FROM messages
             WHERE (?1 IS NULL OR peer_id = ?1)
             ORDER BY local_at DESC, rowid DESC
             LIMIT ?2",
        )?;
        let rows = statement.query_map(params![peer_blob, i64::from(limit)], row_to_message)?;
        let mut records = Vec::new();
        for row in rows {
            records.push(row?);
        }
        records.reverse();
        Ok(records)
    }

    /// Count unread incoming messages per peer, newest peers first.
    pub fn unread_counts(&self) -> Result<Vec<([u8; 16], u32)>, StoreError> {
        let mut statement = self.connection.prepare(
            "SELECT peer_id, COUNT(*) FROM messages
             WHERE direction = 'incoming' AND status != 'read'
             GROUP BY peer_id ORDER BY MAX(local_at) DESC",
        )?;
        let rows = statement.query_map([], |row| {
            let peer: Vec<u8> = row.get(0)?;
            let count: i64 = row.get(1)?;
            Ok((peer, u32::try_from(count).unwrap_or(u32::MAX)))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let (peer, count) = row?;
            out.push((device_id_from_blob(&peer).map_err(to_sql_error)?, count));
        }
        Ok(out)
    }

    /// Mark every incoming message from `peer_id` as read. Returns the number
    /// of rows whose status changed.
    pub fn mark_messages_read(&self, peer_id: [u8; 16]) -> Result<usize, StoreError> {
        let changed = self.connection.execute(
            "UPDATE messages SET status = 'read'
             WHERE peer_id = ?1 AND direction = 'incoming' AND status != 'read'",
            params![peer_id.as_slice()],
        )?;
        Ok(changed)
    }

    /// Delete chat messages, optionally only for one peer.
    pub fn clear_messages(&self, peer_id: Option<[u8; 16]>) -> Result<usize, StoreError> {
        let changed = match peer_id {
            Some(id) => self.connection.execute(
                "DELETE FROM messages WHERE peer_id = ?1",
                params![id.as_slice()],
            )?,
            None => self.connection.execute("DELETE FROM messages", [])?,
        };
        Ok(changed)
    }

    /// Delete one chat message. Returns whether it existed.
    pub fn remove_message(&self, message_id: [u8; 16]) -> Result<bool, StoreError> {
        let changed = self.connection.execute(
            "DELETE FROM messages WHERE message_id = ?1",
            params![message_id.as_slice()],
        )?;
        Ok(changed > 0)
    }
}

fn row_to_transfer(row: &rusqlite::Row<'_>) -> rusqlite::Result<TransferRecord> {
    let peer_id: Vec<u8> = row.get(1)?;
    let direction: String = row.get(2)?;
    Ok(TransferRecord {
        session_id: row.get(0)?,
        peer_id: device_id_from_blob(&peer_id).map_err(to_sql_error)?,
        direction: TransferDirection::parse(&direction).map_err(to_sql_error)?,
        state: row.get(3)?,
        total_bytes: row.get::<_, i64>(4)? as u64,
        bytes_done: row.get::<_, i64>(5)? as u64,
        file_count: row.get::<_, i64>(6)? as u64,
        files_done: row.get::<_, i64>(7)? as u64,
        save_path: row.get(8)?,
        source_paths: row.get(9)?,
        started_at: row.get(10)?,
        finished_at: row.get(11)?,
        error_code: row.get(12)?,
        items: row.get(13)?,
    })
}

/// Direction of a transfer as stored in the history table.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferDirection {
    Send,
    Receive,
}

impl TransferDirection {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Send => "send",
            Self::Receive => "receive",
        }
    }

    pub fn parse(value: &str) -> Result<Self, StoreError> {
        match value {
            "send" => Ok(Self::Send),
            "receive" => Ok(Self::Receive),
            other => Err(StoreError::Corrupt(format!(
                "unknown transfer direction: {other}"
            ))),
        }
    }
}

/// One row of transfer history, including sessions that are still running.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TransferRecord {
    pub session_id: String,
    pub peer_id: [u8; 16],
    pub direction: TransferDirection,
    pub state: String,
    pub total_bytes: u64,
    pub bytes_done: u64,
    pub file_count: u64,
    pub files_done: u64,
    pub save_path: Option<String>,
    /// JSON array of the local paths a send started from, so the UI can offer
    /// "continue" after a restart. `None` for received sessions.
    pub source_paths: Option<String>,
    pub started_at: i64,
    pub finished_at: Option<i64>,
    pub error_code: Option<String>,
    /// JSON array of top-level items a receive wrote, with the size and mtime
    /// captured at completion so the UI can later report a deleted or changed
    /// file. `None` for sends and for legacy rows.
    pub items: Option<String>,
}

impl TransferRecord {
    /// Fresh record with counters at zero and no finish timestamp.
    #[must_use]
    pub fn new(
        session_id: impl Into<String>,
        peer_id: [u8; 16],
        direction: TransferDirection,
        started_at: i64,
    ) -> Self {
        Self {
            session_id: session_id.into(),
            peer_id,
            direction,
            state: "active".to_owned(),
            total_bytes: 0,
            bytes_done: 0,
            file_count: 0,
            files_done: 0,
            save_path: None,
            source_paths: None,
            started_at,
            finished_at: None,
            error_code: None,
            items: None,
        }
    }
}

/// Direction of a chat message as stored in SQLite.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChatDirection {
    Incoming,
    Outgoing,
}

impl ChatDirection {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Incoming => "incoming",
            Self::Outgoing => "outgoing",
        }
    }

    pub fn parse(value: &str) -> Result<Self, StoreError> {
        match value {
            "incoming" => Ok(Self::Incoming),
            "outgoing" => Ok(Self::Outgoing),
            other => Err(StoreError::Corrupt(format!(
                "unknown chat direction: {other}"
            ))),
        }
    }
}

/// Attachment descriptor stored with a chat message.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChatAttachmentRecord {
    pub name: String,
    pub size: u64,
    pub kind: String,
    #[serde(default)]
    pub transfer_id: String,
}

/// One persisted chat message. Per-device local history mirrors Zalo: each
/// device keeps both directions for every paired peer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatRecord {
    pub message_id: [u8; 16],
    pub peer_id: [u8; 16],
    pub direction: ChatDirection,
    /// Unix milliseconds chosen by the sender.
    pub sent_at: i64,
    /// Unix seconds when the local node stored the row.
    pub received_at: i64,
    /// Unix milliseconds on the local clock used to order the timeline.
    /// Incoming rows use the arrival time instead of the sender's clock, so
    /// clock skew between devices cannot reorder a conversation.
    pub local_at: i64,
    pub text: String,
    /// `sending`, `sent`, `delivered`, `read` or `failed`.
    pub status: String,
    pub attachments: Vec<ChatAttachmentRecord>,
}

fn row_to_message(row: &rusqlite::Row<'_>) -> rusqlite::Result<ChatRecord> {
    let message_id: Vec<u8> = row.get(0)?;
    let peer_id: Vec<u8> = row.get(1)?;
    let direction: String = row.get(2)?;
    let attachments: Option<String> = row.get(8)?;
    let attachments = attachments
        .as_deref()
        .filter(|text| !text.trim().is_empty())
        .map(serde_json::from_str::<Vec<ChatAttachmentRecord>>)
        .transpose()
        .map_err(|error| {
            to_sql_error(StoreError::Corrupt(format!(
                "chat message attachments: {error}"
            )))
        })?
        .unwrap_or_default();
    Ok(ChatRecord {
        message_id: id_from_blob(&message_id).map_err(to_sql_error)?,
        peer_id: device_id_from_blob(&peer_id).map_err(to_sql_error)?,
        direction: ChatDirection::parse(&direction).map_err(to_sql_error)?,
        sent_at: row.get(3)?,
        received_at: row.get(4)?,
        local_at: row.get(5)?,
        text: row.get(6)?,
        status: row.get(7)?,
        attachments,
    })
}

fn id_from_blob(bytes: &[u8]) -> Result<[u8; 16], StoreError> {
    device_id_from_blob(bytes)
}

/// Current Unix time in seconds, or `0` if the clock is before the epoch.
#[must_use]
pub fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |duration| duration.as_secs().min(i64::MAX as u64) as i64)
}

fn has_column(connection: &Connection, table: &str, column: &str) -> Result<bool, StoreError> {
    let mut statement = connection.prepare(&format!("PRAGMA table_info({table})"))?;
    let mut rows = statement.query([])?;
    while let Some(row) = rows.next()? {
        let name: String = row.get(1)?;
        if name == column {
            return Ok(true);
        }
    }
    Ok(false)
}

fn encode_addresses(addresses: &[StoredAddress]) -> Result<String, StoreError> {
    serde_json::to_string(addresses)
        .map_err(|error| StoreError::Corrupt(format!("trusted device addresses: {error}")))
}

fn decode_addresses(raw: Option<String>) -> rusqlite::Result<Vec<StoredAddress>> {
    let Some(raw) = raw.filter(|text| !text.trim().is_empty()) else {
        return Ok(Vec::new());
    };
    serde_json::from_str(&raw).map_err(|error| {
        to_sql_error(StoreError::Corrupt(format!(
            "trusted device addresses: {error}"
        )))
    })
}

fn row_to_device(row: &rusqlite::Row<'_>) -> rusqlite::Result<TrustedDevice> {
    let device_id: Vec<u8> = row.get(0)?;
    let fingerprint: Vec<u8> = row.get(3)?;
    let auto_accept: i64 = row.get(6)?;
    let addresses: Option<String> = row.get(7)?;
    Ok(TrustedDevice {
        device_id: device_id_from_blob(&device_id).map_err(to_sql_error)?,
        name: row.get(1)?,
        platform: row.get(2)?,
        fingerprint: fingerprint_from_blob(&fingerprint).map_err(to_sql_error)?,
        paired_at: row.get(4)?,
        last_seen: row.get(5)?,
        auto_accept: auto_accept != 0,
        addresses: decode_addresses(addresses)?,
    })
}

fn to_sql_error(error: StoreError) -> rusqlite::Error {
    rusqlite::Error::FromSqlConversionFailure(0, rusqlite::types::Type::Blob, Box::new(error))
}

fn device_id_from_blob(bytes: &[u8]) -> Result<[u8; 16], StoreError> {
    bytes.try_into().map_err(|_| {
        StoreError::Corrupt(format!("device_id must be 16 bytes, found {}", bytes.len()))
    })
}

fn fingerprint_from_blob(bytes: &[u8]) -> Result<[u8; 32], StoreError> {
    bytes.try_into().map_err(|_| {
        StoreError::Corrupt(format!(
            "fingerprint must be 32 bytes, found {}",
            bytes.len()
        ))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(id: u8, fp: u8) -> TrustedDevice {
        TrustedDevice::new([id; 16], format!("device-{id}"), "windows", [fp; 32], 100)
    }

    #[test]
    fn schema_contains_core_tables() {
        for table in ["trusted_devices", "transfers", "settings"] {
            assert!(SCHEMA_SQL.contains(table), "schema is missing {table}");
        }
        assert!(
            SCHEMA_SQL.contains("addresses"),
            "trusted devices need the multi-address column"
        );
        assert!(
            SCHEMA_SQL.contains("items"),
            "history needs the received-item metadata column"
        );
    }

    #[test]
    fn addresses_roundtrip_as_json() {
        let store = TrustStore::open_in_memory().expect("open");
        let device = sample(1, 2);
        store.upsert(&device).expect("upsert");

        let mut wifi = StoredAddress::new("192.168.1.20", 47_200, Some("wifi".into()));
        wifi.interface = Some("wlan0".into());
        let mut usb = StoredAddress::new("192.168.42.129", 47_200, Some("usb".into()));
        usb.interface = Some("rndis0".into());
        usb.mbps = Some(38.4);
        let addresses = vec![wifi, usb];

        assert!(
            store
                .set_addresses(device.device_id, &addresses)
                .expect("set addresses")
        );
        let stored = store
            .get(device.device_id)
            .expect("get")
            .expect("trusted device");
        assert_eq!(stored.addresses, addresses);

        // A plain upsert (re-pairing) must not erase remembered paths.
        store.upsert(&device).expect("upsert again");
        assert_eq!(
            store
                .get(device.device_id)
                .expect("get")
                .expect("trusted device")
                .addresses,
            addresses
        );
    }

    #[test]
    fn store_paths_are_nested_under_root() {
        let paths = StorePaths::from_data_root("/tmp/sparkdrop");
        assert!(paths.database.starts_with("/tmp/sparkdrop"));
        assert!(paths.state_dir.ends_with("sessions"));
        assert!(paths.log_dir.ends_with("logs"));
    }

    #[test]
    fn fresh_database_gets_the_current_schema_version() {
        let store = TrustStore::open_in_memory().expect("open");
        let version: u32 = store
            .connection
            .query_row("PRAGMA user_version", [], |row| row.get(0))
            .expect("user_version");
        assert_eq!(version, SCHEMA_VERSION);
    }

    #[test]
    fn upsert_list_and_check_roundtrip() {
        let store = TrustStore::open_in_memory().expect("open");
        let device = sample(1, 2);
        store.upsert(&device).expect("upsert");

        assert_eq!(
            store
                .check(device.device_id, device.fingerprint)
                .expect("check"),
            TrustVerdict::Trusted
        );
        assert_eq!(
            store.check([9; 16], [9; 32]).expect("check"),
            TrustVerdict::Unknown
        );
        assert_eq!(store.list().expect("list"), vec![device.clone()]);
        assert_eq!(
            store.get(device.device_id).expect("get"),
            Some(device.clone())
        );
    }

    #[test]
    fn changed_fingerprint_is_reported_not_overwritten() {
        let store = TrustStore::open_in_memory().expect("open");
        let device = sample(1, 2);
        store.upsert(&device).expect("upsert");

        assert_eq!(
            store.check(device.device_id, [7; 32]).expect("check"),
            TrustVerdict::Changed { stored: [2; 32] }
        );
        // The old certificate stays trusted until the user decides.
        assert_eq!(
            store
                .get(device.device_id)
                .expect("get")
                .expect("row")
                .fingerprint,
            [2; 32]
        );
    }

    #[test]
    fn upsert_keeps_paired_at_and_updates_mutable_fields() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut device = sample(1, 2);
        store.upsert(&device).expect("upsert");

        device.name = "renamed".into();
        device.paired_at = 999;
        device.last_seen = Some(200);
        device.auto_accept = true;
        store.upsert(&device).expect("upsert again");

        let stored = store.get(device.device_id).expect("get").expect("row");
        assert_eq!(stored.name, "renamed");
        assert_eq!(stored.paired_at, 100);
        assert_eq!(stored.last_seen, Some(200));
        assert!(stored.auto_accept);
    }

    #[test]
    fn remove_mark_seen_and_auto_accept() {
        let store = TrustStore::open_in_memory().expect("open");
        let device = sample(1, 2);
        store.upsert(&device).expect("upsert");

        assert!(store.mark_seen(device.device_id, 42).expect("seen"));
        assert_eq!(
            store
                .get(device.device_id)
                .expect("get")
                .expect("row")
                .last_seen,
            Some(42)
        );
        assert!(store.set_auto_accept(device.device_id, true).expect("auto"));
        assert!(
            store
                .get(device.device_id)
                .expect("get")
                .expect("row")
                .auto_accept
        );
        assert!(store.remove(device.device_id).expect("remove"));
        assert!(!store.remove(device.device_id).expect("remove again"));
    }

    #[test]
    fn transfer_history_roundtrip() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut record = TransferRecord::new("s-1", [7; 16], TransferDirection::Send, 10);
        record.total_bytes = 1_000;
        record.bytes_done = 400;
        record.file_count = 3;
        store.record_transfer(&record).expect("insert");

        let listed = store.list_transfers(10).expect("list");
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0], record);

        record.bytes_done = 1_000;
        record.files_done = 3;
        record.state = "completed".into();
        record.finished_at = Some(20);
        store.record_transfer(&record).expect("update");

        let listed = store.list_transfers(10).expect("list");
        assert_eq!(listed[0].state, "completed");
        assert_eq!(listed[0].bytes_done, 1_000);
        assert!(store.list_unfinished(10).expect("unfinished").is_empty());
    }

    #[test]
    fn received_items_roundtrip_and_can_be_removed() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut record = TransferRecord::new("s-2", [9; 16], TransferDirection::Receive, 10);
        record.state = "completed".into();
        record.items = Some(r#"[{"name":"photo.jpg","path":"/tmp/photo.jpg"}]"#.into());
        store.record_transfer(&record).expect("insert");

        let listed = store.list_transfers(10).expect("list");
        assert_eq!(
            listed[0].items.as_deref(),
            Some(r#"[{"name":"photo.jpg","path":"/tmp/photo.jpg"}]"#)
        );

        assert!(store.remove_transfer("s-2").expect("remove"));
        assert!(!store.remove_transfer("s-2").expect("remove again"));
        assert!(store.list_transfers(10).expect("list empty").is_empty());
    }

    #[test]
    fn received_items_can_be_relocated_to_published_paths() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut record = TransferRecord::new("s-2", [9; 16], TransferDirection::Receive, 10);
        record.state = "completed".into();
        record.save_path = Some("/stage/photo.jpg".into());
        record.items = Some(r#"[{"name":"photo.jpg","path":"/stage/photo.jpg"}]"#.into());
        store.record_transfer(&record).expect("insert");

        let stored = store.get_transfer("s-2").expect("get").expect("row");
        assert_eq!(stored, record);

        let updated = r#"[{"name":"photo.jpg","path":"/dest/photo.jpg","external":false}]"#;
        assert!(
            store
                .relocate_transfer("s-2", Some("/dest/photo.jpg"), Some(updated))
                .expect("relocate")
        );
        let stored = store.get_transfer("s-2").expect("get").expect("row");
        assert_eq!(stored.save_path.as_deref(), Some("/dest/photo.jpg"));
        assert_eq!(stored.items.as_deref(), Some(updated));
        assert!(
            !store
                .relocate_transfer("missing", Some("/dest"), None)
                .expect("missing row")
        );
    }

    #[test]
    fn clear_transfers_removes_one_peer_or_all() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut first = TransferRecord::new("s-1", [7; 16], TransferDirection::Send, 10);
        first.state = "completed".into();
        store.record_transfer(&first).expect("insert first");
        let mut second = TransferRecord::new("s-2", [8; 16], TransferDirection::Receive, 11);
        second.state = "completed".into();
        store.record_transfer(&second).expect("insert second");

        assert_eq!(store.clear_transfers(Some([7; 16])).expect("clear peer"), 1);
        let listed = store.list_transfers(10).expect("list");
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].session_id, "s-2");

        assert_eq!(store.clear_transfers(None).expect("clear all"), 1);
        assert!(store.list_transfers(10).expect("list empty").is_empty());
    }

    #[test]
    fn finish_transfer_closes_an_open_receive_row() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut record = TransferRecord::new("s-1", [7; 16], TransferDirection::Receive, 10);
        record.total_bytes = 4_096;
        record.file_count = 2;
        store.record_transfer(&record).expect("insert");

        assert!(
            store
                .finish_transfer("s-1", "failed", 1_024, 1, 20, Some("failed"))
                .expect("finish")
        );
        let listed = store.list_transfers(10).expect("list");
        assert_eq!(listed[0].state, "failed");
        assert_eq!(listed[0].bytes_done, 1_024);
        assert_eq!(listed[0].files_done, 1);
        assert_eq!(listed[0].started_at, 10);
        assert_eq!(listed[0].finished_at, Some(20));
        assert_eq!(listed[0].error_code.as_deref(), Some("failed"));
        assert!(
            !store
                .finish_transfer("missing", "failed", 0, 0, 20, None)
                .expect("finish missing")
        );
    }

    #[test]
    fn settings_roundtrip() {
        let store = TrustStore::open_in_memory().expect("open");
        assert_eq!(store.setting("device_name").expect("get"), None);
        store.set_setting("device_name", "laptop").expect("set");
        store.set_setting("device_name", "desk").expect("replace");
        assert_eq!(
            store.setting("device_name").expect("get"),
            Some("desk".into())
        );
        assert!(store.remove_setting("device_name").expect("remove"));
        assert_eq!(store.setting("device_name").expect("get"), None);
    }

    #[test]
    fn migrates_v1_transfers_to_source_paths() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("v1.sqlite3");
        {
            let connection = Connection::open(&path).expect("open sqlite");
            connection
                .execute_batch(
                    "CREATE TABLE transfers (
                         session_id    TEXT PRIMARY KEY,
                         peer_id       BLOB NOT NULL,
                         direction     TEXT NOT NULL,
                         state         TEXT NOT NULL,
                         total_bytes   INTEGER NOT NULL DEFAULT 0,
                         bytes_done    INTEGER NOT NULL DEFAULT 0,
                         file_count    INTEGER NOT NULL DEFAULT 0,
                         files_done    INTEGER NOT NULL DEFAULT 0,
                         save_path     TEXT,
                         started_at    INTEGER NOT NULL,
                         finished_at   INTEGER,
                         error_code    TEXT
                     );
                     INSERT INTO transfers (
                         session_id, peer_id, direction, state, started_at
                     ) VALUES (
                         'old-session',
                         x'000102030405060708090A0B0C0D0E0F',
                         'send', 'active', 100
                     );",
                )
                .expect("create v1 schema");
            connection
                .pragma_update(None, "user_version", 1)
                .expect("set version");
        }

        let store = TrustStore::open(&path).expect("migrate");
        let version: u32 = store
            .connection
            .query_row("PRAGMA user_version", [], |row| row.get(0))
            .expect("user_version");
        assert_eq!(version, SCHEMA_VERSION);

        let mut record = TransferRecord::new("new-session", [3; 16], TransferDirection::Send, 200);
        record.source_paths = Some(r#"["C:\\tmp\\file.bin"]"#.into());
        store.record_transfer(&record).expect("record");
        let records = store.list_transfers(10).expect("list");
        assert_eq!(records.len(), 2);
        assert_eq!(
            records[0].source_paths.as_deref(),
            Some(r#"["C:\\tmp\\file.bin"]"#)
        );
        assert!(records[1].source_paths.is_none());
    }

    #[test]
    fn migrates_v2_trusted_devices_to_addresses() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("v2.sqlite3");
        {
            let connection = Connection::open(&path).expect("open sqlite");
            connection
                .execute_batch(
                    "CREATE TABLE trusted_devices (
                         device_id   BLOB PRIMARY KEY NOT NULL,
                         name        TEXT NOT NULL,
                         platform    TEXT NOT NULL,
                         fingerprint BLOB NOT NULL,
                         paired_at   INTEGER NOT NULL,
                         last_seen   INTEGER,
                         auto_accept INTEGER NOT NULL DEFAULT 0
                     );
                     INSERT INTO trusted_devices (
                         device_id, name, platform, fingerprint, paired_at, auto_accept
                     ) VALUES (
                         x'01010101010101010101010101010101',
                         'old phone', 'android',
                         x'0202020202020202020202020202020202020202020202020202020202020202',
                         100, 0
                     );",
                )
                .expect("create v2 schema");
            connection
                .pragma_update(None, "user_version", 2)
                .expect("set version");
        }

        let store = TrustStore::open(&path).expect("migrate");
        let version: u32 = store
            .connection
            .query_row("PRAGMA user_version", [], |row| row.get(0))
            .expect("user_version");
        assert_eq!(version, SCHEMA_VERSION);

        let device = store.get([1; 16]).expect("get").expect("trusted device");
        assert!(device.addresses.is_empty());

        let addresses = vec![StoredAddress::new(
            "192.168.1.5",
            47_200,
            Some("wifi".into()),
        )];
        assert!(
            store
                .set_addresses(device.device_id, &addresses)
                .expect("set addresses")
        );
        assert_eq!(
            store
                .get(device.device_id)
                .expect("get")
                .expect("trusted device")
                .addresses,
            addresses
        );
    }

    #[test]
    fn newer_schema_is_refused() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("too-new.sqlite3");
        let connection = Connection::open(&path).expect("open sqlite");
        connection
            .pragma_update(None, "user_version", SCHEMA_VERSION + 1)
            .expect("set version");
        drop(connection);

        match TrustStore::open(&path) {
            Err(StoreError::SchemaTooNew { found, supported }) => {
                assert_eq!(found, SCHEMA_VERSION + 1);
                assert_eq!(supported, SCHEMA_VERSION);
            }
            other => panic!("expected SchemaTooNew, got {other:?}"),
        }
    }

    fn chat_record(id: u8, peer: u8, direction: ChatDirection, sent_at: i64) -> ChatRecord {
        ChatRecord {
            message_id: [id; 16],
            peer_id: [peer; 16],
            direction,
            sent_at,
            received_at: 1_700_000_000,
            local_at: sent_at,
            text: format!("message {id}"),
            status: match direction {
                ChatDirection::Incoming => "delivered",
                ChatDirection::Outgoing => "sending",
            }
            .to_owned(),
            attachments: Vec::new(),
        }
    }

    #[test]
    fn chat_messages_roundtrip_dedupe_and_paginate() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut older = chat_record(1, 7, ChatDirection::Outgoing, 1_000);
        older.text = "older".into();
        older.status = "sent".into();
        let mut newer = chat_record(2, 7, ChatDirection::Incoming, 2_000);
        newer.text = "newer".into();
        newer.attachments = vec![ChatAttachmentRecord {
            name: "photo.png".into(),
            size: 4_096,
            kind: "image".into(),
            transfer_id: "transfer-1".into(),
        }];
        let other_peer = chat_record(3, 9, ChatDirection::Incoming, 3_000);

        assert!(store.record_message(&older).expect("record older"));
        assert!(store.record_message(&newer).expect("record newer"));
        assert!(!store.record_message(&newer).expect("dedupe"));
        assert!(store.record_message(&other_peer).expect("record other"));

        let both = store.list_messages(Some([7; 16]), 10).expect("list peer");
        assert_eq!(both, vec![older.clone(), newer.clone()]);

        let newest = store.list_messages(Some([7; 16]), 1).expect("limit");
        assert_eq!(newest, vec![newer.clone()]);

        let all = store.list_messages(None, 10).expect("list all");
        assert_eq!(all, vec![older, newer, other_peer]);
    }

    #[test]
    fn chat_orders_by_local_arrival_not_sender_clock() {
        let store = TrustStore::open_in_memory().expect("open");
        let mut hello = chat_record(1, 7, ChatDirection::Outgoing, 1_000);
        hello.local_at = 10_000;
        // The peer's clock is far ahead; the message still arrived after hello.
        let mut reply = chat_record(2, 7, ChatDirection::Incoming, 9_999_999);
        reply.local_at = 11_000;
        // A later local send must stay after the reply despite the peer clock.
        let mut follow_up = chat_record(3, 7, ChatDirection::Outgoing, 12_000);
        follow_up.local_at = 12_000;
        for record in [&hello, &reply, &follow_up] {
            assert!(store.record_message(record).expect("record"));
        }

        let all = store.list_messages(Some([7; 16]), 10).expect("list");
        assert_eq!(all, vec![hello.clone(), reply.clone(), follow_up.clone()]);
        let newest = store.list_messages(Some([7; 16]), 1).expect("limit");
        assert_eq!(newest, vec![follow_up]);
        assert_eq!(store.unread_counts().expect("unread"), vec![([7; 16], 1)]);
    }

    #[test]
    fn chat_unread_mark_read_and_cleanup() {
        let store = TrustStore::open_in_memory().expect("open");
        let first = chat_record(1, 7, ChatDirection::Incoming, 1_000);
        let second = chat_record(2, 7, ChatDirection::Incoming, 2_000);
        let outgoing = chat_record(3, 7, ChatDirection::Outgoing, 3_000);
        let peer_b = chat_record(4, 9, ChatDirection::Incoming, 4_000);
        for record in [&first, &second, &outgoing, &peer_b] {
            assert!(store.record_message(record).expect("record"));
        }

        assert_eq!(
            store.unread_counts().expect("unread"),
            vec![([9; 16], 1), ([7; 16], 2)]
        );
        assert!(
            store
                .set_message_status(first.message_id, "read")
                .expect("status")
        );
        assert_eq!(
            store.unread_counts().expect("unread"),
            vec![([9; 16], 1), ([7; 16], 1)]
        );
        assert_eq!(store.mark_messages_read([7; 16]).expect("mark"), 1);
        assert_eq!(store.mark_messages_read([7; 16]).expect("mark again"), 0);
        assert_eq!(store.unread_counts().expect("unread"), vec![([9; 16], 1)]);
        assert_eq!(store.clear_messages(Some([7; 16])).expect("clear peer"), 3);
        assert!(
            store
                .list_messages(Some([7; 16]), 10)
                .expect("list peer")
                .is_empty()
        );
        assert_eq!(
            store.list_messages(Some([9; 16]), 10).expect("list peer"),
            vec![peer_b.clone()]
        );
        assert!(store.remove_message(peer_b.message_id).expect("remove"));
        assert!(
            !store
                .remove_message(peer_b.message_id)
                .expect("remove again")
        );

        assert!(store.record_message(&first).expect("record"));
        assert!(store.record_message(&peer_b).expect("record"));
        assert_eq!(store.clear_messages(None).expect("clear all"), 2);
        assert!(store.list_messages(None, 10).expect("list all").is_empty());
    }
}
