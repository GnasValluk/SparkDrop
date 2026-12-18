//! Local-network peer discovery (`plan.md` §4.1).
//!
//! Three mechanisms feed one table keyed by `device_id`:
//!
//! * UDP multicast announcements (primary, works without mDNS support),
//! * mDNS `_sparkdrop._tcp.local.` records (best effort, desktop friendly),
//! * manual addresses entered by the user (handled directly by the CLI).
//!
//! Multicast announcements are compact binary packets: a magic header, the
//! device identity and the control-plane port. The same metadata is published
//! as mDNS TXT properties, where the full certificate fingerprint is included
//! so a discovered peer can be pinned before the TLS handshake.

use std::{
    collections::HashMap,
    fmt, io,
    net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4},
    ops::{BitOr, BitOrAssign},
    time::{Duration, Instant},
};

use if_addrs::{IfAddr, get_if_addrs};
use mdns_sd::{Receiver as MdnsReceiver, ServiceDaemon, ServiceEvent, ServiceInfo};
use socket2::{Domain, Protocol, Socket, Type};
use sparkdrop_proto::{MDNS_SERVICE, PROTOCOL_VERSION, Platform};
use thiserror::Error;
use tokio::net::UdpSocket;

use crate::{
    PeerAddr,
    tls::{Identity, hex_fingerprint, parse_fingerprint},
};

/// IPv4 multicast group used for announcements (`239.255.0.0/16`).
pub const DISCOVERY_GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 42, 42);

/// Fixed UDP port used for announcements. It never changes with the TCP port.
pub const DISCOVERY_PORT: u16 = 47_201;

/// First announce is repeated every second for ten seconds so a device that
/// just opened the app appears immediately on its peers.
pub const ANNOUNCE_INTERVAL_EARLY: Duration = Duration::from_secs(1);
pub const ANNOUNCE_EARLY_WINDOW: Duration = Duration::from_secs(10);

/// Steady-state announce interval once the peer has been visible for a while.
///
/// Two seconds keeps online/offline state fresh on both sides while the packet
/// stays tiny (~100 B, so ~50 B/s per interface). Losing a single multicast
/// packet is harmless; the receiver tolerates two misses and the node confirms
/// reachability over TCP before ever flipping a device offline.
pub const ANNOUNCE_INTERVAL: Duration = Duration::from_secs(2);

/// A peer that has not been seen for this long is dropped from the table.
pub const PEER_TTL: Duration = Duration::from_secs(20);

/// How often the multicast sockets and mDNS advertisement are reconciled with
/// the host's current interface list. Wi-Fi reconnects, hotspots and USB
/// tethering can replace the address after startup; sockets bound to the old
/// interface never see or reach the new network.
const NETWORK_REFRESH_INTERVAL: Duration = Duration::from_secs(2);

/// Upper bound on addresses remembered for one peer. The freshest address is
/// always first; older addresses remain as fallback routes until they age out
/// of the discovery table.
const MAX_PEER_ADDRESSES: usize = 8;

/// How recently a peer must have announced to be listed as live by discovery.
///
/// Covers two missed announces plus slack. Once this window passes the node
/// stops trusting multicast alone and verifies the peer with a short TCP
/// connect before reporting it offline, so a lossy Wi-Fi link does not make a
/// running device flicker offline.
pub const PRESENCE_TTL: Duration = Duration::from_secs(5);

/// Multicast packet magic, wire version and size limits.
const MAGIC: &[u8; 4] = b"MGD1";
const WIRE_VERSION: u8 = 1;
const FIXED_LEN: usize = 4 + 1 + 16 + 2 + 1 + 2 + 32 + 1;
/// Optional trailer added after the display name. Peers that predate it stop
/// reading at the name and simply ignore these bytes.
const APP_TRAILER_MAGIC: &[u8; 4] = b"SDV1";
/// Reject oversized datagrams before parsing.
pub const MAX_PACKET_LEN: usize = 1024;
/// Longest accepted display name (also bounded by the one-byte length field).
pub const MAX_NAME_LEN: usize = 255;
/// Longest accepted application version string.
pub const MAX_APP_VERSION_LEN: usize = 32;

/// One multicast announcement.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Announcement {
    pub device_id: [u8; 16],
    pub name: String,
    pub platform: Platform,
    /// Highest control protocol version the sender speaks.
    pub protocol: u16,
    /// TCP port of the receiver/control plane.
    pub port: u16,
    pub fingerprint: [u8; 32],
    /// Human-readable application version (`0.3.1`). Optional on the wire so
    /// older releases stay compatible.
    pub app_version: String,
}

impl Announcement {
    /// Build an announcement for this device.
    #[must_use]
    pub fn new(
        identity: &Identity,
        name: impl Into<String>,
        platform: Platform,
        port: u16,
    ) -> Self {
        Self {
            device_id: identity.device_id(),
            name: name.into(),
            platform,
            protocol: PROTOCOL_VERSION,
            port,
            fingerprint: identity.fingerprint(),
            app_version: env!("CARGO_PKG_VERSION").to_owned(),
        }
    }

    /// Reject records whose `device_id` is not the fingerprint prefix.
    pub fn validate(&self) -> Result<(), DiscoveryError> {
        let mut prefix = [0_u8; 16];
        prefix.copy_from_slice(&self.fingerprint[..16]);
        if self.device_id != prefix {
            return Err(DiscoveryError::DeviceIdMismatch);
        }
        if self.port == 0 {
            return Err(DiscoveryError::Invalid("port must not be zero"));
        }
        if self.name.is_empty() {
            return Err(DiscoveryError::Invalid("device name is empty"));
        }
        if self.name.len() > MAX_NAME_LEN {
            return Err(DiscoveryError::Invalid("device name is too long"));
        }
        if self.name.chars().any(char::is_control) {
            return Err(DiscoveryError::Invalid(
                "device name contains control characters",
            ));
        }
        Ok(())
    }

    /// Encode as a multicast datagram.
    #[must_use]
    pub fn encode(&self) -> Vec<u8> {
        let name = self.name.as_bytes();
        let app = self.app_version.as_bytes();
        let app_len = app.len().min(MAX_APP_VERSION_LEN);
        let trailer = if app_len == 0 { 0 } else { 5 + app_len };
        let mut out = Vec::with_capacity(FIXED_LEN + name.len() + trailer);
        out.extend_from_slice(MAGIC);
        out.push(WIRE_VERSION);
        out.extend_from_slice(&self.device_id);
        out.extend_from_slice(&self.protocol.to_le_bytes());
        out.push(platform_to_byte(self.platform));
        out.extend_from_slice(&self.port.to_le_bytes());
        out.extend_from_slice(&self.fingerprint);
        out.push(u8::try_from(name.len()).unwrap_or(u8::MAX));
        out.extend_from_slice(&name[..name.len().min(MAX_NAME_LEN)]);
        if app_len > 0 {
            out.extend_from_slice(APP_TRAILER_MAGIC);
            out.push(u8::try_from(app_len).unwrap_or(u8::MAX));
            out.extend_from_slice(&app[..app_len]);
        }
        out
    }

    /// Decode and validate a multicast datagram.
    pub fn decode(bytes: &[u8]) -> Result<Self, DiscoveryError> {
        if bytes.len() > MAX_PACKET_LEN {
            return Err(DiscoveryError::TooLarge(bytes.len()));
        }
        if bytes.len() < FIXED_LEN {
            return Err(DiscoveryError::TooShort);
        }
        if &bytes[..4] != MAGIC {
            return Err(DiscoveryError::BadMagic);
        }
        if bytes[4] != WIRE_VERSION {
            return Err(DiscoveryError::WireVersion(bytes[4]));
        }
        let mut device_id = [0_u8; 16];
        device_id.copy_from_slice(&bytes[5..21]);
        let protocol = u16::from_le_bytes([bytes[21], bytes[22]]);
        let platform = platform_from_byte(bytes[23]);
        let port = u16::from_le_bytes([bytes[24], bytes[25]]);
        let mut fingerprint = [0_u8; 32];
        fingerprint.copy_from_slice(&bytes[26..58]);
        let name_len = usize::from(bytes[58]);
        let start = FIXED_LEN;
        let end = start
            .checked_add(name_len)
            .ok_or(DiscoveryError::Malformed)?;
        if bytes.len() < end {
            return Err(DiscoveryError::Malformed);
        }
        let name = std::str::from_utf8(&bytes[start..end])
            .map_err(|_| DiscoveryError::Malformed)?
            .to_owned();
        let app_version = decode_app_trailer(&bytes[end..]);
        let announcement = Self {
            device_id,
            name,
            platform,
            protocol,
            port,
            fingerprint,
            app_version,
        };
        announcement.validate()?;
        Ok(announcement)
    }
}

/// Read the optional version trailer. Malformed trailers are ignored: an old
/// or broken peer must never make discovery fail.
fn decode_app_trailer(rest: &[u8]) -> String {
    if rest.len() < 5 || &rest[..4] != APP_TRAILER_MAGIC {
        return String::new();
    }
    let len = usize::from(rest[4]);
    if len == 0 || len > MAX_APP_VERSION_LEN || rest.len() < 5 + len {
        return String::new();
    }
    std::str::from_utf8(&rest[5..5 + len])
        .ok()
        .filter(|text| !text.chars().any(char::is_control))
        .map(str::to_owned)
        .unwrap_or_default()
}

/// Errors produced while encoding or parsing detection records.
#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum DiscoveryError {
    #[error("discovery packet is too short")]
    TooShort,
    #[error("discovery packet is too large ({0} bytes)")]
    TooLarge(usize),
    #[error("discovery packet has the wrong magic")]
    BadMagic,
    #[error("unsupported discovery wire version {0}")]
    WireVersion(u8),
    #[error("discovery packet is malformed")]
    Malformed,
    #[error("discovery record is invalid: {0}")]
    Invalid(&'static str),
    #[error("discovery device id does not match its fingerprint")]
    DeviceIdMismatch,
}

/// Which discovery mechanisms contributed to a peer record.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct DiscoverySource(u8);

impl DiscoverySource {
    pub const MULTICAST: Self = Self(0b0001);
    pub const MDNS: Self = Self(0b0010);
    pub const MANUAL: Self = Self(0b0100);
    /// A direct announcement sent to one address, used to bootstrap USB,
    /// hotspot and Wi-Fi Direct paths where multicast may not cross.
    pub const UNICAST: Self = Self(0b1000);

    #[must_use]
    pub fn contains(self, other: Self) -> bool {
        self.0 & other.0 == other.0
    }

    #[must_use]
    pub fn is_empty(self) -> bool {
        self.0 == 0
    }
}

impl BitOr for DiscoverySource {
    type Output = Self;

    fn bitor(self, rhs: Self) -> Self::Output {
        Self(self.0 | rhs.0)
    }
}

impl BitOrAssign for DiscoverySource {
    fn bitor_assign(&mut self, rhs: Self) {
        self.0 |= rhs.0;
    }
}

/// A peer observed on the local network.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DiscoveredPeer {
    pub device_id: [u8; 16],
    pub name: String,
    pub platform: Platform,
    pub version: u16,
    /// Application version advertised by the peer, when it sent one.
    pub app_version: String,
    pub port: u16,
    /// Full fingerprint when the source carried it; mDNS peers may omit it.
    pub fingerprint: Option<[u8; 32]>,
    pub addresses: Vec<IpAddr>,
    pub sources: DiscoverySource,
    pub last_seen: Instant,
}

impl DiscoveredPeer {
    /// Build a multicast peer record for `announcement` from `addr`.
    #[must_use]
    pub fn from_announcement(announcement: &Announcement, addr: IpAddr, now: Instant) -> Self {
        Self {
            device_id: announcement.device_id,
            name: announcement.name.clone(),
            platform: announcement.platform,
            version: announcement.protocol,
            app_version: announcement.app_version.clone(),
            port: announcement.port,
            fingerprint: Some(announcement.fingerprint),
            addresses: vec![addr],
            sources: DiscoverySource::MULTICAST,
            last_seen: now,
        }
    }

    /// Build a peer record from a direct (unicast) announcement.
    #[must_use]
    pub fn from_unicast(announcement: &Announcement, addr: IpAddr, now: Instant) -> Self {
        let mut peer = Self::from_announcement(announcement, addr, now);
        peer.sources = DiscoverySource::UNICAST;
        peer
    }

    /// Best address to connect to: prefer a non-loopback IPv4 literal.
    #[must_use]
    pub fn addr(&self) -> Option<PeerAddr> {
        let mut best = self.addresses.first()?;
        for candidate in &self.addresses[1..] {
            if address_rank(candidate) < address_rank(best) {
                best = candidate;
            }
        }
        Some(PeerAddr::new(best.to_string(), self.port))
    }

    /// Lower-case fingerprint for display, if known.
    #[must_use]
    pub fn fingerprint_hex(&self) -> Option<String> {
        self.fingerprint.map(hex_fingerprint)
    }
}

fn address_rank(addr: &IpAddr) -> u8 {
    match addr {
        IpAddr::V4(ip) if !ip.is_loopback() => 0,
        IpAddr::V4(_) => 1,
        IpAddr::V6(ip) if !ip.is_loopback() => 2,
        IpAddr::V6(_) => 3,
    }
}

/// The merged discovery table. One entry per `device_id`.
#[derive(Debug)]
pub struct DiscoveryTable {
    peers: HashMap<[u8; 16], DiscoveredPeer>,
    ttl: Duration,
}

impl Default for DiscoveryTable {
    fn default() -> Self {
        Self::new()
    }
}

impl DiscoveryTable {
    #[must_use]
    pub fn new() -> Self {
        Self::with_ttl(PEER_TTL)
    }

    #[must_use]
    pub fn with_ttl(ttl: Duration) -> Self {
        Self {
            peers: HashMap::new(),
            ttl,
        }
    }

    /// Insert or merge a record. Records for the same `device_id` merge their
    /// addresses and sources, and keep the freshest metadata.
    pub fn observe(&mut self, peer: DiscoveredPeer) {
        match self.peers.entry(peer.device_id) {
            std::collections::hash_map::Entry::Occupied(mut entry) => {
                entry.get_mut().merge(peer);
            }
            std::collections::hash_map::Entry::Vacant(entry) => {
                entry.insert(peer);
            }
        }
    }

    #[must_use]
    pub fn get(&self, device_id: &[u8; 16]) -> Option<&DiscoveredPeer> {
        self.peers.get(device_id)
    }

    #[must_use]
    pub fn len(&self) -> usize {
        self.peers.len()
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.peers.is_empty()
    }

    /// Remove peers that have not been seen within the TTL.
    pub fn prune(&mut self, now: Instant) -> usize {
        let before = self.peers.len();
        let ttl = self.ttl;
        self.peers
            .retain(|_, peer| now.saturating_duration_since(peer.last_seen) <= ttl);
        before - self.peers.len()
    }

    /// All live peers, sorted by name and then device id for stable output.
    #[must_use]
    pub fn list(&self) -> Vec<DiscoveredPeer> {
        self.sorted(self.peers.values().cloned())
    }

    /// Peers seen within `max_age` of `now`, sorted by name and device id.
    ///
    /// The table keeps records for [`PEER_TTL`] so brief gaps do not lose
    /// addresses, but presence consumers should use this window so a device
    /// that stopped announcing is reported offline promptly instead of staying
    /// "online" until the full table TTL expires.
    #[must_use]
    pub fn list_fresh(&self, now: Instant, max_age: Duration) -> Vec<DiscoveredPeer> {
        self.sorted(
            self.peers
                .values()
                .filter(|peer| now.saturating_duration_since(peer.last_seen) <= max_age)
                .cloned(),
        )
    }

    fn sorted(&self, peers: impl Iterator<Item = DiscoveredPeer>) -> Vec<DiscoveredPeer> {
        let mut peers: Vec<_> = peers.collect();
        peers.sort_by(|left, right| {
            left.name
                .to_lowercase()
                .cmp(&right.name.to_lowercase())
                .then_with(|| left.device_id.cmp(&right.device_id))
        });
        peers
    }
}

impl DiscoveredPeer {
    fn merge(&mut self, other: Self) {
        // `device_id` is the fingerprint prefix, so a different fingerprint for
        // the same id would mean a SHA-256 prefix collision. Keep the first one.
        if self.fingerprint.is_none() {
            self.fingerprint = other.fingerprint;
        }
        let fresh = other.last_seen > self.last_seen;
        if fresh {
            self.last_seen = other.last_seen;
            self.name = other.name;
            self.platform = other.platform;
            self.version = other.version;
            if !other.app_version.is_empty() {
                self.app_version = other.app_version;
            }
            self.port = other.port;
        } else if self.app_version.is_empty() && !other.app_version.is_empty() {
            self.app_version = other.app_version;
        }
        if fresh {
            // The address a device just announced from is its current path.
            // Keep old addresses only as fallback routes, never ahead of the
            // freshest one, so a reassigned DHCP lease cannot starve probing of
            // the address the peer actually uses now.
            let mut merged = other.addresses;
            for addr in self.addresses.drain(..) {
                if !merged.contains(&addr) && merged.len() < MAX_PEER_ADDRESSES {
                    merged.push(addr);
                }
            }
            merged.truncate(MAX_PEER_ADDRESSES);
            self.addresses = merged;
        } else {
            for addr in other.addresses {
                if !self.addresses.contains(&addr) && self.addresses.len() < MAX_PEER_ADDRESSES {
                    self.addresses.push(addr);
                }
            }
        }
        self.sources |= other.sources;
    }
}

/// A UDP multicast socket joined to [`DISCOVERY_GROUP`] on every IPv4
/// interface, plus one sender per interface so Wi-Fi and Ethernet both hear us.
#[derive(Debug)]
pub struct MulticastDiscovery {
    listener: UdpSocket,
    senders: Vec<UdpSocket>,
    port: u16,
}

impl MulticastDiscovery {
    /// Bind the default discovery port.
    pub async fn bind() -> Result<Self, io::Error> {
        Self::bind_port(DISCOVERY_PORT).await
    }

    /// Bind a custom port, joining the group on all active IPv4 interfaces.
    pub async fn bind_port(port: u16) -> Result<Self, io::Error> {
        let interfaces = local_ipv4_interfaces();
        Self::bind_port_with(port, &interfaces).await
    }

    /// Bind on an explicit interface list. Used by tests.
    pub async fn bind_port_with(port: u16, interfaces: &[Ipv4Addr]) -> Result<Self, io::Error> {
        let listener = listener_socket(port, interfaces)?;
        let listener = UdpSocket::from_std(listener)?;
        let senders = sender_sockets(interfaces)?;
        Ok(Self {
            listener,
            senders,
            port,
        })
    }

    /// The bound UDP address (useful for tests and diagnostics).
    pub fn local_addr(&self) -> io::Result<SocketAddr> {
        self.listener.local_addr()
    }

    /// Send one announcement through every interface sender.
    pub async fn send(&self, announcement: &Announcement) -> Result<usize, io::Error> {
        let packet = announcement.encode();
        let target = SocketAddr::V4(SocketAddrV4::new(DISCOVERY_GROUP, self.port));
        let mut sent = 0;
        for sender in &self.senders {
            if sender.send_to(&packet, target).await.is_ok() {
                sent += 1;
            }
        }
        Ok(sent)
    }

    /// Send one announcement to an explicit address (unicast fallback/tests).
    pub async fn send_to(
        &self,
        announcement: &Announcement,
        target: SocketAddr,
    ) -> Result<usize, io::Error> {
        self.listener.send_to(&announcement.encode(), target).await
    }

    /// Receive one datagram. Invalid packets are ignored (`Ok(None)`).
    pub async fn recv(&self) -> Result<Option<(Announcement, SocketAddr)>, io::Error> {
        let mut buffer = [0_u8; MAX_PACKET_LEN + 1];
        loop {
            let (read, from) = self.listener.recv_from(&mut buffer).await?;
            if let Ok(announcement) = Announcement::decode(&buffer[..read]) {
                return Ok(Some((announcement, from)));
            }
        }
    }

    /// Drain every datagram that is already queued, without blocking.
    pub fn try_recv(&self) -> Option<(Announcement, SocketAddr)> {
        let mut buffer = [0_u8; MAX_PACKET_LEN + 1];
        loop {
            match self.listener.try_recv_from(&mut buffer) {
                Ok((read, from)) => {
                    if let Ok(announcement) = Announcement::decode(&buffer[..read]) {
                        return Some((announcement, from));
                    }
                }
                Err(error) if error.kind() == io::ErrorKind::WouldBlock => return None,
                Err(_) => return None,
            }
        }
    }
}

/// mDNS browser. Kept separate from the advertiser so both can shut down
/// independently.
pub struct MdnsBrowser {
    daemon: ServiceDaemon,
    receiver: MdnsReceiver<ServiceEvent>,
}

impl fmt::Debug for MdnsBrowser {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("MdnsBrowser").finish_non_exhaustive()
    }
}

impl MdnsBrowser {
    /// Start browsing `_sparkdrop._tcp.local.`. Fails when the daemon cannot
    /// start, e.g. on a host without multicast support.
    pub fn start() -> Result<Self, io::Error> {
        let daemon = ServiceDaemon::new().map_err(to_io)?;
        let receiver = daemon.browse(MDNS_SERVICE).map_err(to_io)?;
        Ok(Self { daemon, receiver })
    }

    /// Non-blocking poll for one resolved peer.
    pub fn try_recv(&self) -> Option<DiscoveredPeer> {
        loop {
            match self.receiver.try_recv() {
                Ok(ServiceEvent::ServiceResolved(resolved)) => {
                    if let Some(peer) = peer_from_resolved(&resolved) {
                        return Some(peer);
                    }
                }
                Ok(_) => {}
                Err(_) => return None,
            }
        }
    }

    /// Stop browsing and shut the daemon down.
    pub fn shutdown(&self) {
        let _ = self.daemon.stop_browse(MDNS_SERVICE);
        let _ = self.daemon.shutdown();
    }
}

/// mDNS advertiser for one device.
pub struct MdnsAdvertiser {
    daemon: ServiceDaemon,
    fullname: String,
}

impl fmt::Debug for MdnsAdvertiser {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("MdnsAdvertiser")
            .field("fullname", &self.fullname)
            .finish_non_exhaustive()
    }
}

impl MdnsAdvertiser {
    /// Register the device. `addresses` should contain every local address the
    /// peer may connect to.
    pub fn start(announcement: &Announcement, addresses: &[IpAddr]) -> Result<Self, io::Error> {
        if addresses.is_empty() {
            return Err(io::Error::new(
                io::ErrorKind::AddrNotAvailable,
                "no local address to advertise over mDNS",
            ));
        }
        let instances = hex16(announcement.device_id);
        let instance = format!("sparkdrop-{}", &instances[..8]);
        let host = format!("sparkdrop-{}.local.", &instances[..8]);
        let mut properties = HashMap::new();
        properties.insert("id".to_owned(), instances);
        properties.insert("name".to_owned(), announcement.name.clone());
        properties.insert(
            "type".to_owned(),
            platform_name(announcement.platform).to_owned(),
        );
        properties.insert("ver".to_owned(), announcement.protocol.to_string());
        if !announcement.app_version.is_empty() {
            properties.insert("app".to_owned(), announcement.app_version.clone());
        }
        properties.insert("port".to_owned(), announcement.port.to_string());
        properties.insert("fp".to_owned(), hex_fingerprint(announcement.fingerprint));

        let info = ServiceInfo::new(
            MDNS_SERVICE,
            &instance,
            &host,
            addresses,
            announcement.port,
            properties,
        )
        .map_err(to_io)?;
        let daemon = ServiceDaemon::new().map_err(to_io)?;
        daemon.register(info).map_err(to_io)?;
        let fullname = format!("{instance}.{MDNS_SERVICE}");
        Ok(Self { daemon, fullname })
    }

    /// Unregister and shut down.
    pub fn shutdown(&self) {
        let _ = self.daemon.unregister(&self.fullname);
        let _ = self.daemon.shutdown();
    }
}

fn peer_from_resolved(resolved: &mdns_sd::ResolvedService) -> Option<DiscoveredPeer> {
    let properties = resolved.get_properties();
    let device_id = properties
        .get_property_val_str("id")
        .and_then(parse_hex16)
        .or_else(|| {
            properties
                .get_property_val_str("fp")
                .and_then(|text| parse_fingerprint(text).ok())
                .map(|fingerprint| {
                    let mut id = [0_u8; 16];
                    id.copy_from_slice(&fingerprint[..16]);
                    id
                })
        })?;
    let fingerprint = properties
        .get_property_val_str("fp")
        .and_then(|text| parse_fingerprint(text).ok());
    if let Some(fingerprint) = fingerprint {
        let mut prefix = [0_u8; 16];
        prefix.copy_from_slice(&fingerprint[..16]);
        if prefix != device_id {
            return None;
        }
    }
    let name = properties
        .get_property_val_str("name")
        .filter(|name| !name.is_empty())
        .map_or_else(
            || mdns_sd::instance_name_unescaped(resolved.get_fullname()),
            str::to_owned,
        );
    if name.len() > MAX_NAME_LEN || name.chars().any(char::is_control) {
        return None;
    }
    let platform = properties
        .get_property_val_str("type")
        .map_or(Platform::Unknown, platform_from_name);
    let version = properties
        .get_property_val_str("ver")
        .and_then(|text| text.parse::<u16>().ok())
        .unwrap_or(PROTOCOL_VERSION);
    let app_version = properties
        .get_property_val_str("app")
        .filter(|text| {
            !text.is_empty()
                && text.len() <= MAX_APP_VERSION_LEN
                && !text.chars().any(char::is_control)
        })
        .unwrap_or_default()
        .to_owned();
    let port = resolved.get_port();
    if port == 0 {
        return None;
    }
    let addresses: Vec<IpAddr> = resolved
        .get_addresses()
        .iter()
        .map(mdns_sd::ScopedIp::to_ip_addr)
        .collect();
    if addresses.is_empty() {
        return None;
    }
    Some(DiscoveredPeer {
        device_id,
        name,
        platform,
        version,
        app_version,
        port,
        fingerprint,
        addresses,
        sources: DiscoverySource::MDNS,
        last_seen: Instant::now(),
    })
}

/// A best-effort discovery session used by the CLI and the future UI facade.
///
/// Multicast, mDNS and the advertiser are all optional: a failure is recorded
/// in [`DiscoverySession::warnings`] and the remaining mechanisms keep working.
#[derive(Debug)]
pub struct DiscoverySession {
    multicast: Option<MulticastDiscovery>,
    browser: Option<MdnsBrowser>,
    advertiser: Option<MdnsAdvertiser>,
    table: DiscoveryTable,
    announcement: Option<Announcement>,
    warnings: Vec<String>,
    started: Instant,
    next_announce: Instant,
    /// IPv4 interface list the multicast listener/senders are currently bound to.
    ipv4_interfaces: Vec<Ipv4Addr>,
    /// Addresses included in the current mDNS advertisement.
    advertised_addresses: Vec<IpAddr>,
    last_network_check: Instant,
}

impl DiscoverySession {
    /// Start every mechanism that the host allows.
    pub async fn start(announcement: Option<Announcement>) -> Self {
        let mut warnings = Vec::new();
        let ipv4_interfaces = local_ipv4_interfaces();
        let multicast =
            match MulticastDiscovery::bind_port_with(DISCOVERY_PORT, &ipv4_interfaces).await {
                Ok(socket) => Some(socket),
                Err(error) => {
                    warnings.push(format!("UDP multicast discovery disabled: {error}"));
                    None
                }
            };
        let browser = match MdnsBrowser::start() {
            Ok(browser) => Some(browser),
            Err(error) => {
                warnings.push(format!("mDNS discovery disabled: {error}"));
                None
            }
        };
        let mut advertised_addresses = Vec::new();
        let advertiser = if let Some(announcement) = &announcement {
            let addresses = local_addresses();
            match MdnsAdvertiser::start(announcement, &addresses) {
                Ok(advertiser) => {
                    advertised_addresses = addresses;
                    Some(advertiser)
                }
                Err(error) => {
                    warnings.push(format!("mDNS advertisement disabled: {error}"));
                    None
                }
            }
        } else {
            None
        };
        let now = Instant::now();
        Self {
            multicast,
            browser,
            advertiser,
            table: DiscoveryTable::new(),
            announcement,
            warnings,
            started: now,
            next_announce: now,
            ipv4_interfaces,
            advertised_addresses,
            last_network_check: now,
        }
    }

    fn push_warning(&mut self, message: String) {
        // Interface refreshes retry every two seconds; do not fill the warning
        // list with the same failure text over and over.
        if self
            .warnings
            .iter()
            .rev()
            .take(8)
            .any(|item| item == &message)
        {
            return;
        }
        if self.warnings.len() >= 50 {
            self.warnings.remove(0);
        }
        self.warnings.push(message);
    }

    /// Reconcile discovery sockets and the mDNS advertisement with the host's
    /// current interfaces. Runs at most every [`NETWORK_REFRESH_INTERVAL`].
    async fn refresh_network(&mut self) {
        let now = Instant::now();
        if now.saturating_duration_since(self.last_network_check) < NETWORK_REFRESH_INTERVAL {
            return;
        }
        self.last_network_check = now;

        let interfaces = local_ipv4_interfaces();
        let interfaces_changed = interfaces != self.ipv4_interfaces;
        if interfaces_changed {
            self.ipv4_interfaces.clone_from(&interfaces);
        }
        if self.multicast.is_none() || interfaces_changed {
            // Drop the old listener first: the fixed discovery port must be
            // free again before rebinding, especially on Windows where
            // SO_REUSEADDR does not permit a second exclusive bind cleanly.
            self.multicast = None;
            match MulticastDiscovery::bind_port_with(DISCOVERY_PORT, &interfaces).await {
                Ok(socket) => {
                    self.multicast = Some(socket);
                    // Announce immediately on the new network instead of waiting
                    // for the steady-state interval.
                    self.next_announce = Instant::now();
                    self.started = Instant::now();
                }
                Err(error) => {
                    self.push_warning(format!("UDP multicast discovery disabled: {error}"));
                }
            }
        }

        if interfaces_changed || self.browser.is_none() {
            // mdns-sd owns its own sockets and caches interface addresses. A
            // daemon started on the old Wi-Fi address would keep answering
            // queries with a stale route, so restart the browser when the
            // host interface list changes. Also retry a browser that failed to
            // start on a host where multicast became available later.
            if let Some(existing) = self.browser.take() {
                existing.shutdown();
            }
            match MdnsBrowser::start() {
                Ok(browser) => self.browser = Some(browser),
                Err(error) => {
                    self.push_warning(format!("mDNS discovery disabled: {error}"));
                }
            }
        }

        if let Some(announcement) = self.announcement.clone() {
            let addresses = local_addresses();
            let changed = addresses != self.advertised_addresses;
            let missing = self.advertiser.is_none();
            if changed || missing {
                if let Some(existing) = self.advertiser.take() {
                    existing.shutdown();
                }
                match MdnsAdvertiser::start(&announcement, &addresses) {
                    Ok(advertiser) => {
                        self.advertiser = Some(advertiser);
                        self.advertised_addresses = addresses;
                    }
                    Err(error) => {
                        self.advertised_addresses.clear();
                        self.push_warning(format!("mDNS advertisement disabled: {error}"));
                    }
                }
            }
        }
    }

    /// Non-fatal problems encountered while starting discovery.
    #[must_use]
    pub fn warnings(&self) -> &[String] {
        &self.warnings
    }

    /// The merged table.
    #[must_use]
    pub fn table(&self) -> &DiscoveryTable {
        &self.table
    }

    /// Record a peer found by another mechanism (manual entry, tests, UI).
    pub fn observe(&mut self, peer: DiscoveredPeer) {
        self.table.observe(peer);
    }

    /// Record a direct announcement that arrived outside multicast/mDNS, e.g.
    /// after the user scans a QR code on a USB or hotspot network.
    pub fn observe_unicast(&mut self, announcement: &Announcement, from: IpAddr) {
        if Some(announcement.device_id) == self.announcement.as_ref().map(|item| item.device_id) {
            return;
        }
        self.table.observe(DiscoveredPeer::from_unicast(
            announcement,
            from,
            Instant::now(),
        ));
    }

    /// Send one announcement straight to `target` (unicast bootstrap).
    pub async fn announce_to(&self, target: SocketAddr) -> Result<usize, io::Error> {
        match (&self.multicast, &self.announcement) {
            (Some(multicast), Some(announcement)) => multicast.send_to(announcement, target).await,
            _ => Ok(0),
        }
    }

    /// Drain queued multicast and mDNS events and expire stale peers.
    pub fn poll(&mut self) -> usize {
        let now = Instant::now();
        let mut updated = 0;
        if let Some(multicast) = &self.multicast {
            while let Some((announcement, from)) = multicast.try_recv() {
                if Some(announcement.device_id) == self.announcement.as_ref().map(|a| a.device_id) {
                    continue;
                }
                self.table.observe(DiscoveredPeer::from_announcement(
                    &announcement,
                    from.ip(),
                    now,
                ));
                updated += 1;
            }
        }
        if let Some(browser) = &self.browser {
            while let Some(peer) = browser.try_recv() {
                if Some(peer.device_id) == self.announcement.as_ref().map(|a| a.device_id) {
                    continue;
                }
                self.table.observe(peer);
                updated += 1;
            }
        }
        self.table.prune(now);
        updated
    }

    /// Poll for peers and send a scheduled multicast announcement when due.
    ///
    /// [`Self::poll`] only drains inbound events. The long-running node calls
    /// this from its 1 s loop so every device keeps announcing for the life of
    /// the process, not just during the first [`Self::run`] window. Without it
    /// peers stop hearing us after the initial announcement and eventually
    /// expire, which looked like random online/offline flicker.
    pub async fn tick(&mut self) -> usize {
        self.refresh_network().await;
        let now = Instant::now();
        if self.announcement.is_some() && now >= self.next_announce {
            self.send_announce().await;
            let elapsed = now.saturating_duration_since(self.started);
            let interval = if elapsed < ANNOUNCE_EARLY_WINDOW {
                ANNOUNCE_INTERVAL_EARLY
            } else {
                ANNOUNCE_INTERVAL
            };
            self.next_announce = now + interval;
        }
        self.poll()
    }

    /// Run discovery for `duration`, announcing this device on the schedule from
    /// the plan, and return the peers seen.
    pub async fn run(&mut self, duration: Duration) -> Vec<DiscoveredPeer> {
        let started = Instant::now();
        let deadline = started + duration;
        loop {
            self.refresh_network().await;
            let now = Instant::now();
            if now >= deadline {
                break;
            }
            if self.announcement.is_some() && now >= self.next_announce {
                self.send_announce().await;
                let elapsed = now.saturating_duration_since(started);
                let interval = if elapsed < ANNOUNCE_EARLY_WINDOW {
                    ANNOUNCE_INTERVAL_EARLY
                } else {
                    ANNOUNCE_INTERVAL
                };
                self.next_announce = now + interval;
            }
            self.poll();
            let sleep = if self.announcement.is_some() {
                (deadline - now)
                    .min(self.next_announce.saturating_duration_since(now))
                    .min(Duration::from_millis(200))
            } else {
                (deadline - now).min(Duration::from_millis(200))
            };
            tokio::time::sleep(sleep.max(Duration::from_millis(10))).await;
        }
        self.poll();
        self.table.list()
    }

    /// Peers currently considered online (heard within [`PRESENCE_TTL`]).
    #[must_use]
    pub fn peers(&self) -> Vec<DiscoveredPeer> {
        self.table.list_fresh(Instant::now(), PRESENCE_TTL)
    }

    async fn send_announce(&self) {
        if let (Some(multicast), Some(announcement)) = (&self.multicast, &self.announcement) {
            let _ = multicast.send(announcement).await;
        }
    }
}

impl Drop for DiscoverySession {
    fn drop(&mut self) {
        if let Some(advertiser) = &self.advertiser {
            advertiser.shutdown();
        }
        if let Some(browser) = &self.browser {
            browser.shutdown();
        }
    }
}

fn listener_socket(port: u16, interfaces: &[Ipv4Addr]) -> io::Result<std::net::UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    socket.bind(&SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, port)).into())?;
    socket.set_multicast_loop_v4(true)?;
    let interfaces: Vec<_> = if interfaces.is_empty() {
        vec![Ipv4Addr::UNSPECIFIED, Ipv4Addr::LOCALHOST]
    } else {
        interfaces.to_vec()
    };
    let mut joined = false;
    for interface in &interfaces {
        if socket
            .join_multicast_v4(&DISCOVERY_GROUP, interface)
            .is_ok()
        {
            joined = true;
        }
    }
    if !joined {
        socket.join_multicast_v4(&DISCOVERY_GROUP, &Ipv4Addr::UNSPECIFIED)?;
    }
    socket.set_nonblocking(true)?;
    Ok(socket.into())
}

fn sender_sockets(interfaces: &[Ipv4Addr]) -> io::Result<Vec<UdpSocket>> {
    let interfaces: Vec<_> = if interfaces.is_empty() {
        vec![Ipv4Addr::UNSPECIFIED]
    } else {
        interfaces.to_vec()
    };
    let mut senders = Vec::new();
    for interface in interfaces {
        let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
        socket.set_reuse_address(true)?;
        socket.bind(&SocketAddr::V4(SocketAddrV4::new(interface, 0)).into())?;
        socket.set_multicast_loop_v4(true)?;
        socket.set_multicast_ttl_v4(1)?;
        if !interface.is_unspecified() {
            let _ = socket.set_multicast_if_v4(&interface);
        }
        socket.set_nonblocking(true)?;
        let socket: std::net::UdpSocket = socket.into();
        senders.push(UdpSocket::from_std(socket)?);
    }
    Ok(senders)
}

/// Every local IPv4 address usable for discovery, loopback included.
#[must_use]
pub fn local_ipv4_interfaces() -> Vec<Ipv4Addr> {
    let mut out = Vec::new();
    if let Ok(interfaces) = get_if_addrs() {
        for interface in interfaces {
            if let IfAddr::V4(addr) = interface.addr {
                if !addr.ip.is_unspecified() && !out.contains(&addr.ip) {
                    out.push(addr.ip);
                }
            }
        }
    }
    out.sort_by_key(|ip| (address_rank(&IpAddr::V4(*ip)), *ip));
    out
}

/// Every local IP address, loopback last, for mDNS registration.
#[must_use]
pub fn local_addresses() -> Vec<IpAddr> {
    let mut out = Vec::new();
    if let Ok(interfaces) = get_if_addrs() {
        for interface in interfaces {
            let addr = match interface.addr {
                IfAddr::V4(addr) => IpAddr::V4(addr.ip),
                IfAddr::V6(addr) => IpAddr::V6(addr.ip),
            };
            if !addr.is_unspecified() && !out.contains(&addr) {
                out.push(addr);
            }
        }
    }
    out.sort_by_key(|addr| (address_rank(addr), *addr));
    if out.is_empty() {
        out.push(IpAddr::V4(Ipv4Addr::LOCALHOST));
    }
    out
}

fn to_io(error: mdns_sd::Error) -> io::Error {
    io::Error::other(error.to_string())
}

fn hex16(id: [u8; 16]) -> String {
    let mut out = String::with_capacity(32);
    for byte in id {
        use fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

fn parse_hex16(input: &str) -> Option<[u8; 16]> {
    let cleaned: String = input
        .chars()
        .filter(|character| !matches!(character, ':' | ' ' | '-' | '_'))
        .collect();
    if cleaned.len() != 32 {
        return None;
    }
    let mut out = [0_u8; 16];
    for (index, byte) in out.iter_mut().enumerate() {
        let start = index * 2;
        *byte = u8::from_str_radix(cleaned.get(start..start + 2)?, 16).ok()?;
    }
    Some(out)
}

fn platform_to_byte(platform: Platform) -> u8 {
    match platform {
        Platform::Windows => 1,
        Platform::Macos => 2,
        Platform::Android => 3,
        Platform::Ios => 4,
        Platform::Unknown => 0,
    }
}

fn platform_from_byte(byte: u8) -> Platform {
    match byte {
        1 => Platform::Windows,
        2 => Platform::Macos,
        3 => Platform::Android,
        4 => Platform::Ios,
        _ => Platform::Unknown,
    }
}

fn platform_name(platform: Platform) -> &'static str {
    match platform {
        Platform::Windows => "windows",
        Platform::Macos => "macos",
        Platform::Android => "android",
        Platform::Ios => "ios",
        Platform::Unknown => "unknown",
    }
}

fn platform_from_name(name: &str) -> Platform {
    match name.to_ascii_lowercase().as_str() {
        "windows" | "desktop" => Platform::Windows,
        "macos" | "mac" => Platform::Macos,
        "android" => Platform::Android,
        "ios" | "mobile" => Platform::Ios,
        _ => Platform::Unknown,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn announcement() -> Announcement {
        let identity = Identity::generate().expect("identity");
        Announcement::new(&identity, "test laptop", Platform::Windows, 47_200)
    }

    #[test]
    fn packets_roundtrip() {
        let announcement = announcement();
        let encoded = announcement.encode();
        assert_eq!(
            Announcement::decode(&encoded).expect("decode"),
            announcement
        );
    }

    #[test]
    fn app_version_travels_in_an_optional_trailer() {
        let mut announcement = announcement();
        announcement.app_version = "0.3.1".to_owned();
        let encoded = announcement.encode();
        assert_eq!(
            Announcement::decode(&encoded).expect("decode").app_version,
            "0.3.1"
        );

        // Peers that predate the trailer stop reading after the name, and this
        // decoder must do the same when the trailer is absent.
        let legacy = &encoded[..encoded.len() - 5 - "0.3.1".len()];
        assert_eq!(
            Announcement::decode(legacy)
                .expect("legacy decode")
                .app_version,
            ""
        );
    }

    #[test]
    fn malformed_app_trailer_is_ignored() {
        let mut announcement = announcement();
        announcement.app_version = "1.2.3".to_owned();
        let mut encoded = announcement.encode();
        let len_at = encoded.len() - announcement.app_version.len() - 1;
        encoded[len_at] = 0;
        assert_eq!(
            Announcement::decode(&encoded).expect("decode").app_version,
            ""
        );

        let mut encoded = announcement.encode();
        let last = encoded.len() - 1;
        encoded[last] = 0x07;
        assert_eq!(
            Announcement::decode(&encoded).expect("decode").app_version,
            ""
        );
    }

    #[test]
    fn rejects_malformed_packets() {
        assert_eq!(
            Announcement::decode(b"short").unwrap_err(),
            DiscoveryError::TooShort
        );
        let mut packet = announcement().encode();
        packet[0] = b'X';
        assert_eq!(
            Announcement::decode(&packet).unwrap_err(),
            DiscoveryError::BadMagic
        );
        let mut packet = announcement().encode();
        packet[4] = 99;
        assert_eq!(
            Announcement::decode(&packet).unwrap_err(),
            DiscoveryError::WireVersion(99)
        );
        let mut packet = announcement().encode();
        packet[58] = 200;
        assert_eq!(
            Announcement::decode(&packet).unwrap_err(),
            DiscoveryError::Malformed
        );
    }

    #[test]
    fn rejects_a_device_id_that_is_not_the_fingerprint_prefix() {
        let mut announcement = announcement();
        announcement.device_id = [0xFF; 16];
        assert_eq!(
            announcement.validate().unwrap_err(),
            DiscoveryError::DeviceIdMismatch
        );
    }

    #[test]
    fn table_merges_sources_and_addresses() {
        let now = Instant::now();
        let announcement = announcement();
        let mut table = DiscoveryTable::new();
        table.observe(DiscoveredPeer::from_announcement(
            &announcement,
            IpAddr::V4(Ipv4Addr::new(192, 168, 1, 20)),
            now,
        ));
        let mut mdns = DiscoveredPeer::from_announcement(
            &announcement,
            IpAddr::V4(Ipv4Addr::new(192, 168, 1, 21)),
            now,
        );
        mdns.sources = DiscoverySource::MDNS;
        table.observe(mdns);

        assert_eq!(table.len(), 1);
        let peer = table.list().remove(0);
        assert!(peer.sources.contains(DiscoverySource::MULTICAST));
        assert!(peer.sources.contains(DiscoverySource::MDNS));
        assert_eq!(peer.addresses.len(), 2);
        assert_eq!(peer.name, "test laptop");
    }

    #[test]
    fn unicast_peers_merge_with_multicast_routes() {
        let now = Instant::now();
        let announcement = announcement();
        let mut table = DiscoveryTable::new();
        table.observe(DiscoveredPeer::from_announcement(
            &announcement,
            IpAddr::V4(Ipv4Addr::new(192, 168, 1, 20)),
            now,
        ));
        table.observe(DiscoveredPeer::from_unicast(
            &announcement,
            IpAddr::V4(Ipv4Addr::new(192, 168, 42, 129)),
            now,
        ));

        assert_eq!(table.len(), 1, "one device, two paths");
        let peer = table.list().remove(0);
        assert!(peer.sources.contains(DiscoverySource::MULTICAST));
        assert!(peer.sources.contains(DiscoverySource::UNICAST));
        assert_eq!(peer.addresses.len(), 2);
    }

    #[test]
    fn fresh_announcement_moves_current_address_ahead_of_stale_routes() {
        let now = Instant::now();
        let announcement = announcement();
        let mut table = DiscoveryTable::new();
        let old = IpAddr::V4(Ipv4Addr::new(192, 168, 1, 20));
        let current = IpAddr::V4(Ipv4Addr::new(10, 0, 5, 9));
        table.observe(DiscoveredPeer::from_announcement(&announcement, old, now));
        table.observe(DiscoveredPeer::from_announcement(
            &announcement,
            current,
            now + Duration::from_secs(2),
        ));

        let peer = table.list().remove(0);
        assert_eq!(peer.addresses[0], current);
        assert!(peer.addresses.contains(&old));
        assert_eq!(peer.addr().expect("addr").host, "10.0.5.9");
    }

    #[test]
    fn fresh_list_hides_peers_that_stopped_announcing_before_the_table_ttl() {
        let now = Instant::now();
        let announcement = announcement();
        let mut table = DiscoveryTable::new();
        table.observe(DiscoveredPeer::from_announcement(
            &announcement,
            IpAddr::V4(Ipv4Addr::new(192, 168, 1, 30)),
            now,
        ));
        assert_eq!(
            table
                .list_fresh(now + Duration::from_secs(5), PRESENCE_TTL)
                .len(),
            1
        );
        assert!(
            table
                .list_fresh(now + PRESENCE_TTL + Duration::from_secs(1), PRESENCE_TTL)
                .is_empty()
        );
        // Still retained in the table for address history until PEER_TTL.
        assert_eq!(table.len(), 1);
    }

    #[test]
    fn table_expires_stale_peers() {
        let now = Instant::now();
        let announcement = announcement();
        let mut table = DiscoveryTable::with_ttl(Duration::from_secs(5));
        table.observe(DiscoveredPeer::from_announcement(
            &announcement,
            IpAddr::V4(Ipv4Addr::LOCALHOST),
            now,
        ));
        assert_eq!(table.prune(now + Duration::from_secs(4)), 0);
        assert_eq!(table.prune(now + Duration::from_secs(6)), 1);
        assert!(table.is_empty());
    }

    #[test]
    fn local_address_lists_are_sorted_deterministically() {
        let interfaces_a = local_ipv4_interfaces();
        let interfaces_b = local_ipv4_interfaces();
        assert_eq!(interfaces_a, interfaces_b);
        assert!(
            interfaces_a
                .windows(2)
                .all(|pair| (address_rank(&IpAddr::V4(pair[0])), pair[0])
                    <= (address_rank(&IpAddr::V4(pair[1])), pair[1])),
            "local_ipv4_interfaces must be stably ordered: {interfaces_a:?}"
        );
        let addresses_a = local_addresses();
        let addresses_b = local_addresses();
        assert_eq!(addresses_a, addresses_b);
        assert!(
            addresses_a
                .windows(2)
                .all(|pair| (address_rank(&pair[0]), pair[0]) <= (address_rank(&pair[1]), pair[1])),
            "local_addresses must be stably ordered: {addresses_a:?}"
        );
    }

    #[test]
    fn prefers_lan_addresses() {
        let peer = DiscoveredPeer {
            device_id: [1; 16],
            name: "peer".into(),
            platform: Platform::Unknown,
            version: 5,
            app_version: String::new(),
            port: 47_200,
            fingerprint: None,
            addresses: vec![
                IpAddr::V6(std::net::Ipv6Addr::LOCALHOST),
                IpAddr::V4(Ipv4Addr::LOCALHOST),
                IpAddr::V4(Ipv4Addr::new(10, 0, 0, 2)),
            ],
            sources: DiscoverySource::MANUAL,
            last_seen: Instant::now(),
        };
        assert_eq!(peer.addr().expect("addr").host, "10.0.0.2");
    }

    #[test]
    fn parses_sixteen_byte_ids() {
        let id = [0xAB_u8; 16];
        assert_eq!(parse_hex16(&hex16(id)), Some(id));
        assert_eq!(parse_hex16("not-hex"), None);
    }

    #[tokio::test]
    async fn multicast_socket_receives_a_unicast_packet() {
        let interfaces = [Ipv4Addr::LOCALHOST];
        let sender = MulticastDiscovery::bind_port_with(0, &interfaces)
            .await
            .expect("sender");
        let receiver = MulticastDiscovery::bind_port_with(0, &interfaces)
            .await
            .expect("receiver");
        let target = SocketAddr::V4(SocketAddrV4::new(
            Ipv4Addr::LOCALHOST,
            receiver.local_addr().expect("receiver addr").port(),
        ));

        let announcement = announcement();
        sender.send_to(&announcement, target).await.expect("send");
        let received = tokio::time::timeout(Duration::from_secs(5), receiver.recv())
            .await
            .expect("timeout")
            .expect("recv")
            .expect("packet");
        assert_eq!(received.0, announcement);
    }
}
