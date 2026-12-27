//! Diagnostics throughput probe (control-plane extension).
//!
//! The probe reuses the normal mutual-TLS control connection: after
//! `HELLO`/`HELLO_ACK` the client sends [`ControlMessage::Probe`] followed by
//! raw payload bytes, and the receiver drains exactly that many bytes before
//! answering [`ControlMessage::ProbeAck`]. Measuring the write plus the ack
//! avoids touching the transfer journal or the offer UI, so a probe never
//! shows up in history.

use std::{
    io,
    net::IpAddr,
    time::{Duration, Instant},
};

use sparkdrop_proto::ControlMessage;
use tokio::{io::AsyncWriteExt, net::TcpStream, time::timeout};
use tokio_rustls::{TlsConnector, client};

use crate::{
    Identity, NetError, PeerAddr, ROUTE_CONNECT_TIMEOUT, RouteCandidate,
    framed::{read_control, write_control},
    session::{check_version, connect_tls_via, hello_for, peer_fingerprint},
};

/// Largest probe the receiver accepts. Keeps a stray client from pinning the
/// accept loop for a long time.
pub const MAX_PROBE_BYTES: u64 = 256 * 1024 * 1024;

/// Default probe size: about a second on Gigabit Ethernet.
pub const DEFAULT_PROBE_BYTES: u64 = 32 * 1024 * 1024;

/// Result of a successful probe.
#[derive(Debug, Clone)]
pub struct ProbeReport {
    pub bytes: u64,
    pub elapsed: Duration,
    pub peer_fingerprint: [u8; 32],
}

impl ProbeReport {
    /// Payload throughput in bytes per second.
    #[must_use]
    pub fn bytes_per_second(&self) -> u64 {
        let seconds = self.elapsed.as_secs_f64();
        if seconds <= 0.0 {
            return 0;
        }
        (self.bytes as f64 / seconds) as u64
    }
}

/// Measure the throughput of one TLS control connection to `addr`.
pub async fn probe_throughput(
    addr: &PeerAddr,
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
) -> Result<ProbeReport, NetError> {
    probe_throughput_via(addr, None, identity, expected_fingerprint, bytes).await
}

type ProbeStream = client::TlsStream<TcpStream>;

/// Probe `addr` while binding the outgoing socket to `local_ip`, so the probe
/// measures the same interface the transfer will use.
pub async fn probe_throughput_via(
    addr: &PeerAddr,
    local_ip: Option<IpAddr>,
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
) -> Result<ProbeReport, NetError> {
    let config = identity.client_config(expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let stream = connect_probe(&connector, addr, local_ip, expected_fingerprint).await?;
    run_probe(stream, identity, bytes).await
}

/// Open and pin the probe connection. Only this step gets the route-connect
/// timeout; the probe payload may legitimately take longer on a slow link.
async fn connect_probe(
    connector: &TlsConnector,
    addr: &PeerAddr,
    local_ip: Option<IpAddr>,
    expected_fingerprint: Option<[u8; 32]>,
) -> Result<ProbeStream, NetError> {
    let stream = connect_tls_via(connector, addr, local_ip).await?;
    let peer = peer_fingerprint(stream.get_ref().1.peer_certificates())?;
    if expected_fingerprint.is_some_and(|expected| expected != peer) {
        return Err(NetError::Certificate(
            "certificate fingerprint mismatch".to_owned(),
        ));
    }
    Ok(stream)
}

async fn run_probe(
    mut stream: ProbeStream,
    identity: &Identity,
    bytes: u64,
) -> Result<ProbeReport, NetError> {
    let bytes = bytes.clamp(1, MAX_PROBE_BYTES);
    let peer = peer_fingerprint(stream.get_ref().1.peer_certificates())?;

    write_control(
        &mut stream,
        &ControlMessage::Hello(hello_for(identity, "SparkDrop")),
    )
    .await?;
    let hello = read_control(&mut stream).await?;
    let ControlMessage::HelloAck(hello) = hello else {
        return Err(NetError::Protocol(format!(
            "expected HELLO_ACK, got {hello:?}"
        )));
    };
    check_version(&hello)?;
    if hello.fingerprint != peer {
        return Err(NetError::Certificate(
            "peer announced a different certificate".to_owned(),
        ));
    }

    let nonce = rand_nonce();
    let started = Instant::now();
    write_control(&mut stream, &ControlMessage::Probe { nonce, bytes }).await?;

    let chunk = vec![0xA5_u8; 64 * 1024];
    let mut remaining = bytes;
    while remaining > 0 {
        let len = remaining.min(chunk.len() as u64) as usize;
        stream.write_all(&chunk[..len]).await?;
        remaining -= len as u64;
    }
    stream.flush().await?;

    let ack = read_control(&mut stream).await?;
    let ControlMessage::ProbeAck { nonce: acked } = ack else {
        return Err(NetError::Protocol(format!(
            "expected PROBE_ACK, got {ack:?}"
        )));
    };
    if acked != nonce {
        return Err(NetError::Protocol("probe nonce mismatch".to_owned()));
    }
    let elapsed = started.elapsed();

    // Tell the receiver the connection is finished so its accept loop does not
    // treat the close as a failed offer.
    let _ = write_control(
        &mut stream,
        &ControlMessage::Cancel {
            reason: "probe complete".to_owned(),
        },
    )
    .await;

    Ok(ProbeReport {
        bytes,
        elapsed,
        peer_fingerprint: peer,
    })
}

/// Probe preset used by route scoring: 1 MiB with a short timeout so three
/// candidates fit inside the plan's four-second budget.
pub const SCORE_PROBE_BYTES: u64 = 1024 * 1024;
/// Per-route timeout for a scoring probe (connect + payload).
pub const SCORE_PROBE_TIMEOUT: Duration = Duration::from_millis(2_500);

/// Timeout for an explicit user-requested probe. A fixed scoring timeout would
/// abort a legitimate 32 MiB measurement on a slow Wi-Fi link, so scale the
/// payload budget with the requested size.
#[must_use]
pub fn probe_timeout_for(bytes: u64) -> Duration {
    const BASE_SECONDS: u64 = 10;
    const SECONDS_PER_MIB: u64 = 2;
    const MAX_SECONDS: u64 = 120;
    let mib = bytes.div_ceil(1024 * 1024);
    let seconds = BASE_SECONDS
        .saturating_add(mib.saturating_mul(SECONDS_PER_MIB))
        .min(MAX_SECONDS);
    Duration::from_secs(seconds)
}

/// Measure one explicit route with a caller-provided timeout. Unlike
/// [`probe_routes`] this never falls back to another candidate, so the scoring
/// loop can attribute the result to the right interface.
pub async fn probe_route_with_timeout(
    route: &RouteCandidate,
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
    limit: Duration,
) -> Result<ProbeReport, NetError> {
    let config = identity.client_config(expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let inner = async {
        let stream = connect_probe(
            &connector,
            &route.peer,
            route.bind_addr(),
            expected_fingerprint,
        )
        .await?;
        run_probe(stream, identity, bytes).await
    };
    timeout(limit, inner).await.map_err(|_| {
        NetError::Io(io::Error::new(
            io::ErrorKind::TimedOut,
            format!("probe route {} timed out", route.peer),
        ))
    })?
}

/// Measure one explicit route with the scoring timeout.
pub async fn probe_route(
    route: &RouteCandidate,
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
) -> Result<ProbeReport, NetError> {
    probe_route_with_timeout(
        route,
        identity,
        expected_fingerprint,
        bytes,
        SCORE_PROBE_TIMEOUT,
    )
    .await
}

/// Probe candidate routes in order and return the first report together with
/// the route that produced it. Non-retryable failures (certificate pinning,
/// protocol violations) stop the loop so a wrong identity is never masked by a
/// later route.
pub async fn probe_routes(
    routes: &[RouteCandidate],
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
) -> Result<(ProbeReport, RouteCandidate), NetError> {
    let config = identity.client_config(expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let mut last_error = None;
    for route in routes {
        let stream = match timeout(
            ROUTE_CONNECT_TIMEOUT,
            connect_probe(
                &connector,
                &route.peer,
                route.bind_addr(),
                expected_fingerprint,
            ),
        )
        .await
        {
            Ok(Ok(stream)) => stream,
            Ok(Err(error)) if !error.is_retryable() => return Err(error),
            Ok(Err(error)) => {
                last_error = Some(error);
                continue;
            }
            Err(_) => {
                last_error = Some(NetError::Io(io::Error::new(
                    io::ErrorKind::TimedOut,
                    format!("probe route {} timed out", route.peer),
                )));
                continue;
            }
        };
        let limit = probe_timeout_for(bytes);
        match timeout(limit, run_probe(stream, identity, bytes)).await {
            Ok(Ok(report)) => return Ok((report, route.clone())),
            Ok(Err(error)) if !error.is_retryable() => return Err(error),
            Ok(Err(error)) => last_error = Some(error),
            Err(_) => {
                last_error = Some(NetError::Io(io::Error::new(
                    io::ErrorKind::TimedOut,
                    format!("probe route {} timed out", route.peer),
                )));
            }
        }
    }
    Err(last_error.unwrap_or_else(|| NetError::Protocol("no route candidates".into())))
}

/// Verify that the SparkDrop control plane at `host:port` still holds the
/// pinned identity.
///
/// A plain TCP connect proves only that *something* listens on an address. A
/// stale DHCP lease reassigned to another host, or a port reused by another
/// service, would otherwise keep a departed device "online". This probe
/// completes a mutual TLS handshake pinned to `expected`, checks the
/// `HELLO`/`HELLO_ACK` fingerprint, and finishes with a cheap `PING`/`PONG`
/// round trip plus the clean `CANCEL` teardown the receiver recognises.
pub async fn verify_peer_identity(
    host: &str,
    port: u16,
    identity: &Identity,
    expected: [u8; 32],
    budget: Duration,
) -> bool {
    let Ok(config) = identity.client_config(Some(expected)) else {
        return false;
    };
    let connector = TlsConnector::from(config);
    let addr = PeerAddr::new(host.to_owned(), port);
    let attempt = async {
        let mut stream = connect_tls_via(&connector, &addr, None).await?;
        let peer = peer_fingerprint(stream.get_ref().1.peer_certificates())?;
        if peer != expected {
            return Ok::<bool, NetError>(false);
        }
        write_control(
            &mut stream,
            &ControlMessage::Hello(hello_for(identity, "SparkDrop")),
        )
        .await?;
        let ack = read_control(&mut stream).await?;
        let ControlMessage::HelloAck(hello) = ack else {
            return Ok(false);
        };
        check_version(&hello)?;
        if hello.fingerprint != expected {
            return Ok(false);
        }
        let nonce = rand_nonce();
        write_control(&mut stream, &ControlMessage::Ping { nonce }).await?;
        let reply = read_control(&mut stream).await?;
        let verified = matches!(reply, ControlMessage::Pong { nonce: echoed } if echoed == nonce);
        if verified {
            let _ = write_control(
                &mut stream,
                &ControlMessage::Cancel {
                    reason: "probe complete".to_owned(),
                },
            )
            .await;
        }
        Ok(verified)
    };
    matches!(timeout(budget, attempt).await, Ok(Ok(true)))
}

fn rand_nonce() -> u64 {
    let mut bytes = [0_u8; 8];
    if rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut bytes)
        .is_err()
    {
        return 0;
    }
    u64::from_le_bytes(bytes)
}

#[cfg(test)]
mod tests {
    use std::sync::{Arc, atomic::AtomicBool};

    use sparkdrop_proto::ConflictPolicy;
    use tokio::net::TcpListener;

    use super::*;
    use crate::{AcceptSessionFn, Identity, InboundOptions, serve_incoming};

    #[test]
    fn user_probe_timeout_scales_with_payload() {
        assert!(
            probe_timeout_for(DEFAULT_PROBE_BYTES) > SCORE_PROBE_TIMEOUT,
            "a 32 MiB user probe must not reuse the 2.5 s scoring cap"
        );
        assert_eq!(probe_timeout_for(1), Duration::from_secs(12));
        assert!(probe_timeout_for(MAX_PROBE_BYTES) <= Duration::from_secs(120));
        assert!(
            probe_timeout_for(DEFAULT_PROBE_BYTES) > Duration::from_secs(30),
            "slow Wi-Fi links need room for a full 32 MiB transfer"
        );
    }

    #[tokio::test]
    async fn identity_probe_accepts_only_the_pinned_peer() {
        let server_identity = Identity::generate().expect("server identity");
        let server_fp = server_identity.fingerprint();
        let listener = TcpListener::bind(("127.0.0.1", 0)).await.expect("bind");
        let port = listener.local_addr().expect("addr").port();
        let dir = tempfile::tempdir().expect("tempdir");
        let accept: AcceptSessionFn = Arc::new(|_: &sparkdrop_proto::Offer, _: [u8; 32]| None);
        let options = Arc::new(InboundOptions {
            device_name: "probe-target".to_owned(),
            out_dir: dir.path().join("received"),
            out_dir_provider: None,
            conflict: ConflictPolicy::Rename,
            max_bytes: crate::DEFAULT_MAX_BYTES,
            max_items: crate::DEFAULT_MAX_ITEMS,
            limiter: None,
            accept,
            on_outcome: Arc::new(|_| {}),
            on_chat: None,
        });
        let running = Arc::new(AtomicBool::new(true));
        let task = tokio::spawn(async move {
            serve_incoming(&listener, &server_identity, options, running).await;
        });

        let client_identity = Identity::generate().expect("client identity");
        assert!(
            verify_peer_identity(
                "127.0.0.1",
                port,
                &client_identity,
                server_fp,
                Duration::from_secs(3),
            )
            .await,
            "the pinned identity must verify"
        );

        let wrong = Identity::generate().expect("wrong identity").fingerprint();
        assert!(
            !verify_peer_identity(
                "127.0.0.1",
                port,
                &client_identity,
                wrong,
                Duration::from_secs(3),
            )
            .await,
            "a different certificate fingerprint must be rejected"
        );
        task.abort();
    }
}
