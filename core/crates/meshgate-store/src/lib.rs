//! Durable state for Meshgate.
//!
//! The schema is created once and migrated forward. `SCHEMA_VERSION` is stored
//! in SQLite's `user_version` pragma; a build refuses to open a database from
//! a newer major version instead of silently corrupting it.

use thiserror::Error;

/// Current schema version. Bump on every migration.
pub const SCHEMA_VERSION: u32 = 1;

/// SQL executed when creating a fresh database.
pub const SCHEMA_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS trusted_devices (
    device_id   BLOB PRIMARY KEY NOT NULL,
    name        TEXT NOT NULL,
    platform    TEXT NOT NULL,
    fingerprint BLOB NOT NULL,
    paired_at   INTEGER NOT NULL,
    last_seen   INTEGER,
    auto_accept INTEGER NOT NULL DEFAULT 0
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
    started_at    INTEGER NOT NULL,
    finished_at   INTEGER,
    error_code    TEXT
);

CREATE INDEX IF NOT EXISTS idx_transfers_started_at
    ON transfers (started_at DESC);

CREATE TABLE IF NOT EXISTS settings (
    key   TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
);
"#;

/// Paths owned by the store inside the platform app-data directory.
#[derive(Debug, Clone)]
pub struct StorePaths {
    pub database: std::path::PathBuf,
    pub state_dir: std::path::PathBuf,
    pub log_dir: std::path::PathBuf,
}

impl StorePaths {
    /// Derive store paths from an application data root.
    #[must_use]
    pub fn from_data_root(root: impl Into<std::path::PathBuf>) -> Self {
        let root = root.into();
        Self {
            database: root.join("meshgate.sqlite3"),
            state_dir: root.join("sessions"),
            log_dir: root.join("logs"),
        }
    }
}

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("database schema version {found} is newer than supported version {supported}")]
    SchemaTooNew { found: u32, supported: u32 },
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn schema_contains_core_tables() {
        for table in ["trusted_devices", "transfers", "settings"] {
            assert!(SCHEMA_SQL.contains(table), "schema is missing {table}");
        }
    }

    #[test]
    fn store_paths_are_nested_under_root() {
        let paths = StorePaths::from_data_root("/tmp/meshgate");
        assert!(paths.database.starts_with("/tmp/meshgate"));
        assert!(paths.state_dir.ends_with("sessions"));
        assert!(paths.log_dir.ends_with("logs"));
    }
}
