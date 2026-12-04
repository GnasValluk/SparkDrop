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

/// Measure one explicit route. Unlike [`probe_routes`] this never falls back to
/// another candidate, which is what the scoring loop needs to attribute the
/// result to the right interface.
pub async fn probe_route(
    route: &RouteCandidate,
    identity: &Identity,
    expected_fingerprint: Option<[u8; 32]>,
    bytes: u64,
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
    timeout(SCORE_PROBE_TIMEOUT, inner).await.map_err(|_| {
        NetError::Io(io::Error::new(
            io::ErrorKind::TimedOut,
            format!("probe route {} timed out", route.peer),
        ))
    })?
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
        match run_probe(stream, identity, bytes).await {
            Ok(report) => return Ok((report, route.clone())),
            Err(error) if !error.is_retryable() => return Err(error),
            Err(error) => last_error = Some(error),
        }
    }
    Err(last_error.unwrap_or_else(|| NetError::Protocol("no route candidates".into())))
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
