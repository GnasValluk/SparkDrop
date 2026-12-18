//! Route learning and recommendations for the node.
//!
//! The network crate owns scoring primitives ([`sparkdrop_net::RouteStats`],
//! [`sparkdrop_net::rank_routes`]); this module keeps the live measurements,
//! per-peer user overrides and the probe freshness rules that only the
//! long-running node needs. Keeping it out of `lib.rs` makes the JSON snapshot
//! code easier to follow and gives the scoring rules a single test surface.

use std::{
    collections::HashMap,
    time::{Duration, Instant},
};

use serde::Serialize;
use sparkdrop_net::{
    ROUTE_COOLDOWN, RouteCandidate, RouteScore, RouteStats, rank_routes, route_key,
};

/// Scoring probe size from the 0.2.0 plan.
pub(crate) const PROBE_BYTES: u64 = 1024 * 1024;
/// Whole-probe budget; individual routes also have a 2.5 s cap.
pub(crate) const PROBE_BUDGET: Duration = Duration::from_secs(4);
/// Never probe more candidates than this in one pass.
pub(crate) const MAX_PROBE_ROUTES: usize = 3;
/// Measurements older than this trigger a background probe.
pub(crate) const FRESH_FOR: Duration = Duration::from_secs(600);

#[derive(Debug, Clone, Copy, Default)]
struct Learning {
    stats: RouteStats,
    last_ok: Option<Instant>,
    last_probe: Option<Instant>,
    last_failure: Option<Instant>,
}

/// One ranked route with the extra bits the UI needs.
#[derive(Debug, Clone)]
pub(crate) struct RankedView {
    pub(crate) key: String,
    pub(crate) address: String,
    pub(crate) kind: String,
    pub(crate) score: f64,
    pub(crate) measured: bool,
    pub(crate) recommended: bool,
    pub(crate) fastest: bool,
    pub(crate) most_stable: bool,
    pub(crate) cooling: bool,
    pub(crate) pinned: bool,
    pub(crate) stats: RouteStats,
}

/// The serialisable recommendation shown next to a peer.
#[derive(Debug, Clone, Serialize)]
pub(crate) struct RecommendationView {
    pub(crate) route: String,
    pub(crate) address: String,
    pub(crate) kind: String,
    pub(crate) score: f64,
    /// `pinned`, `cold_start`, `fastest`, `stable`, `best` or `overall`.
    pub(crate) reason: String,
    pub(crate) measured: bool,
    pub(crate) fastest: bool,
    pub(crate) most_stable: bool,
    pub(crate) pinned: bool,
    pub(crate) route_count: usize,
    pub(crate) mbps: Option<f64>,
    pub(crate) rtt_ms: Option<u32>,
    pub(crate) success_rate: Option<f64>,
    /// How many times slower than the recommended route; `None` when close.
    pub(crate) slower_factor: Option<f64>,
}

/// Live measurements for every route this process has used, plus the user's
/// per-peer override and the global auto-select switch.
#[derive(Debug)]
pub(crate) struct RouteBook {
    learning: HashMap<String, Learning>,
    pins: HashMap<String, String>,
    auto_select: bool,
}

impl Default for RouteBook {
    fn default() -> Self {
        Self {
            learning: HashMap::new(),
            pins: HashMap::new(),
            auto_select: true,
        }
    }
}

impl RouteBook {
    #[must_use]
    pub(crate) fn auto_select(&self) -> bool {
        self.auto_select
    }

    pub(crate) fn set_auto_select(&mut self, enabled: bool) {
        self.auto_select = enabled;
    }

    #[must_use]
    pub(crate) fn pin(&self, peer_id: &str) -> Option<&str> {
        self.pins.get(peer_id).map(String::as_str)
    }

    /// Store or clear a peer override. `auto` and the empty string clear it.
    pub(crate) fn set_pin(&mut self, peer_id: &str, pin: Option<&str>) {
        match pin
            .map(str::trim)
            .filter(|pin| !pin.is_empty() && !pin.eq_ignore_ascii_case("auto"))
        {
            Some(pin) => {
                self.pins.insert(peer_id.to_owned(), pin.to_owned());
            }
            None => {
                self.pins.remove(peer_id);
            }
        }
    }

    fn entry(&mut self, key: &str) -> &mut Learning {
        self.learning.entry(key.to_owned()).or_default()
    }

    /// Record a successful handshake or transfer.
    pub(crate) fn observe(
        &mut self,
        route: &RouteCandidate,
        rtt_ms: u32,
        throughput_bps: Option<u64>,
        now: Instant,
    ) {
        let entry = self.entry(&route_key(route));
        entry.stats.observe_success(rtt_ms, throughput_bps);
        entry.last_ok = Some(now);
        entry.last_failure = None;
    }

    /// Record a failed connection attempt.
    pub(crate) fn fail(&mut self, route: &RouteCandidate, now: Instant) {
        let entry = self.entry(&route_key(route));
        entry.stats.observe_failure();
        entry.last_failure = Some(now);
    }

    /// Record a dropped live connection.
    pub(crate) fn dropped(&mut self, route: &RouteCandidate, now: Instant) {
        let entry = self.entry(&route_key(route));
        entry.stats.record_drop();
        entry.last_failure = Some(now);
    }

    /// Mark a scoring probe complete, whether or not it succeeded.
    pub(crate) fn mark_probed(&mut self, route: &RouteCandidate, now: Instant) {
        self.entry(&route_key(route)).last_probe = Some(now);
    }

    /// Drop measurements and failure history for routes that no longer belong
    /// to a live peer address.
    ///
    /// Learning is keyed by `kind|host|port` and lives for the whole process.
    /// After a peer leaves and rejoins on a new DHCP lease, an old successful
    /// measurement would otherwise outrank the freshly announced route and
    /// keep trying the stale address (which can even belong to another host
    /// now, failing TLS pinning). Forgetting old routes on offline transitions
    /// and primary-address changes keeps fresh discovery order authoritative
    /// until the new paths are measured themselves.
    pub(crate) fn forget(&mut self, routes: &[RouteCandidate]) {
        for route in routes {
            self.learning.remove(&route_key(route));
        }
    }

    #[must_use]
    pub(crate) fn cooling(&self, route: &RouteCandidate, now: Instant) -> bool {
        self.learning
            .get(&route_key(route))
            .and_then(|entry| entry.last_failure)
            .is_some_and(|failure| now.saturating_duration_since(failure) < ROUTE_COOLDOWN)
    }

    #[must_use]
    pub(crate) fn recent_measurement(&self, routes: &[RouteCandidate], now: Instant) -> bool {
        routes.iter().any(|route| {
            self.learning
                .get(&route_key(route))
                .and_then(|entry| entry.last_probe.or(entry.last_ok))
                .is_some_and(|at| now.saturating_duration_since(at) < FRESH_FOR)
        })
    }

    /// Probe only when the peer has more than one path and nothing measured
    /// the current path set recently.
    #[must_use]
    pub(crate) fn needs_probe(&self, routes: &[RouteCandidate], now: Instant) -> bool {
        routes.len() >= 2 && !self.recent_measurement(routes, now)
    }

    fn stats_map(&self) -> HashMap<String, RouteStats> {
        self.learning
            .iter()
            .map(|(key, entry)| (key.clone(), entry.stats))
            .collect()
    }

    /// Hidden routes that share a subnet with a better candidate are not
    /// removed: the user may still pin them. Only sorting changes.
    #[must_use]
    pub(crate) fn ranked(
        &self,
        peer_id: &str,
        routes: &[RouteCandidate],
        now: Instant,
    ) -> Vec<RankedView> {
        let stats = self.stats_map();
        let pinned = self.pin(peer_id);
        let scored = rank_routes(routes, &stats, pinned);
        scored
            .into_iter()
            .map(|score| self.view(&score.route, now, score.pinned, &score))
            .collect()
    }

    fn view(
        &self,
        route: &RouteCandidate,
        now: Instant,
        pinned: bool,
        score: &RouteScore,
    ) -> RankedView {
        // A pinned route that is not first in the cold-start order still needs
        // to be the single "recommended" row in the UI.
        let recommended = score.recommended || pinned;
        RankedView {
            key: route_key(route),
            address: route.peer.to_string(),
            kind: route.kind.as_str().to_owned(),
            score: score.score,
            measured: score.measured,
            recommended,
            fastest: score.fastest,
            most_stable: score.most_stable,
            cooling: self.cooling(route, now),
            pinned,
            stats: score.stats,
        }
    }

    /// Routes to try in order. Cooling routes go last but are never removed:
    /// if every path failed recently, trying them again beats refusing to send.
    #[must_use]
    pub(crate) fn ordered(
        &self,
        peer_id: &str,
        routes: &[RouteCandidate],
        now: Instant,
    ) -> Vec<RouteCandidate> {
        if !self.auto_select && self.pin(peer_id).is_none() {
            return routes.to_vec();
        }
        let ranked = self.ranked(peer_id, routes, now);
        let mut ordered: Vec<RouteCandidate> = ranked
            .iter()
            .filter(|view| !view.cooling)
            .filter_map(|view| {
                routes
                    .iter()
                    .find(|route| route_key(route) == view.key)
                    .cloned()
            })
            .collect();
        for route in routes {
            if !ordered
                .iter()
                .any(|item| route_key(item) == route_key(route))
            {
                ordered.push(route.clone());
            }
        }
        ordered
    }

    /// Recommendation for the UI. Only produced when the peer has at least two
    /// paths, matching the plan's "do not nag" rule.
    #[must_use]
    pub(crate) fn recommendation(
        &self,
        peer_id: &str,
        routes: &[RouteCandidate],
        now: Instant,
    ) -> Option<RecommendationView> {
        if routes.len() < 2 {
            return None;
        }
        let ranked = self.ranked(peer_id, routes, now);
        let best = ranked.iter().find(|view| view.recommended)?;
        let reason = if best.pinned {
            "pinned"
        } else if !best.measured {
            "cold_start"
        } else if best.fastest && best.most_stable {
            "best"
        } else if best.fastest {
            "fastest"
        } else if best.most_stable {
            "stable"
        } else {
            "overall"
        };
        let best_bps = best.stats.throughput_bps.unwrap_or(0);
        let fastest_bps = ranked
            .iter()
            .filter_map(|view| view.stats.throughput_bps)
            .max()
            .unwrap_or(0);
        let slower_factor = (best_bps > 0 && fastest_bps > best_bps)
            .then(|| fastest_bps as f64 / best_bps as f64)
            .filter(|factor| *factor >= 1.25);
        let success_rate = (best.stats.attempts > 0)
            .then(|| f64::from(best.stats.successes) / f64::from(best.stats.attempts));
        Some(RecommendationView {
            route: best.key.clone(),
            address: best.address.clone(),
            kind: best.kind.clone(),
            score: best.score,
            reason: reason.to_owned(),
            measured: best.measured,
            fastest: best.fastest,
            most_stable: best.most_stable,
            pinned: best.pinned,
            route_count: routes.len(),
            mbps: best
                .stats
                .throughput_bps
                .map(|bps| bps as f64 / 1_000_000.0),
            rtt_ms: best.stats.rtt_ms,
            success_rate,
            slower_factor,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use sparkdrop_net::{DiscoverySource, LinkKind, PeerAddr};

    fn route(host: &str, kind: LinkKind, local: &str) -> RouteCandidate {
        RouteCandidate::new(
            PeerAddr::new(host, 47_200),
            local.parse().expect("ip"),
            kind,
            DiscoverySource::MULTICAST,
        )
    }

    fn routes() -> Vec<RouteCandidate> {
        vec![
            route("192.168.1.20", LinkKind::WifiLan, "192.168.1.5"),
            route("192.168.42.129", LinkKind::Usb, "192.168.42.5"),
        ]
    }

    #[test]
    fn cold_start_prefers_usb_over_wifi() {
        let book = RouteBook::default();
        let now = Instant::now();
        let ordered = book.ordered("peer", &routes(), now);
        assert_eq!(ordered[0].kind, LinkKind::Usb);
        let recommendation = book.recommendation("peer", &routes(), now).expect("rec");
        assert_eq!(recommendation.reason, "cold_start");
        assert_eq!(recommendation.kind, "usb");
    }

    #[test]
    fn measurements_override_the_cold_start_prior() {
        let mut book = RouteBook::default();
        let now = Instant::now();
        let routes = routes();
        book.observe(&routes[0], 8, Some(40_000_000), now);
        book.observe(&routes[1], 2, Some(5_000_000), now);
        let recommendation = book.recommendation("peer", &routes, now).expect("rec");
        assert_eq!(recommendation.kind, "wifi");
        assert!(recommendation.fastest);
        // The faster path also wins on stability here, so the UI collapses the
        // three labels into "best" (Đề xuất + nhanh nhất và ổn định nhất).
        assert!(
            matches!(recommendation.reason.as_str(), "fastest" | "best"),
            "unexpected reason {}",
            recommendation.reason
        );
    }

    #[test]
    fn a_pin_wins_over_the_score() {
        let mut book = RouteBook::default();
        let now = Instant::now();
        let routes = routes();
        book.observe(&routes[0], 8, Some(40_000_000), now);
        book.observe(&routes[1], 2, Some(5_000_000), now);
        book.set_pin("peer", Some("usb"));
        let recommendation = book.recommendation("peer", &routes, now).expect("rec");
        assert_eq!(recommendation.kind, "usb");
        assert_eq!(recommendation.reason, "pinned");
        assert_eq!(book.ordered("peer", &routes, now)[0].kind, LinkKind::Usb);
    }

    #[test]
    fn fresh_measurements_skip_the_probe() {
        let mut book = RouteBook::default();
        let now = Instant::now();
        let routes = routes();
        assert!(book.needs_probe(&routes, now));
        book.observe(&routes[0], 5, Some(10_000_000), now);
        assert!(!book.needs_probe(&routes, now));
        assert!(book.needs_probe(&routes, now + FRESH_FOR + Duration::from_secs(1)));
    }

    #[test]
    fn failed_routes_cool_down_but_remain_last_resort() {
        let mut book = RouteBook::default();
        let now = Instant::now();
        let routes = routes();
        book.fail(&routes[1], now);
        let ordered = book.ordered("peer", &routes, now);
        assert_eq!(ordered[0].kind, LinkKind::WifiLan, "USB is cooling down");
        assert_eq!(ordered.len(), 2);
        let later = now + ROUTE_COOLDOWN + Duration::from_secs(1);
        assert_eq!(book.ordered("peer", &routes, later)[0].kind, LinkKind::Usb);
    }

    #[test]
    fn forgetting_route_learning_restores_fresh_discovery_order() {
        let mut book = RouteBook::default();
        let now = Instant::now();
        let old = route("192.168.1.20", LinkKind::WifiLan, "192.168.1.5");
        let fresh = route("192.168.1.21", LinkKind::WifiLan, "192.168.1.5");
        book.observe(&old, 2, Some(80_000_000), now);
        // With stale learning intact the old address wins even when the fresh
        // discovery address is listed first.
        assert_eq!(
            book.ordered("peer", &[fresh.clone(), old.clone()], now)[0]
                .peer
                .host,
            "192.168.1.20"
        );
        book.forget(std::slice::from_ref(&old));
        assert_eq!(
            book.ordered("peer", &[fresh, old], now)[0].peer.host,
            "192.168.1.21"
        );
    }

    #[test]
    fn recommendations_need_two_routes() {
        let book = RouteBook::default();
        let single = vec![route("192.168.1.20", LinkKind::WifiLan, "192.168.1.5")];
        assert!(
            book.recommendation("peer", &single, Instant::now())
                .is_none()
        );
    }
}
