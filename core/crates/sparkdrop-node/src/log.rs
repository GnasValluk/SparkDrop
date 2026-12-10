//! Rolling diagnostic log for the node.
//!
//! The app had no log file at all: a bug report could only say "it failed".
//! Everything the network layer emits through `sparkdrop_net::diag` plus the
//! node's own session notes land in `<store dir>/logs/sparkdrop.log`. The file
//! rotates at 4 MiB into a single `.1` backup, so the directory cannot grow
//! without bound while still holding the run-up to a failure.
//!
//! Writes open, append and close the file each time. Log volume is a handful of
//! lines per session, and keeping no handle open means rotation also works on
//! Windows, where renaming an open file is refused.

use std::{
    fs::OpenOptions,
    io::Write,
    path::{Path, PathBuf},
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

use sparkdrop_net::diag::{self, Level};

/// Rotate once the current file passes this size.
const MAX_BYTES: u64 = 4 * 1024 * 1024;
const FILE_NAME: &str = "sparkdrop.log";

struct Target {
    path: PathBuf,
}

static TARGET: Mutex<Option<Target>> = Mutex::new(None);

/// Start logging into `dir`, creating it if needed. Safe to call again when a
/// second node starts with a different store: later lines follow the new path.
pub(crate) fn init(dir: &Path) -> Option<PathBuf> {
    if let Err(error) = std::fs::create_dir_all(dir) {
        eprintln!("sparkdrop: cannot create {}: {error}", dir.display());
        return None;
    }
    let path = dir.join(FILE_NAME);
    {
        let mut guard = TARGET
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        *guard = Some(Target { path: path.clone() });
    }
    // The sink is process-wide and installed once; a restart only repoints it.
    let _ = diag::install(write_line);
    Some(path)
}

/// Current log file, when logging has been initialised.
#[must_use]
pub(crate) fn path() -> Option<PathBuf> {
    TARGET
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .as_ref()
        .map(|target| target.path.clone())
}

/// Last `max_lines` lines of the log, oldest first. Includes the rotated
/// backup so the run-up to a failure survives a rotation.
#[must_use]
pub(crate) fn tail(max_lines: usize) -> Vec<String> {
    let Some(path) = path() else {
        return Vec::new();
    };
    let mut lines: Vec<String> = Vec::new();
    if let Ok(text) = std::fs::read_to_string(path.with_extension("log.1")) {
        lines.extend(text.lines().map(str::to_owned));
    }
    if let Ok(text) = std::fs::read_to_string(&path) {
        lines.extend(text.lines().map(str::to_owned));
    }
    let start = lines.len().saturating_sub(max_lines);
    lines.split_off(start)
}

fn write_line(level: Level, message: &str) {
    let line = format!("{} {:<5} {message}\n", timestamp(now_ms()), level.as_str());
    let path = {
        let guard = TARGET
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let Some(target) = guard.as_ref() else {
            return;
        };
        target.path.clone()
    };
    let size = std::fs::metadata(&path).map(|meta| meta.len()).unwrap_or(0);
    if size.saturating_add(line.len() as u64) > MAX_BYTES {
        rotate(&path);
    }
    let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&path) else {
        return;
    };
    let _ = file.write_all(line.as_bytes());
}

/// Keep one backup: `sparkdrop.log` becomes `sparkdrop.log.1`.
fn rotate(path: &Path) {
    let rotated = path.with_extension("log.1");
    let _ = std::fs::remove_file(&rotated);
    let _ = std::fs::rename(path, rotated);
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_millis() as u64)
        .unwrap_or(0)
}

/// UTC timestamp with millisecond precision. Local time would need a platform
/// timezone database for no diagnostic benefit; the zone is spelled out.
fn timestamp(ms: u64) -> String {
    let seconds = ms / 1000;
    let millis = ms % 1000;
    let days = (seconds / 86_400) as i64;
    let of_day = seconds % 86_400;
    let (year, month, day) = civil_from_days(days);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{millis:03}Z",
        of_day / 3600,
        (of_day % 3600) / 60,
        of_day % 60
    )
}

/// Days since the Unix epoch to a Gregorian date (Howard Hinnant's algorithm).
fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let shifted = days + 719_468;
    let era = if shifted >= 0 {
        shifted
    } else {
        shifted - 146_096
    } / 146_097;
    let day_of_era = (shifted - era * 146_097) as u64;
    let year_of_era =
        (day_of_era - day_of_era / 1460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let year = year_of_era as i64 + era * 400;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let month_position = (5 * day_of_year + 2) / 153;
    let day = (day_of_year - (153 * month_position + 2) / 5 + 1) as u32;
    let month = if month_position < 10 {
        month_position + 3
    } else {
        month_position - 9
    } as u32;
    (if month <= 2 { year + 1 } else { year }, month, day)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn timestamps_are_iso_utc() {
        assert_eq!(timestamp(0), "1970-01-01T00:00:00.000Z");
        assert_eq!(timestamp(1_700_000_000_000), "2023-11-14T22:13:20.000Z");
        assert_eq!(timestamp(1_700_000_000_123), "2023-11-14T22:13:20.123Z");
    }

    #[test]
    fn rotation_keeps_one_backup() {
        let dir = tempfile::tempdir().expect("temp dir");
        let path = dir.path().join(FILE_NAME);
        std::fs::write(&path, "current").expect("write");
        rotate(&path);
        assert!(!path.exists());
        let backup = path.with_extension("log.1");
        assert_eq!(
            std::fs::read_to_string(&backup).expect("read backup"),
            "current"
        );
    }
}
