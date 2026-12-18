//! Networking primitives: addresses, mutual TLS, framing and the transfer
//! session.
//!
//! Discovery, pairing and the transfer session live here. The types are shared
//! by the CLI today and by the FFI facade later, so the address model stays free
//! of UI concerns.

pub mod diag;
pub mod discovery;
pub mod framed;
pub mod journal;
pub mod link;
pub mod pairing;
pub mod probe;
pub mod session;
pub mod tls;

use std::{
    fmt,
    net::{IpAddr, Ipv6Addr, SocketAddr},
    str::FromStr,
};

use sparkdrop_proto::ErrorCode;
use thiserror::Error;

pub use discovery::{
    ANNOUNCE_INTERVAL, ANNOUNCE_INTERVAL_EARLY, Announcement, DISCOVERY_GROUP, DISCOVERY_PORT,
    DiscoveredPeer, DiscoveryError, DiscoverySession, DiscoverySource, DiscoveryTable,
    MAX_PACKET_LEN, MdnsAdvertiser, MdnsBrowser, MulticastDiscovery, PEER_TTL, PRESENCE_TTL,
    local_addresses, local_ipv4_interfaces,
};
pub use journal::{SessionId, hex_session, parse_session, random_session};
pub use link::{
    HAPPY_EYEBALLS_DELAY, LinkKind, LocalLink, ROUTE_CONNECT_TIMEOUT, ROUTE_COOLDOWN,
    RouteCandidate, RouteScore, RouteSet, RouteStats, connect_any, connect_via, local_links,
    rank_routes, route_key, route_matches_pin, same_subnet,
};
pub use pairing::{
    PAIR_TIMEOUT, PairClientOptions, PairServerOptions, PairTrust, PairedPeer, PairingError,
    PairingTicket, SasConfirm, TrustLookup, format_sas, pair_connect, pair_connect_timeout,
    pair_listen, pair_listen_timeout, pairing_now, pin_from_token, random_pairing_secret, sas_code,
};
pub use probe::{
    DEFAULT_PROBE_BYTES, MAX_PROBE_BYTES, ProbeReport, SCORE_PROBE_BYTES, SCORE_PROBE_TIMEOUT,
    probe_route, probe_route_with_timeout, probe_routes, probe_throughput, probe_throughput_via,
    probe_timeout_for, verify_peer_identity,
};
pub use session::{
    AcceptSessionFn, AcceptedSession, CONNECT_BURST, CONNECT_INTERVAL, ChatCallback, ConfirmFn,
    ConnectionLimiter, DEFAULT_MAX_BYTES, DEFAULT_MAX_ITEMS, FLAG_LAST, FileCallback, FileEvent,
    FileStatus, InboundOptions, InboundOutcome, InboundOutcomeFn, MAX_STREAMS_DESKTOP,
    MAX_STREAMS_MOBILE, Progress, ReceiveOptions, ReceiveReport, SendOptions, SendReport,
    SessionCommand, SessionCommandReceiver, parse_peer, receive_once, send_chat, send_file,
    send_path, serve_incoming,
};
pub use tls::{Identity, SERVER_NAME, fingerprint, hex_fingerprint, parse_fingerprint};

/// Everything that can go wrong on the network, disk or protocol boundary.
#[derive(Debug, Error)]
pub enum NetError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("local I/O error: {0}")]
    Local(String),
    #[error("TLS error: {0}")]
    Tls(#[from] rustls::Error),
    #[error("connection lost: {0}")]
    Disconnected(String),
    #[error("frame error: {0}")]
    Frame(#[from] sparkdrop_proto::FrameError),
    #[error("control message error: {0}")]
    Message(#[from] sparkdrop_proto::MessageError),
    #[error("path error: {0}")]
    Path(#[from] sparkdrop_engine::PathError),
    #[error("address error: {0}")]
    Addr(#[from] AddrError),
    #[error("certificate error: {0}")]
    Certificate(String),
    #[error("peer rejected the transfer ({code}): {message}")]
    Rejected { code: ErrorCode, message: String },
    #[error("peer error ({code}): {message}")]
    Peer { code: ErrorCode, message: String },
    #[error("protocol violation: {0}")]
    Protocol(String),
    #[error("file digest mismatch: expected {expected}, got {got}")]
    DigestMismatch { expected: String, got: String },
    #[error("destination already exists: {0}")]
    DestinationExists(String),
    #[error("sender is not a regular file: {0}")]
    NotAFile(String),
    #[error("path has no file name: {0}")]
    MissingFileName(String),
    #[error("invalid fingerprint: {0}")]
    InvalidFingerprint(String),
    #[error("identity file is corrupt: {0}")]
    Identity(String),
    #[error("discovery error: {0}")]
    Discovery(#[from] DiscoveryError),
}

impl NetError {
    /// Connection-level failures are worth retrying with backoff. Local disk,
    /// protocol and policy errors are not.
    #[must_use]
    pub fn is_retryable(&self) -> bool {
        matches!(self, Self::Io(_) | Self::Disconnected(_))
    }
}

/// Default control-plane port. The actual port is announced after binding.
pub const DEFAULT_PORT: u16 = 47_200;

/// mDNS service type advertised by every node.
pub const MDNS_SERVICE: &str = "_sparkdrop._tcp.local.";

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

    /// Parse a manual/QR address, falling back to `default_port` when the user
    /// typed only an IP. IPv4, IPv6, `[v6]:port`, `v6%scope` and `host:port`
    /// are all accepted.
    pub fn parse_default_port(input: &str, default_port: u16) -> Result<Self, AddrError> {
        let input = input.trim();
        if input.is_empty() {
            return Err(AddrError::Empty);
        }
        if let Ok(addr) = input.parse::<SocketAddr>() {
            return Ok(Self::new(addr.ip().to_string(), addr.port()));
        }
        if let Ok(ip) = input.parse::<IpAddr>() {
            return Ok(Self::new(ip.to_string(), default_port));
        }
        // Bracketed literal, optionally with a scope: `[fe80::1%12]`.
        if let Some(inner) = input
            .strip_prefix('[')
            .and_then(|text| text.strip_suffix(']'))
        {
            if let Some(ip) = ipv6_with_scope(inner) {
                return Ok(Self::new(ip, default_port));
            }
        }
        if let Some(ip) = ipv6_with_scope(input) {
            return Ok(Self::new(ip, default_port));
        }
        match input.rsplit_once(':') {
            Some((host, port)) if !host.is_empty() => {
                let port: u16 = port.parse().map_err(|_| AddrError::InvalidPort)?;
                if port == 0 {
                    return Err(AddrError::InvalidPort);
                }
                Ok(Self::new(host.trim_matches(['[', ']']), port))
            }
            Some(_) => Err(AddrError::MissingHost),
            None => Ok(Self::new(input, default_port)),
        }
    }
}

/// Keep a numeric IPv6 scope suffix (`fe80::1%12`) after validating the host
/// part. Named scopes are left to the socket layer, which reports a clear error.
fn ipv6_with_scope(input: &str) -> Option<String> {
    let (host, scope) = match input.split_once('%') {
        Some((host, scope)) => (host, Some(scope)),
        None => (input, None),
    };
    host.parse::<Ipv6Addr>().ok()?;
    Some(match scope {
        Some(scope) if !scope.is_empty() => format!("{host}%{scope}"),
        _ => host.to_owned(),
    })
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
    fn manual_addresses_default_to_the_control_port() {
        let addr = PeerAddr::parse_default_port("192.168.1.20", 47_200).expect("ipv4");
        assert_eq!(addr, PeerAddr::new("192.168.1.20", 47_200));
        let v6 = PeerAddr::parse_default_port("[fe80::1%12]", 47_200).expect("ipv6 scope");
        assert_eq!(v6.host, "fe80::1%12");
        assert_eq!(v6.port, 47_200);
        let v6 = PeerAddr::parse_default_port("fe80::1", 47_200).expect("bare ipv6");
        assert_eq!(v6, PeerAddr::new("fe80::1", 47_200));
        let named = PeerAddr::parse_default_port("laptop.local", 47_200).expect("hostname");
        assert_eq!(named, PeerAddr::new("laptop.local", 47_200));
        let explicit = PeerAddr::parse_default_port("laptop.local:47201", 47_200).expect("port");
        assert_eq!(explicit.port, 47_201);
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
