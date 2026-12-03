//! Diagnostics throughput probe (control-plane extension).
//!
//! The probe reuses the normal mutual-TLS control connection: after
//! `HELLO`/`HELLO_ACK` the client sends [`ControlMessage::Probe`] followed by
//! raw payload bytes, and the receiver drains exactly that many bytes before
//! answering [`ControlMessage::ProbeAck`]. Measuring the write plus the ack
//! avoids touching the transfer journal or the offer UI, so a probe never
//! shows up in history.

use std::time::{Duration, Instant};

use sparkdrop_proto::ControlMessage;
use tokio::io::AsyncWriteExt;
use tokio_rustls::TlsConnector;

use crate::{
    Identity, NetError, PeerAddr,
    framed::{read_control, write_control},
    session::{check_version, connect_tls, hello_for, peer_fingerprint},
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
    let bytes = bytes.clamp(1, MAX_PROBE_BYTES);
    let config = identity.client_config(expected_fingerprint)?;
    let connector = TlsConnector::from(config);
    let mut stream = connect_tls(&connector, addr).await?;
    let peer = peer_fingerprint(stream.get_ref().1.peer_certificates())?;
    if expected_fingerprint.is_some_and(|expected| expected != peer) {
        return Err(NetError::Certificate(
            "certificate fingerprint mismatch".to_owned(),
        ));
    }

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
