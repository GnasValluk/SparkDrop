//! Networking primitives: discovery, addresses and (from M5) TLS sessions.
//!
//! v0.1 only contains the address model and constants; transport code lands in
//! milestones M1–M5. Keeping the model here lets the CLI and UI agree on one
//! representation from day one.

use std::{fmt, net::SocketAddr, str::FromStr};

use thiserror::Error;

/// Default control-plane port. The actual port is announced after binding.
pub const DEFAULT_PORT: u16 = 47_200;

/// mDNS service type advertised by every node.
pub const MDNS_SERVICE: &str = "_meshgate._tcp.local.";

/// A peer address as entered by a user or read from a QR code.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct PeerAddr {
    pub host: String,
    pub port: u16,
}

impl PeerAddr {
    #[must_use]
    pub fn new(host: impl Into<String>, port: u16) -> Self {
        Self {
            host: host.into(),
            port,
        }
    }

    /// Parse `host:port`, accepting bracketed IPv6 literals.
    pub fn parse(input: &str) -> Result<Self, AddrError> {
        let input = input.trim();
        if input.is_empty() {
            return Err(AddrError::Empty);
        }

        // Try the standard parser first; it understands `[::1]:47200`.
        if let Ok(addr) = input.parse::<SocketAddr>() {
            return Ok(Self::new(addr.ip().to_string(), addr.port()));
        }

        let (host, port) = input.rsplit_once(':').ok_or(AddrError::MissingPort)?;
        if host.is_empty() {
            return Err(AddrError::MissingHost);
        }
        let port: u16 = port.parse().map_err(|_| AddrError::InvalidPort)?;
        if port == 0 {
            return Err(AddrError::InvalidPort);
        }
        Ok(Self::new(host.trim_matches(['[', ']']), port))
    }
}

impl fmt::Display for PeerAddr {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.host.contains(':') {
            write!(f, "[{}]:{}", self.host, self.port)
        } else {
            write!(f, "{}:{}", self.host, self.port)
        }
    }
}

impl FromStr for PeerAddr {
    type Err = AddrError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::parse(s)
    }
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum AddrError {
    #[error("address is empty")]
    Empty,
    #[error("address must include a port, e.g. 192.168.1.20:47200")]
    MissingPort,
    #[error("address is missing a host")]
    MissingHost,
    #[error("port must be between 1 and 65535")]
    InvalidPort,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ipv4() {
        let addr = PeerAddr::parse("192.168.1.20:47200").expect("valid");
        assert_eq!(addr, PeerAddr::new("192.168.1.20", 47_200));
        assert_eq!(addr.to_string(), "192.168.1.20:47200");
    }

    #[test]
    fn parses_hostname() {
        let addr = PeerAddr::parse("  laptop.local:47201 ").expect("valid");
        assert_eq!(addr.host, "laptop.local");
        assert_eq!(addr.port, 47_201);
    }

    #[test]
    fn parses_ipv6() {
        let addr = PeerAddr::parse("[fe80::1]:47200").expect("valid");
        assert_eq!(addr.host, "fe80::1");
        assert_eq!(addr.to_string(), "[fe80::1]:47200");
    }

    #[test]
    fn rejects_missing_port() {
        assert_eq!(PeerAddr::parse("laptop.local"), Err(AddrError::MissingPort));
    }

    #[test]
    fn rejects_zero_port() {
        assert_eq!(
            PeerAddr::parse("laptop.local:0"),
            Err(AddrError::InvalidPort)
        );
    }

    #[test]
    fn rejects_empty() {
        assert_eq!(PeerAddr::parse("   "), Err(AddrError::Empty));
    }
}
