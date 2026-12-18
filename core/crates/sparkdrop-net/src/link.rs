//! Local link model, route candidates and route scoring.
//!
//! Every supported connection kind (Wi-Fi LAN, Ethernet, USB tethering,
//! hotspot, Wi-Fi Direct, manual IP) converges on the same primitive: a
//! [`PeerAddr`] plus the local address used to reach it. This module keeps that
//! mapping in one place so the session layer can bind outgoing sockets to the
//! intended interface without knowing how the IP path was built.

use std::{
    cmp::Ordering,
    collections::HashMap,
    net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, SocketAddrV6},
    time::Duration,
};

use if_addrs::{IfAddr, get_if_addrs};
use serde::{Deserialize, Serialize};
use tokio::{
    net::{TcpSocket, TcpStream},
    task::JoinSet,
    time::{sleep, timeout},
};

use crate::{NetError, PeerAddr, discovery::DiscoverySource};

/// How long one candidate route may take before the next one is tried.
pub const ROUTE_CONNECT_TIMEOUT: Duration = Duration::from_secs(3);

/// Head start for the preferred route before the second candidate is raced.
/// This is the "happy eyeballs" delay from the 0.2.0 plan: the best route wins
/// when it works, but a dead Wi-Fi path never blocks a working USB one.
pub const HAPPY_EYEBALLS_DELAY: Duration = Duration::from_millis(1_500);

/// A route that failed is pushed to the back of the list for this long.
pub const ROUTE_COOLDOWN: Duration = Duration::from_secs(30);

/// The physical or logical path a peer is reachable through.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LinkKind {
    /// Regular Wi-Fi LAN (`wlan*`, `Wi-Fi*`).
    #[serde(rename = "wifi")]
    WifiLan,
    /// Wired Ethernet (`eth*`, `Ethernet*`, `en*`).
    #[serde(rename = "ethernet")]
    Ethernet,
    /// USB tethering (`rndis*`, `usb*`, `ncm*`).
    #[serde(rename = "usb")]
    Usb,
    /// Phone or travel-router hotspot (`ap*`, `swlan*`, `wlan1`).
    #[serde(rename = "hotspot")]
    Hotspot,
    /// Android Wi-Fi Direct (`p2p*`).
    #[serde(rename = "wifi_direct")]
    WifiDirect,
    /// Typed by the user or read from a QR code.
    #[serde(rename = "manual")]
    Manual,
    /// Unknown physical path; the OS default route is used.
    #[serde(rename = "unknown")]
    Unknown,
}

impl LinkKind {
    /// Classify an interface by its OS-reported name.
    #[must_use]
    pub fn from_interface(interface: &str) -> Self {
        let name = interface.trim().to_ascii_lowercase();
        if name.is_empty() || is_virtual_interface(&name) {
            return Self::Unknown;
        }
        if name.starts_with("p2p")
            || name.starts_with("wi-fi direct")
            || name.starts_with("wifi direct")
        {
            return Self::WifiDirect;
        }
        if name.starts_with("rndis") || name.starts_with("usb") || name.starts_with("ncm") {
            return Self::Usb;
        }
        if is_hotspot_interface(&name) {
            return Self::Hotspot;
        }
        if name.starts_with("wlan")
            || name.starts_with("wi-fi")
            || name.starts_with("wifi")
            || name.starts_with("wireless")
            || name.starts_with("wl")
        {
            return Self::WifiLan;
        }
        if name.starts_with("eth")
            || name.starts_with("ethernet")
            || name.starts_with("en")
            || name.starts_with("lan")
            || name.starts_with("local area connection")
        {
            return Self::Ethernet;
        }
        Self::Unknown
    }

    /// Stable string used by JSON and the Flutter bridge.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::WifiLan => "wifi",
            Self::Ethernet => "ethernet",
            Self::Usb => "usb",
            Self::Hotspot => "hotspot",
            Self::WifiDirect => "wifi_direct",
            Self::Manual => "manual",
            Self::Unknown => "unknown",
        }
    }

    /// Parse the stable JSON string back into a kind. Unknown values stay
    /// [`LinkKind::Unknown`] so persisted data from a newer version is safe.
    #[must_use]
    pub fn parse(value: &str) -> Self {
        match value.trim().to_ascii_lowercase().as_str() {
            "wifi" | "wifi_lan" | "wlan" => Self::WifiLan,
            "ethernet" | "eth" | "lan" => Self::Ethernet,
            "usb" | "rndis" => Self::Usb,
            "hotspot" | "ap" => Self::Hotspot,
            "wifi_direct" | "p2p" => Self::WifiDirect,
            "manual" => Self::Manual,
            _ => Self::Unknown,
        }
    }

    /// Cold-start preference used when no measurement exists yet.
    #[must_use]
    pub fn prior(self) -> f64 {
        match self {
            Self::Ethernet => 1.00,
            Self::Usb => 0.95,
            Self::WifiDirect => 0.85,
            Self::WifiLan => 0.80,
            Self::Hotspot => 0.50,
            Self::Manual | Self::Unknown => 0.40,
        }
    }

    /// Whether the path depends on a radio link.
    #[must_use]
    pub fn is_wireless(self) -> bool {
        matches!(
            self,
            Self::WifiLan | Self::Hotspot | Self::WifiDirect | Self::Unknown
        )
    }
}

fn is_hotspot_interface(name: &str) -> bool {
    if name == "wlan1" || name == "swlan0" || name.starts_with("swlan") {
        return true;
    }
    // `ap0`, `ap1`, ... are the common Android soft-AP names.
    match name.strip_prefix("ap") {
        Some(rest) => !rest.is_empty() && rest.chars().all(|character| character.is_ascii_digit()),
        None => false,
    }
}

/// Interface names that must never be used for peer discovery or routing.
fn is_virtual_interface(name: &str) -> bool {
    name == "lo"
        || name.starts_with("lo0")
        || name.starts_with("loopback")
        || name.contains("pseudo-interface")
        || name.starts_with("tun")
        || name.starts_with("tap")
        || name.starts_with("vpn")
        || name.starts_with("utun")
        || name.starts_with("wg")
        || name.starts_with("tailscale")
        || name.starts_with("zerotier")
        || name.starts_with("docker")
        || name.starts_with("veth")
        || name.starts_with("br-")
        || name.starts_with("vmnet")
        || name.starts_with("vboxnet")
        || name.starts_with("teredo")
        || name.starts_with("isatap")
        || name.starts_with("bluetooth")
}

/// One local address that can carry a SparkDrop connection.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LocalLink {
    pub kind: LinkKind,
    pub interface: String,
    pub address: IpAddr,
    pub prefix_len: u8,
    /// Reported adapter speed, when a platform API provides it.
    pub link_mbps: Option<u32>,
    pub ssid: Option<String>,
    pub band_ghz: Option<f32>,
    pub channel: Option<u16>,
}

impl LocalLink {
    /// Build a link from an interface name and address. Metadata fields stay
    /// empty until a platform channel fills them in.
    #[must_use]
    pub fn new(interface: impl Into<String>, address: IpAddr, prefix_len: u8) -> Self {
        let interface = interface.into();
        Self {
            kind: LinkKind::from_interface(&interface),
            interface,
            address,
            prefix_len,
            link_mbps: None,
            ssid: None,
            band_ghz: None,
            channel: None,
        }
    }

    /// Override the classified kind (used by platform metadata).
    #[must_use]
    pub fn with_kind(mut self, kind: LinkKind) -> Self {
        self.kind = kind;
        self
    }

    /// Bind address with an ephemeral port.
    #[must_use]
    pub fn socket_addr(&self) -> SocketAddr {
        SocketAddr::new(self.address, 0)
    }

    /// Whether `peer` belongs to this link's subnet.
    #[must_use]
    pub fn contains(&self, peer: IpAddr) -> bool {
        same_subnet(self.address, peer, self.prefix_len)
    }
}

/// Enumerate local interfaces, skipping loopback and virtual adapters.
#[must_use]
pub fn local_links() -> Vec<LocalLink> {
    let mut links: Vec<LocalLink> = Vec::new();
    let Ok(interfaces) = get_if_addrs() else {
        return links;
    };
    for interface in interfaces {
        if is_virtual_interface(&interface.name.to_ascii_lowercase()) {
            continue;
        }
        let (address, prefix_len) = match interface.addr {
            IfAddr::V4(addr) => {
                if addr.ip.is_unspecified() || addr.ip.is_loopback() {
                    continue;
                }
                (IpAddr::V4(addr.ip), addr.prefixlen)
            }
            IfAddr::V6(addr) => {
                if addr.ip.is_unspecified() || addr.ip.is_loopback() {
                    continue;
                }
                (IpAddr::V6(addr.ip), addr.prefixlen)
            }
        };
        if links.iter().any(|link| link.address == address) {
            continue;
        }
        links.push(LocalLink::new(interface.name, address, prefix_len));
    }
    links.sort_by(|left, right| {
        right
            .kind
            .prior()
            .total_cmp(&left.kind.prior())
            .then_with(|| left.interface.cmp(&right.interface))
            .then_with(|| left.address.cmp(&right.address))
    });
    links
}

/// Compare two addresses under a CIDR prefix.
#[must_use]
pub fn same_subnet(local: IpAddr, peer: IpAddr, prefix_len: u8) -> bool {
    match (local, peer) {
        (IpAddr::V4(local), IpAddr::V4(peer)) => {
            let prefix = prefix_len.min(32);
            if prefix == 0 {
                return false;
            }
            let mask = if prefix == 32 {
                u32::MAX
            } else {
                u32::MAX << (32 - prefix)
            };
            (u32::from(local) & mask) == (u32::from(peer) & mask)
        }
        (IpAddr::V6(local), IpAddr::V6(peer)) => {
            let prefix = prefix_len.min(128);
            if prefix == 0 {
                return false;
            }
            let mask = if prefix == 128 {
                u128::MAX
            } else {
                u128::MAX << (128 - prefix)
            };
            (u128::from(local) & mask) == (u128::from(peer) & mask)
        }
        _ => false,
    }
}

/// A concrete way to reach one peer: destination plus the local address that
/// must be bound for the packet to leave through the intended link.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RouteCandidate {
    pub peer: PeerAddr,
    pub local_ip: IpAddr,
    pub kind: LinkKind,
    pub source: DiscoverySource,
}

impl RouteCandidate {
    #[must_use]
    pub fn new(peer: PeerAddr, local_ip: IpAddr, kind: LinkKind, source: DiscoverySource) -> Self {
        Self {
            peer,
            local_ip,
            kind,
            source,
        }
    }

    /// A bindable local address, or `None` when the OS default route is used.
    #[must_use]
    pub fn bind_addr(&self) -> Option<IpAddr> {
        (!self.local_ip.is_unspecified()).then_some(self.local_ip)
    }

    /// Ordering hint used before measurements exist.
    #[must_use]
    pub fn prior(&self) -> f64 {
        self.kind.prior()
    }
}

/// Every candidate route for one peer, ordered by cold-start preference.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RouteSet {
    routes: Vec<RouteCandidate>,
}

impl RouteSet {
    /// Build routes by matching each peer address to a local link on the same
    /// subnet. Addresses without a matching link keep the OS default route.
    #[must_use]
    pub fn from_addresses<I>(
        addresses: I,
        port: u16,
        links: &[LocalLink],
        source: DiscoverySource,
    ) -> Self
    where
        I: IntoIterator<Item = IpAddr>,
    {
        let mut routes: Vec<RouteCandidate> = Vec::new();
        for address in addresses {
            let host = address.to_string();
            if routes
                .iter()
                .any(|route| route.peer.host == host && route.peer.port == port)
            {
                continue;
            }
            let matched = links
                .iter()
                .filter(|link| {
                    link.address.is_ipv4() == address.is_ipv4() && link.contains(address)
                })
                .max_by(|left, right| left.kind.prior().total_cmp(&right.kind.prior()));
            let route = match matched {
                Some(link) => {
                    RouteCandidate::new(PeerAddr::new(host, port), link.address, link.kind, source)
                }
                None => RouteCandidate::new(
                    PeerAddr::new(host, port),
                    unspecified(address),
                    kind_for_source(source),
                    source,
                ),
            };
            routes.push(route);
        }
        routes.sort_by(compare_routes);
        Self { routes }
    }

    /// Wrap an explicit route list, keeping the caller's order.
    #[must_use]
    pub fn from_routes(routes: Vec<RouteCandidate>) -> Self {
        Self { routes }
    }

    #[must_use]
    pub fn routes(&self) -> &[RouteCandidate] {
        &self.routes
    }

    #[must_use]
    pub fn len(&self) -> usize {
        self.routes.len()
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.routes.is_empty()
    }

    /// Highest cold-start route; the caller may re-rank with measurements.
    #[must_use]
    pub fn best(&self) -> Option<&RouteCandidate> {
        self.routes.first()
    }

    /// Routes in preference order.
    #[must_use]
    pub fn sorted(&self) -> Vec<&RouteCandidate> {
        let mut routes: Vec<&RouteCandidate> = self.routes.iter().collect();
        routes.sort_by(|left, right| compare_routes(left, right));
        routes
    }
}

fn compare_routes(left: &RouteCandidate, right: &RouteCandidate) -> Ordering {
    // Keep the caller's order for equal link priorities: discovery lists the
    // address a device announced from most recently first, and that freshness
    // must survive cold-start sorting when a DHCP lease moved inside the same
    // link kind.
    right
        .kind
        .prior()
        .total_cmp(&left.kind.prior())
        .then_with(|| right.bind_addr().is_some().cmp(&left.bind_addr().is_some()))
}

fn unspecified(address: IpAddr) -> IpAddr {
    match address {
        IpAddr::V4(_) => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
        IpAddr::V6(_) => IpAddr::V6(Ipv6Addr::UNSPECIFIED),
    }
}

fn kind_for_source(source: DiscoverySource) -> LinkKind {
    if source.contains(DiscoverySource::MANUAL) {
        LinkKind::Manual
    } else {
        LinkKind::Unknown
    }
}

/// Measurements accumulated for one route.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct RouteStats {
    pub throughput_bps: Option<u64>,
    pub rtt_ms: Option<u32>,
    pub rtt_var_ms: Option<u32>,
    pub attempts: u32,
    pub successes: u32,
    pub drops_10m: u32,
}

impl RouteStats {
    /// Record a successful handshake or completed transfer.
    pub fn observe_success(&mut self, rtt_ms: u32, throughput_bps: Option<u64>) {
        self.attempts = self.attempts.saturating_add(1);
        self.successes = self.successes.saturating_add(1);
        self.rtt_ms = Some(ewma_u32(self.rtt_ms, rtt_ms));
        if let Some(sample) = throughput_bps {
            self.throughput_bps = Some(ewma_u64(self.throughput_bps, sample));
        }
    }

    /// Record a failed connection attempt.
    pub fn observe_failure(&mut self) {
        self.attempts = self.attempts.saturating_add(1);
    }

    /// Record a dropped connection observed in the last ten minutes.
    pub fn record_drop(&mut self) {
        self.drops_10m = self.drops_10m.saturating_add(1);
    }

    /// Laplace-smoothed success ratio penalised by jitter and recent drops.
    #[must_use]
    pub fn stability(&self) -> f64 {
        ((f64::from(self.successes) + 1.0) / (f64::from(self.attempts) + 2.0))
            * (1.0 - (f64::from(self.rtt_var_ms.unwrap_or(0)) / 50.0).min(0.3))
            * 0.7_f64.powi(self.drops_10m.min(30) as i32)
    }

    /// Composite 0–100 score from the plan: speed 55 %, stability 30 %,
    /// latency 10 %, link prior 5 %.
    #[must_use]
    pub fn score(&self, kind: LinkKind, max_throughput_bps: u64) -> f64 {
        let speed = match self.throughput_bps {
            Some(bps) if max_throughput_bps > 0 => {
                (bps as f64 / max_throughput_bps as f64).clamp(0.0, 1.0)
            }
            _ => 0.0,
        };
        let stability = self.stability();
        let latency = 1.0 - (f64::from(self.rtt_ms.unwrap_or(0)) / 150.0).min(1.0);
        let prior = kind.prior();
        (100.0 * (0.55 * speed + 0.30 * stability + 0.10 * latency + 0.05 * prior))
            .clamp(0.0, 100.0)
    }
}

/// Stable key for measurements persisted or cached per peer route.
#[must_use]
pub fn route_key(route: &RouteCandidate) -> String {
    format!(
        "{}|{}|{}",
        route.kind.as_str(),
        route.peer.host,
        route.peer.port
    )
}

/// Whether a user preference string points at `route`.
///
/// Accepted forms: `auto`, a full [`route_key`], `host:port`, `host|port`, or
/// the route's link kind alone (`usb`, `wifi`, ...).
#[must_use]
pub fn route_matches_pin(route: &RouteCandidate, pin: &str) -> bool {
    let pin = pin.trim();
    if pin.is_empty() || pin.eq_ignore_ascii_case("auto") {
        return false;
    }
    pin == route_key(route)
        || pin == route.peer.to_string()
        || pin == format!("{}|{}", route.peer.host, route.peer.port)
        || pin.eq_ignore_ascii_case(route.kind.as_str())
}

/// One ranked route with its measurements and recommendation flags.
#[derive(Debug, Clone, PartialEq)]
pub struct RouteScore {
    pub route: RouteCandidate,
    pub stats: RouteStats,
    /// Composite score. Cold-start routes use the link prior as their score.
    pub score: f64,
    /// At least one successful measurement exists.
    pub measured: bool,
    /// The user pinned this route (or the kind/address they chose).
    pub pinned: bool,
    pub recommended: bool,
    pub fastest: bool,
    pub most_stable: bool,
}

/// Rank every candidate route for one peer.
///
/// Once any route has a measurement the measured score dominates; before that
/// the cold-start link priority is used. A pinned route is always first and is
/// marked recommended, while `fastest`/`most_stable` still reflect the data.
#[must_use]
pub fn rank_routes(
    routes: &[RouteCandidate],
    measurements: &HashMap<String, RouteStats>,
    pinned: Option<&str>,
) -> Vec<RouteScore> {
    let max_throughput = routes
        .iter()
        .filter_map(|route| measurements.get(&route_key(route)))
        .filter_map(|stats| stats.throughput_bps)
        .max()
        .unwrap_or(0);
    // A route that has only ever failed is not "measured": its one failure
    // must not permanently undercut a path we have never tried. Once the
    // cooldown expires it returns to the cold-start prior.
    let any_measured = routes.iter().any(|route| {
        measurements
            .get(&route_key(route))
            .is_some_and(|stats| stats.successes > 0 || stats.throughput_bps.is_some())
    });

    let mut scored: Vec<RouteScore> = routes
        .iter()
        .map(|route| {
            let stats = measurements
                .get(&route_key(route))
                .copied()
                .unwrap_or_default();
            let measured = stats.successes > 0 || stats.throughput_bps.is_some();
            let score = if any_measured {
                stats.score(route.kind, max_throughput)
            } else {
                100.0 * route.kind.prior()
            };
            RouteScore {
                route: route.clone(),
                stats,
                score,
                measured,
                pinned: pinned.is_some_and(|pin| route_matches_pin(route, pin)),
                recommended: false,
                fastest: false,
                most_stable: false,
            }
        })
        .collect();

    if let Some(best) = scored
        .iter()
        .filter(|score| score.measured && score.stats.throughput_bps.is_some())
        .max_by(|left, right| {
            left.stats
                .throughput_bps
                .cmp(&right.stats.throughput_bps)
                .then_with(|| left.score.total_cmp(&right.score))
        })
        .map(|score| route_key(&score.route))
    {
        for score in &mut scored {
            score.fastest = route_key(&score.route) == best;
        }
    }

    if let Some(best) = scored
        .iter()
        .filter(|score| score.measured)
        .max_by(|left, right| {
            left.stats
                .stability()
                .total_cmp(&right.stats.stability())
                .then_with(|| left.score.total_cmp(&right.score))
        })
        .map(|score| route_key(&score.route))
    {
        for score in &mut scored {
            score.most_stable = route_key(&score.route) == best;
        }
    }

    if let Some(pinned_index) = scored.iter().position(|score| score.pinned) {
        scored[pinned_index].recommended = true;
    } else if let Some(best) = scored
        .iter()
        .enumerate()
        .max_by(|(left_index, left), (right_index, right)| {
            left.score
                .total_cmp(&right.score)
                .then_with(|| left.route.kind.prior().total_cmp(&right.route.kind.prior()))
                // `max_by` returns the last item on ties; prefer the earlier
                // route so the freshest discovered address wins equal scores.
                .then_with(|| right_index.cmp(left_index))
        })
        .map(|(index, _)| index)
    {
        scored[best].recommended = true;
    }

    scored.sort_by(|left, right| {
        // `sort_by` is stable, so routes with the same score keep the input
        // order. Callers put the freshest discovered address first; replacing
        // that with a host-string tie-breaker let stale leases jump ahead.
        right
            .pinned
            .cmp(&left.pinned)
            .then_with(|| right.recommended.cmp(&left.recommended))
            .then_with(|| right.score.total_cmp(&left.score))
            .then_with(|| right.route.kind.prior().total_cmp(&left.route.kind.prior()))
    });
    scored
}

fn ewma_u32(old: Option<u32>, sample: u32) -> u32 {
    old.map_or(sample, |old| {
        (f64::from(old) * 0.7 + f64::from(sample) * 0.3).round() as u32
    })
}

fn ewma_u64(old: Option<u64>, sample: u64) -> u64 {
    old.map_or(sample, |old| {
        (old as f64 * 0.7 + sample as f64 * 0.3).round() as u64
    })
}

/// Connect to `addr`, optionally binding `local_ip` first so the packet leaves
/// through a specific interface. An unspecified local address means "let the OS
/// choose", which keeps manual/QR sends working on unusual networks.
pub async fn connect_via(local_ip: Option<IpAddr>, addr: &PeerAddr) -> Result<TcpStream, NetError> {
    let bind = local_ip.filter(|ip| !ip.is_unspecified());
    let target = resolve_target(addr, bind.map(|ip| ip.is_ipv4())).await?;
    let socket = if target.is_ipv4() {
        TcpSocket::new_v4()
    } else {
        TcpSocket::new_v6()
    }
    .map_err(NetError::Io)?;
    if let Some(ip) = bind {
        // A mismatched bind would fail with EINVAL; the OS default route is the
        // safer fallback when discovery produced a mixed-family address.
        if ip.is_ipv4() == target.is_ipv4() {
            let mut local = SocketAddr::new(ip, 0);
            // IPv6 link-local addresses need a scope id for bind as well. Reuse
            // the one the peer address carried (`[fe80::1%12]:47200`).
            if let (SocketAddr::V6(local_v6), SocketAddr::V6(target_v6)) = (&mut local, &target) {
                if local_v6.scope_id() == 0 && target_v6.scope_id() != 0 {
                    local_v6.set_scope_id(target_v6.scope_id());
                }
            }
            socket.bind(local).map_err(NetError::Io)?;
        }
    }
    let stream = socket.connect(target).await.map_err(NetError::Io)?;
    stream.set_nodelay(true).map_err(NetError::Io)?;
    Ok(stream)
}

/// Connect to the first working candidate using happy eyeballs.
///
/// The preferred route gets a head start; the runner-up is only raced when the
/// first has not connected within [`HAPPY_EYEBALLS_DELAY`]. Routes are consumed
/// in pairs, so a dead primary never stalls a transfer for more than one
/// timeout before the fallback tries.
pub async fn connect_any(
    routes: &[RouteCandidate],
) -> Result<(TcpStream, RouteCandidate), NetError> {
    if routes.is_empty() {
        return Err(NetError::Protocol("no route candidates".into()));
    }
    let mut last_error = None;
    let mut index = 0;
    while index < routes.len() {
        let first = routes[index].clone();
        let second = routes.get(index + 1).cloned();
        index += if second.is_some() { 2 } else { 1 };
        match race_connect(first, second).await {
            Ok(value) => return Ok(value),
            Err(error) if !error.is_retryable() => return Err(error),
            Err(error) => last_error = Some(error),
        }
    }
    Err(last_error.unwrap_or_else(|| NetError::Protocol("every candidate route failed".into())))
}

async fn race_connect(
    first: RouteCandidate,
    second: Option<RouteCandidate>,
) -> Result<(TcpStream, RouteCandidate), NetError> {
    let Some(second) = second else {
        let stream = connect_route(&first).await?;
        return Ok((stream, first));
    };

    let mut tasks = JoinSet::new();
    let first_task = first.clone();
    tasks.spawn(async move {
        let stream = connect_route(&first_task).await?;
        Ok::<_, NetError>((stream, first_task))
    });
    let second_task = second.clone();
    tasks.spawn(async move {
        sleep(HAPPY_EYEBALLS_DELAY).await;
        let stream = connect_route(&second_task).await?;
        Ok::<_, NetError>((stream, second_task))
    });

    let mut last_error = None;
    while let Some(joined) = tasks.join_next().await {
        match joined {
            Ok(Ok(value)) => {
                tasks.abort_all();
                return Ok(value);
            }
            Ok(Err(error)) if !error.is_retryable() => {
                tasks.abort_all();
                return Err(error);
            }
            Ok(Err(error)) => last_error = Some(error),
            Err(error) => {
                last_error = Some(NetError::Protocol(format!("route task failed: {error}")));
            }
        }
    }
    Err(last_error.unwrap_or_else(|| NetError::Protocol("both candidate routes failed".into())))
}

async fn connect_route(route: &RouteCandidate) -> Result<TcpStream, NetError> {
    timeout(
        ROUTE_CONNECT_TIMEOUT,
        connect_via(route.bind_addr(), &route.peer),
    )
    .await
    .map_err(|_| {
        NetError::Io(std::io::Error::new(
            std::io::ErrorKind::TimedOut,
            format!("route {} timed out", route.peer),
        ))
    })?
}

async fn resolve_target(
    addr: &PeerAddr,
    prefer_ipv4: Option<bool>,
) -> Result<SocketAddr, NetError> {
    // `[fe80::1%3]:47200` carries a numeric IPv6 scope id. Named interfaces are
    // accepted on platforms whose resolver understands them; the socket layer
    // still needs a number, so a named scope without a resolver entry is a clear
    // error instead of a silent wrong-interface connect.
    if let Some((host, scope)) = addr.host.split_once('%') {
        if let Ok(ip) = host.parse::<Ipv6Addr>() {
            let scope_id = scope.parse::<u32>().map_err(|_| {
                NetError::Io(std::io::Error::new(
                    std::io::ErrorKind::InvalidInput,
                    format!(
                        "IPv6 scope `{scope}` must be a numeric interface index; use `%<index>`"
                    ),
                ))
            })?;
            return Ok(SocketAddr::V6(SocketAddrV6::new(
                ip, addr.port, 0, scope_id,
            )));
        }
    }
    if let Ok(ip) = addr.host.parse::<IpAddr>() {
        return Ok(SocketAddr::new(ip, addr.port));
    }
    let targets: Vec<SocketAddr> = tokio::net::lookup_host((addr.host.as_str(), addr.port))
        .await
        .map_err(NetError::Io)?
        .collect();
    if let Some(wanted_v4) = prefer_ipv4 {
        if let Some(found) = targets.iter().find(|target| target.is_ipv4() == wanted_v4) {
            return Ok(*found);
        }
    }
    targets.into_iter().next().ok_or_else(|| {
        NetError::Io(std::io::Error::new(
            std::io::ErrorKind::AddrNotAvailable,
            format!("{addr} did not resolve to a usable address"),
        ))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::net::TcpListener;

    fn link(kind: LinkKind, interface: &str, address: &str, prefix: u8) -> LocalLink {
        LocalLink::new(interface, address.parse().expect("ip"), prefix).with_kind(kind)
    }

    #[test]
    fn classifies_common_interface_names() {
        assert_eq!(LinkKind::from_interface("Wi-Fi"), LinkKind::WifiLan);
        assert_eq!(LinkKind::from_interface("wlan0"), LinkKind::WifiLan);
        assert_eq!(LinkKind::from_interface("wl0"), LinkKind::WifiLan);
        assert_eq!(LinkKind::from_interface("Ethernet"), LinkKind::Ethernet);
        assert_eq!(LinkKind::from_interface("enp3s0"), LinkKind::Ethernet);
        assert_eq!(LinkKind::from_interface("rndis0"), LinkKind::Usb);
        assert_eq!(LinkKind::from_interface("usb0"), LinkKind::Usb);
        assert_eq!(LinkKind::from_interface("p2p0"), LinkKind::WifiDirect);
        assert_eq!(LinkKind::from_interface("ap0"), LinkKind::Hotspot);
        assert_eq!(LinkKind::from_interface("swlan0"), LinkKind::Hotspot);
        assert_eq!(LinkKind::from_interface("wlan1"), LinkKind::Hotspot);
        assert_eq!(LinkKind::from_interface("mystery0"), LinkKind::Unknown);
    }

    #[test]
    fn parses_the_stable_link_names() {
        for kind in [
            LinkKind::WifiLan,
            LinkKind::Ethernet,
            LinkKind::Usb,
            LinkKind::Hotspot,
            LinkKind::WifiDirect,
            LinkKind::Manual,
            LinkKind::Unknown,
        ] {
            assert_eq!(LinkKind::parse(kind.as_str()), kind);
        }
        assert_eq!(LinkKind::parse("wifi_direct"), LinkKind::WifiDirect);
        assert_eq!(LinkKind::parse("future-kind"), LinkKind::Unknown);
    }

    #[test]
    fn ignores_virtual_interfaces() {
        assert_eq!(
            LinkKind::from_interface("Loopback Pseudo-Interface 1"),
            LinkKind::Unknown
        );
        assert_eq!(LinkKind::from_interface("tun0"), LinkKind::Unknown);
        assert_eq!(
            LinkKind::from_interface("vEthernet (WSL)"),
            LinkKind::Unknown
        );
        assert_eq!(LinkKind::from_interface("vpn0"), LinkKind::Unknown);
        assert_eq!(
            LinkKind::from_interface("p2p-wlan0-0"),
            LinkKind::WifiDirect
        );
    }

    #[test]
    fn subnet_matching_respects_prefixes() {
        let local: IpAddr = "192.168.42.5".parse().expect("ip");
        assert!(same_subnet(
            local,
            "192.168.42.129".parse().expect("ip"),
            24
        ));
        assert!(!same_subnet(
            local,
            "192.168.43.129".parse().expect("ip"),
            24
        ));
        assert!(!same_subnet(local, "10.0.0.1".parse().expect("ip"), 0));

        let v6: IpAddr = "fe80::1".parse().expect("ip");
        assert!(same_subnet(v6, "fe80::abcd".parse().expect("ip"), 64));
        assert!(!same_subnet(v6, "fd00::1".parse().expect("ip"), 64));
    }

    #[test]
    fn links_rank_by_cold_start_prior() {
        assert!(LinkKind::Ethernet.prior() > LinkKind::Usb.prior());
        assert!(LinkKind::Usb.prior() > LinkKind::WifiDirect.prior());
        assert!(LinkKind::WifiDirect.prior() > LinkKind::WifiLan.prior());
        assert!(LinkKind::WifiLan.prior() > LinkKind::Hotspot.prior());
        assert!(LinkKind::Hotspot.prior() > LinkKind::Manual.prior());
    }

    #[test]
    fn route_set_matches_peer_addresses_to_local_links() {
        let links = vec![
            link(LinkKind::WifiLan, "wlan0", "192.168.1.5", 24),
            link(LinkKind::Usb, "rndis0", "192.168.42.5", 24),
        ];
        let set = RouteSet::from_addresses(
            [
                "192.168.1.20".parse().expect("ip"),
                "192.168.42.129".parse().expect("ip"),
            ],
            47_200,
            &links,
            DiscoverySource::MULTICAST,
        );
        assert_eq!(set.len(), 2);
        let best = set.best().expect("best");
        assert_eq!(best.kind, LinkKind::Usb);
        assert_eq!(best.local_ip, "192.168.42.5".parse::<IpAddr>().expect("ip"));
        assert_eq!(best.bind_addr(), Some("192.168.42.5".parse().expect("ip")));
        let second = set.sorted()[1];
        assert_eq!(second.kind, LinkKind::WifiLan);
    }

    #[test]
    fn route_set_preserves_fresh_order_within_one_link_kind() {
        let links = vec![
            link(LinkKind::WifiLan, "wlan0", "192.168.1.5", 24),
            link(LinkKind::WifiLan, "wlan2", "10.0.0.2", 24),
        ];
        let fresh: IpAddr = "192.168.1.20".parse().expect("ip");
        let stale: IpAddr = "10.0.0.5".parse().expect("ip");
        let set =
            RouteSet::from_addresses([fresh, stale], 47_200, &links, DiscoverySource::MULTICAST);
        assert_eq!(set.routes()[0].peer.host, "192.168.1.20");
        assert_eq!(set.routes()[1].peer.host, "10.0.0.5");
    }

    #[test]
    fn rank_routes_keeps_input_order_when_scores_tie() {
        let fresh = RouteCandidate::new(
            PeerAddr::new("192.168.1.20", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        let stale = RouteCandidate::new(
            PeerAddr::new("10.0.0.5", 47_200),
            "192.168.1.5".parse().expect("ip"),
            LinkKind::WifiLan,
            DiscoverySource::MULTICAST,
        );
        let ranked = rank_routes(&[fresh.clone(), stale.clone()], &HashMap::new(), None);
        assert_eq!(ranked[0].route, fresh);
        assert_eq!(ranked[1].route, stale);
    }

    #[test]
    fn unmatched_addresses_fall_back_to_the_default_route() {
        let links = vec![link(LinkKind::WifiLan, "wlan0", "192.168.1.5", 24)];
        let set = RouteSet::from_addresses(
            ["10.9.9.9".parse().expect("ip")],
            47_200,
            &links,
            DiscoverySource::MANUAL,
        );
        let route = set.best().expect("route");
        assert_eq!(route.kind, LinkKind::Manual);
        assert_eq!(route.bind_addr(), None);
    }

    #[test]
    fn measured_throughput_beats_the_link_prior() {
        let mut wifi = RouteStats::default();
        wifi.observe_success(10, Some(30_000_000));
        let mut ethernet = RouteStats::default();
        ethernet.observe_success(1, Some(2_000_000));
        let wifi_score = wifi.score(LinkKind::WifiLan, 30_000_000);
        let ethernet_score = ethernet.score(LinkKind::Ethernet, 30_000_000);
        assert!(wifi_score > ethernet_score);
        assert!(wifi_score <= 100.0);
    }

    #[test]
    fn failures_lower_the_stability_component() {
        let mut stable = RouteStats::default();
        stable.observe_success(4, Some(10_000_000));
        let mut flaky = stable;
        flaky.observe_failure();
        flaky.observe_failure();
        flaky.record_drop();
        assert!(
            stable.score(LinkKind::WifiLan, 10_000_000)
                > flaky.score(LinkKind::WifiLan, 10_000_000)
        );
    }

    #[test]
    fn ewma_moves_towards_the_sample() {
        assert_eq!(ewma_u64(None, 100), 100);
        assert_eq!(ewma_u64(Some(100), 200), 130);
        assert_eq!(ewma_u32(None, 20), 20);
        assert_eq!(ewma_u32(Some(20), 60), 32);
    }

    #[tokio::test]
    #[cfg_attr(
        target_os = "macos",
        ignore = "127.0.0.2 is not assigned to the loopback interface on macOS"
    )]
    async fn connect_via_binds_the_requested_local_address() {
        let listener = TcpListener::bind(("127.0.0.1", 0)).await.expect("listen");
        let port = listener.local_addr().expect("addr").port();
        let accept = tokio::spawn(async move {
            let (stream, _) = listener.accept().await.expect("accept");
            stream.peer_addr().expect("peer").ip()
        });

        let local: IpAddr = "127.0.0.2".parse().expect("ip");
        let connected = connect_via(Some(local), &PeerAddr::new("127.0.0.1", port))
            .await
            .expect("connect");
        assert_eq!(
            connected.local_addr().expect("local").ip(),
            local,
            "the socket must be bound to the requested address"
        );
        let observed = accept.await.expect("accept task");
        assert_eq!(observed, local);
    }

    #[tokio::test]
    async fn connect_via_without_a_bind_uses_the_os_route() {
        let listener = TcpListener::bind(("127.0.0.1", 0)).await.expect("listen");
        let port = listener.local_addr().expect("addr").port();
        let accept = tokio::spawn(async move {
            let (_stream, _) = listener.accept().await.expect("accept");
        });

        let connected = connect_via(None, &PeerAddr::new("127.0.0.1", port))
            .await
            .expect("connect");
        assert!(connected.local_addr().is_ok());
        accept.await.expect("accept task");
    }
}
