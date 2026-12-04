//! Public API types shared with the Flutter bridge.
//!
//! These types are deliberately plain data: `flutter_rust_bridge` maps them to
//! Dart classes. Behaviour lives in `sparkdrop-engine` and `sparkdrop-net`.

use std::fmt;

use serde::{Deserialize, Serialize};

/// Stable device identifier: the first 16 bytes of the certificate fingerprint.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct DeviceId(pub [u8; 16]);

impl fmt::Display for DeviceId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        for byte in self.0 {
            write!(f, "{byte:02x}")?;
        }
        Ok(())
    }
}

/// Device form factor, used for iconography and transfer tuning.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Platform {
    Windows,
    Macos,
    Android,
    Ios,
    Unknown,
}

/// One network path to a peer (Wi-Fi, Ethernet, USB, hotspot, Wi-Fi Direct or
/// a manually entered address).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PeerAddress {
    pub host: String,
    pub port: u16,
    /// Stable link kind: `wifi`, `ethernet`, `usb`, `hotspot`, `wifi_direct`,
    /// `manual` or `unknown`.
    pub kind: String,
    pub interface: Option<String>,
    pub rtt_ms: Option<u32>,
    pub mbps: Option<f32>,
}

/// A device visible on the local network or in the trust store.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Peer {
    pub id: DeviceId,
    pub name: String,
    pub platform: Platform,
    /// Best route, kept for clients that predate [`Peer::addresses`].
    pub address: Option<String>,
    /// Every known path, best first.
    pub addresses: Vec<PeerAddress>,
    pub trusted: bool,
    pub online: bool,
}

/// Lifecycle of a transfer session, mirrored in the UI.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TransferState {
    Idle,
    Offered,
    Accepted,
    Transferring,
    Paused,
    Verifying,
    Completed,
    Failed,
    Cancelled,
}

impl TransferState {
    /// Whether the session can still make progress.
    #[must_use]
    pub const fn is_active(self) -> bool {
        matches!(
            self,
            Self::Offered | Self::Accepted | Self::Transferring | Self::Paused | Self::Verifying
        )
    }
}

/// Progress snapshot emitted at most ten times per second.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct TransferProgress {
    pub bytes_done: u64,
    pub bytes_total: u64,
    pub files_done: u64,
    pub files_total: u64,
    pub speed_bps: u64,
    pub eta_seconds: Option<u64>,
    pub scanning: bool,
}

impl TransferProgress {
    /// Fraction complete in `0.0..=1.0`; zero when the total is unknown.
    #[must_use]
    pub fn fraction(self) -> f32 {
        if self.bytes_total == 0 {
            return 0.0;
        }
        (self.bytes_done as f64 / self.bytes_total as f64).clamp(0.0, 1.0) as f32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn device_id_displays_as_hex() {
        let id = DeviceId([0xAB; 16]);
        assert_eq!(id.to_string(), "ab".repeat(16));
    }

    #[test]
    fn progress_is_clamped() {
        let mut progress = TransferProgress {
            bytes_done: 150,
            bytes_total: 100,
            files_done: 0,
            files_total: 0,
            speed_bps: 0,
            eta_seconds: None,
            scanning: false,
        };
        assert!((progress.fraction() - 1.0).abs() < f32::EPSILON);
        progress.bytes_total = 0;
        assert!(progress.fraction().abs() < f32::EPSILON);
    }

    #[test]
    fn paused_sessions_are_active() {
        assert!(TransferState::Paused.is_active());
        assert!(!TransferState::Completed.is_active());
    }
}
