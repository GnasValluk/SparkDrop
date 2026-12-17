//! PIN/QR pairing and the short authentication string (SAS).
//!
//! Pairing runs on a dedicated mutual-TLS control connection. The receiver
//! shows a one-time 6-digit PIN (or a QR link containing a 32-byte token and
//! its certificate fingerprint), the sender proves it saw that secret, and
//! both sides display the same SAS derived from the two certificates. If the
//! users confirm the code, each side stores the peer fingerprint in the trust
//! store.
//!
//! The trust store itself lives in `sparkdrop-store`; this module only calls a
//! [`TrustLookup`] callback, which keeps the networking layer free of SQLite.

use std::{fmt, sync::Arc, time::Duration};

use sparkdrop_proto::{ControlMessage, ErrorCode, Hello, PairRequest, PairResponse, Platform};
use thiserror::Error;
use tokio::net::{TcpListener, TcpStream};
use tokio_rustls::{TlsAcceptor, TlsConnector, client, server};

use crate::{
    AddrError, NetError, PeerAddr,
    framed::{read_control, write_control},
    session::{check_version, connect_tls, hello_for, peer_fingerprint},
    tls::{Identity, hex_fingerprint, parse_fingerprint},
};

/// How the trust store classifies the peer at the start of pairing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PairTrust {
    /// The device was never seen before; the users must compare the SAS.
    New,
    /// The stored fingerprint matches; SAS confirmation can be skipped.
    Known,
    /// The stored `device_id` has a different fingerprint: block pairing.
    Changed { stored: [u8; 32] },
}

/// Callback used by pairing to consult the trust store.
pub type TrustLookup = Arc<dyn Fn([u8; 16], [u8; 32]) -> PairTrust + Send + Sync>;

/// Callback that asks a user to confirm the displayed SAS.
pub type SasConfirm = Arc<dyn Fn(u32) -> bool + Send + Sync>;

/// Receiver-side pairing settings.
pub struct PairServerOptions {
    pub device_name: String,
    /// One-time 6-digit PIN shown on screen.
    pub pin: String,
    /// One-time 32-byte token embedded in the QR link.
    pub token: [u8; 32],
    /// Optional pin for the client certificate (known devices only).
    pub expected_client: Option<[u8; 32]>,
    pub trust: TrustLookup,
    pub confirm: SasConfirm,
}

impl fmt::Debug for PairServerOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("PairServerOptions")
            .field("device_name", &self.device_name)
            .field("pin", &"<redacted>")
            .field(
                "expected_client",
                &self.expected_client.map(hex_fingerprint),
            )
            .finish_non_exhaustive()
    }
}

impl PairServerOptions {
    /// Create receiver options and derive the PIN from `token`.
    #[must_use]
    pub fn new(device_name: impl Into<String>, token: [u8; 32]) -> Self {
        Self {
            device_name: device_name.into(),
            pin: pin_from_token(&token),
            token,
            expected_client: None,
            trust: Arc::new(|_, _| PairTrust::New),
            confirm: Arc::new(|_| true),
        }
    }
}

/// Sender-side pairing settings.
pub struct PairClientOptions {
    pub device_name: String,
    /// PIN typed by the user when the QR link was not scanned.
    pub pin: Option<String>,
    /// Token read from the QR link; stronger than the PIN.
    pub token: Option<[u8; 32]>,
    /// Receiver certificate pin from the QR link or discovery record.
    pub expected_fingerprint: Option<[u8; 32]>,
    pub trust: TrustLookup,
    pub confirm: SasConfirm,
}

impl fmt::Debug for PairClientOptions {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("PairClientOptions")
            .field("device_name", &self.device_name)
            .field("pin", &self.pin.as_ref().map(|_| "<redacted>"))
            .field("token", &self.token.map(|_| "<redacted>"))
            .field(
                "expected_fingerprint",
                &self.expected_fingerprint.map(hex_fingerprint),
            )
            .finish_non_exhaustive()
    }
}

impl PairClientOptions {
    /// Create sender options with no PIN, token or certificate pin.
    #[must_use]
    pub fn new(device_name: impl Into<String>) -> Self {
        Self {
            device_name: device_name.into(),
            pin: None,
            token: None,
            expected_fingerprint: None,
            trust: Arc::new(|_, _| PairTrust::New),
            confirm: Arc::new(|_| true),
        }
    }
}

/// The peer that was paired successfully.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairedPeer {
    pub fingerprint: [u8; 32],
    pub device_id: [u8; 16],
    pub name: String,
    pub platform: Platform,
    /// The 6-digit code both users compared.
    pub sas: u32,
    /// Trust state observed before the handshake completed.
    pub trust: PairTrust,
}

/// Accept one pairing connection. Returns after both sides confirmed the SAS.
pub async fn pair_listen(
    listener: TcpListener,
    identity: &Identity,
    options: PairServerOptions,
) -> Result<PairedPeer, NetError> {
    let mut stream = accept_pairing(&listener, identity, options.expected_client).await?;
    let peer_fingerprint = peer_fingerprint(stream.get_ref().1.peer_certificates())?;

    let peer_hello = match read_control(&mut stream).await? {
        ControlMessage::Hello(hello) => hello,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected HELLO during pairing, got {other:?}"
            )));
        }
    };
    check_version(&peer_hello)?;
    validate_hello(&peer_hello, peer_fingerprint)?;

    let trust = (options.trust)(peer_hello.device_id, peer_hello.fingerprint);
    if let PairTrust::Changed { stored } = trust {
        let message = format!(
            "fingerprint changed for device {}: stored {}, presented {}",
            hex_fingerprint(peer_hello.fingerprint),
            hex_fingerprint(stored),
            hex_fingerprint(peer_fingerprint)
        );
        let _ = write_control(
            &mut stream,
            &ControlMessage::Error {
                code: ErrorCode::AUTH_FAILED,
                message: message.clone(),
            },
        )
        .await;
        return Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            message,
        });
    }

    write_control(
        &mut stream,
        &ControlMessage::HelloAck(hello_for(identity, &options.device_name)),
    )
    .await?;

    let request = match read_control(&mut stream).await? {
        ControlMessage::PairRequest(request) => request,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected PAIR_REQUEST, got {other:?}"
            )));
        }
    };

    let sas = sas_code(identity.fingerprint(), peer_fingerprint);
    let pin_ok = request
        .pin
        .as_deref()
        .is_some_and(|pin| constant_time_eq(pin.as_bytes(), options.pin.as_bytes()));
    let token_ok = request
        .token
        .is_some_and(|token| constant_time_eq(&token, &options.token));
    if !(pin_ok || token_ok) {
        let message = "pairing PIN or QR token did not match".to_owned();
        let _ = write_control(
            &mut stream,
            &ControlMessage::PairResponse(PairResponse {
                accepted: false,
                code: ErrorCode::AUTH_FAILED,
                message: message.clone(),
                sas,
            }),
        )
        .await;
        return Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            message,
        });
    }

    // A known device with the stored fingerprint can skip the manual check.
    let local_sas_ok = trust == PairTrust::Known || (options.confirm)(sas);
    if !local_sas_ok {
        let message = "receiver rejected the SAS".to_owned();
        let _ = write_control(
            &mut stream,
            &ControlMessage::PairResponse(PairResponse {
                accepted: false,
                code: ErrorCode::AUTH_FAILED,
                message: message.clone(),
                sas,
            }),
        )
        .await;
        return Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            message,
        });
    }
    write_control(
        &mut stream,
        &ControlMessage::PairResponse(PairResponse {
            accepted: true,
            code: ErrorCode::REJECTED,
            message: String::new(),
            sas,
        }),
    )
    .await?;

    let client_ok = match read_control(&mut stream).await? {
        ControlMessage::PairConfirm { sas_ok } => sas_ok,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected PAIR_CONFIRM, got {other:?}"
            )));
        }
    };
    if !client_ok {
        let _ = write_control(&mut stream, &ControlMessage::PairConfirm { sas_ok: false }).await;
        return Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            message: "sender rejected the SAS".to_owned(),
        });
    }
    write_control(&mut stream, &ControlMessage::PairConfirm { sas_ok: true }).await?;

    Ok(PairedPeer {
        fingerprint: peer_fingerprint,
        device_id: peer_hello.device_id,
        name: peer_hello.name,
        platform: peer_hello.platform,
        sas,
        trust,
    })
}

/// Pair with a receiver that is showing a PIN or QR link.
pub async fn pair_connect(
    addr: &PeerAddr,
    identity: &Identity,
    options: PairClientOptions,
) -> Result<PairedPeer, NetError> {
    let mut stream = connect_pairing(addr, identity, options.expected_fingerprint).await?;
    let peer_fingerprint = peer_fingerprint(stream.get_ref().1.peer_certificates())?;

    write_control(
        &mut stream,
        &ControlMessage::Hello(hello_for(identity, &options.device_name)),
    )
    .await?;
    let peer_hello = match read_control(&mut stream).await? {
        ControlMessage::HelloAck(hello) => hello,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected HELLO_ACK during pairing, got {other:?}"
            )));
        }
    };
    check_version(&peer_hello)?;
    validate_hello(&peer_hello, peer_fingerprint)?;

    let trust = (options.trust)(peer_hello.device_id, peer_hello.fingerprint);
    if let PairTrust::Changed { stored } = trust {
        return Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            message: format!(
                "fingerprint changed for device {}: stored {}, presented {}",
                hex_fingerprint(peer_hello.fingerprint),
                hex_fingerprint(stored),
                hex_fingerprint(peer_fingerprint)
            ),
        });
    }

    write_control(
        &mut stream,
        &ControlMessage::PairRequest(PairRequest {
            pin: options.pin.clone(),
            token: options.token,
        }),
    )
    .await?;

    let response = match read_control(&mut stream).await? {
        ControlMessage::PairResponse(response) => response,
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected PAIR_RESPONSE, got {other:?}"
            )));
        }
    };
    if !response.accepted {
        return Err(NetError::Rejected {
            code: response.code,
            message: response.message,
        });
    }

    let sas = sas_code(identity.fingerprint(), peer_fingerprint);
    if response.sas != sas {
        return Err(NetError::Protocol(format!(
            "receiver sent SAS {:06}, expected {sas:06}",
            response.sas
        )));
    }

    let sas_ok = trust == PairTrust::Known || (options.confirm)(sas);
    write_control(&mut stream, &ControlMessage::PairConfirm { sas_ok }).await?;
    if !sas_ok {
        return Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            message: "sender rejected the SAS".to_owned(),
        });
    }
    match read_control(&mut stream).await? {
        ControlMessage::PairConfirm { sas_ok: true } => {}
        ControlMessage::PairConfirm { sas_ok: false } => {
            return Err(NetError::Rejected {
                code: ErrorCode::AUTH_FAILED,
                message: "receiver rejected the SAS".to_owned(),
            });
        }
        ControlMessage::Error { code, message } => return Err(NetError::Peer { code, message }),
        other => {
            return Err(NetError::Protocol(format!(
                "expected PAIR_CONFIRM, got {other:?}"
            )));
        }
    }

    Ok(PairedPeer {
        fingerprint: peer_fingerprint,
        device_id: peer_hello.device_id,
        name: peer_hello.name,
        platform: peer_hello.platform,
        sas,
        trust,
    })
}

async fn accept_pairing(
    listener: &TcpListener,
    identity: &Identity,
    expected_client: Option<[u8; 32]>,
) -> Result<server::TlsStream<TcpStream>, NetError> {
    let (tcp, _peer) = listener.accept().await.map_err(NetError::Io)?;
    tcp.set_nodelay(true).map_err(NetError::Io)?;
    let config = identity.server_config(expected_client)?;
    let acceptor = TlsAcceptor::from(config);
    acceptor.accept(tcp).await.map_err(NetError::Io)
}

async fn connect_pairing(
    addr: &PeerAddr,
    identity: &Identity,
    expected_server: Option<[u8; 32]>,
) -> Result<client::TlsStream<TcpStream>, NetError> {
    let config = identity.client_config(expected_server)?;
    let connector = TlsConnector::from(config);
    connect_tls(&connector, addr).await
}

fn validate_hello(hello: &Hello, peer_fingerprint: [u8; 32]) -> Result<(), NetError> {
    if hello.fingerprint != peer_fingerprint {
        return Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            message: format!(
                "HELLO fingerprint {} does not match the TLS certificate {}",
                hex_fingerprint(hello.fingerprint),
                hex_fingerprint(peer_fingerprint)
            ),
        });
    }
    let mut expected_id = [0_u8; 16];
    expected_id.copy_from_slice(&peer_fingerprint[..16]);
    if hello.device_id != expected_id {
        return Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            message: "HELLO device_id does not match the certificate".to_owned(),
        });
    }
    let capabilities = hello.capabilities;
    if capabilities & sparkdrop_proto::control::CAP_PAIRING == 0 {
        return Err(NetError::Protocol(
            "peer does not advertise the pairing capability".to_owned(),
        ));
    }
    Ok(())
}

/// Derive the one-time 6-digit PIN shown next to the QR code.
#[must_use]
pub fn pin_from_token(token: &[u8; 32]) -> String {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"sparkdrop-pin-v1");
    hasher.update(token);
    let hash = hasher.finalize();
    let value = u32::from_le_bytes([
        hash.as_bytes()[0],
        hash.as_bytes()[1],
        hash.as_bytes()[2],
        hash.as_bytes()[3],
    ]) % 1_000_000;
    format!("{value:06}")
}

/// Generate a fresh one-time token and its PIN.
pub fn random_pairing_secret() -> Result<([u8; 32], String), NetError> {
    let mut token = [0_u8; 32];
    rustls::crypto::ring::default_provider()
        .secure_random
        .fill(&mut token)
        .map_err(|_| NetError::Certificate("secure random source failed".to_owned()))?;
    let pin = pin_from_token(&token);
    Ok((token, pin))
}

/// Derive the 6-digit SAS from both certificate fingerprints. The result is
/// symmetric: both sides see the same code regardless of who initiated.
#[must_use]
pub fn sas_code(a: [u8; 32], b: [u8; 32]) -> u32 {
    let (first, second) = if a <= b { (a, b) } else { (b, a) };
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"sparkdrop-sas-v1");
    hasher.update(&first);
    hasher.update(&second);
    let hash = hasher.finalize();
    u32::from_le_bytes([
        hash.as_bytes()[0],
        hash.as_bytes()[1],
        hash.as_bytes()[2],
        hash.as_bytes()[3],
    ]) % 1_000_000
}

/// Format a SAS as `123 456` for display.
#[must_use]
pub fn format_sas(code: u32) -> String {
    format!("{:03} {:03}", code / 1000, code % 1000)
}

/// QR payload handed from the receiver to the sender.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairingTicket {
    pub addr: PeerAddr,
    pub fingerprint: [u8; 32],
    pub token: [u8; 32],
    /// Link the receiver built the QR for (`wifi`, `usb`, `wifi_direct`, ...).
    /// Old parsers ignore it; new senders use it only for labels and routing
    /// hints, never for trust.
    pub kind: Option<String>,
}

impl PairingTicket {
    #[must_use]
    pub fn new(addr: PeerAddr, fingerprint: [u8; 32], token: [u8; 32]) -> Self {
        Self {
            addr,
            fingerprint,
            token,
            kind: None,
        }
    }

    /// Attach the link kind for a QR created after the IP path is up.
    #[must_use]
    pub fn with_kind(mut self, kind: Option<&str>) -> Self {
        self.kind = kind
            .map(str::trim)
            .filter(|kind| !kind.is_empty())
            .map(str::to_owned);
        self
    }

    /// Encode as `sparkdrop://pair?host=...&port=...&fp=...&token=...[&kind=...]`.
    #[must_use]
    pub fn to_uri(&self) -> String {
        let mut uri = format!(
            "sparkdrop://pair?host={}&port={}&fp={}&token={}",
            percent_encode(&self.addr.host),
            self.addr.port,
            hex_fingerprint(self.fingerprint),
            hex_fingerprint(self.token)
        );
        if let Some(kind) = &self.kind {
            uri.push_str("&kind=");
            uri.push_str(&percent_encode(kind));
        }
        uri
    }

    /// Parse a QR link. `ip` is accepted as an alias for `host`.
    pub fn parse(input: &str) -> Result<Self, PairingError> {
        let input = input.trim();
        let query = input
            .strip_prefix("sparkdrop://pair?")
            .or_else(|| input.strip_prefix("sparkdrop://pair/?"))
            .ok_or(PairingError::Scheme)?;

        let mut host: Option<String> = None;
        let mut port: Option<u16> = None;
        let mut fingerprint: Option<[u8; 32]> = None;
        let mut token: Option<[u8; 32]> = None;
        let mut kind: Option<String> = None;

        for item in query.split('&').filter(|item| !item.is_empty()) {
            let (key, value) = item.split_once('=').ok_or(PairingError::Malformed)?;
            let value = percent_decode(value)?;
            match key {
                "host" | "ip" => set_once(&mut host, value, "host")?,
                "kind" => {
                    let parsed = value.trim().to_ascii_lowercase();
                    if parsed.is_empty() || parsed.len() > 32 {
                        return Err(PairingError::Invalid("kind", value));
                    }
                    if kind.replace(parsed).is_some() {
                        return Err(PairingError::Duplicate("kind"));
                    }
                }
                "port" => {
                    let parsed = value
                        .parse::<u16>()
                        .map_err(|_| PairingError::Invalid("port", value.clone()))?;
                    if parsed == 0 {
                        return Err(PairingError::Invalid("port", value));
                    }
                    if port.replace(parsed).is_some() {
                        return Err(PairingError::Duplicate("port"));
                    }
                }
                "fp" | "fingerprint" => {
                    let parsed = parse_fingerprint(&value)
                        .map_err(|error| PairingError::Invalid("fp", error.to_string()))?;
                    if fingerprint.replace(parsed).is_some() {
                        return Err(PairingError::Duplicate("fp"));
                    }
                }
                "token" => {
                    let parsed = parse_hex_32(&value)?;
                    if token.replace(parsed).is_some() {
                        return Err(PairingError::Duplicate("token"));
                    }
                }
                // Forward-compatible fields (`name`, `v`, ...).
                _ => {}
            }
        }

        let host = host.ok_or(PairingError::Missing("host"))?;
        if host.is_empty() || host.len() > 255 || host.chars().any(char::is_control) {
            return Err(PairingError::Invalid("host", host));
        }
        let port = port.ok_or(PairingError::Missing("port"))?;
        let fingerprint = fingerprint.ok_or(PairingError::Missing("fp"))?;
        let token = token.ok_or(PairingError::Missing("token"))?;
        Ok(Self {
            addr: PeerAddr::new(host, port),
            fingerprint,
            token,
            kind,
        })
    }
}

/// Errors produced while parsing a QR link.
#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum PairingError {
    #[error("pairing link must start with sparkdrop://pair?")]
    Scheme,
    #[error("pairing link is malformed")]
    Malformed,
    #[error("pairing link is missing {0}")]
    Missing(&'static str),
    #[error("pairing link contains {0} twice")]
    Duplicate(&'static str),
    #[error("invalid {0}: {1}")]
    Invalid(&'static str, String),
    #[error("invalid address: {0}")]
    Address(#[from] AddrError),
}

fn set_once<T>(slot: &mut Option<T>, value: T, name: &'static str) -> Result<(), PairingError> {
    if slot.replace(value).is_some() {
        return Err(PairingError::Duplicate(name));
    }
    Ok(())
}

fn parse_hex_32(input: &str) -> Result<[u8; 32], PairingError> {
    let cleaned: String = input
        .chars()
        .filter(|character| !matches!(character, ':' | ' ' | '-' | '_'))
        .collect();
    if cleaned.len() != 64 {
        return Err(PairingError::Invalid(
            "token",
            format!("expected 64 hex characters, got {}", cleaned.len()),
        ));
    }
    let mut out = [0_u8; 32];
    for (index, byte) in out.iter_mut().enumerate() {
        let start = index * 2;
        *byte = u8::from_str_radix(&cleaned[start..start + 2], 16)
            .map_err(|_| PairingError::Invalid("token", "not hexadecimal".into()))?;
    }
    Ok(out)
}

fn percent_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for byte in input.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_' | b'~') {
            out.push(byte as char);
        } else {
            use fmt::Write as _;
            let _ = write!(out, "%{byte:02X}");
        }
    }
    out
}

fn percent_decode(input: &str) -> Result<String, PairingError> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' {
            if index + 2 >= bytes.len() {
                return Err(PairingError::Invalid(
                    "value",
                    "truncated percent escape".into(),
                ));
            }
            let high = hex_value(bytes[index + 1])?;
            let low = hex_value(bytes[index + 2])?;
            out.push(high * 16 + low);
            index += 3;
        } else {
            out.push(bytes[index]);
            index += 1;
        }
    }
    String::from_utf8(out).map_err(|_| PairingError::Invalid("value", "not valid UTF-8".into()))
}

fn hex_value(byte: u8) -> Result<u8, PairingError> {
    match byte {
        b'0'..=b'9' => Ok(byte - b'0'),
        b'a'..=b'f' => Ok(byte - b'a' + 10),
        b'A'..=b'F' => Ok(byte - b'A' + 10),
        _ => Err(PairingError::Invalid(
            "value",
            "invalid percent escape".into(),
        )),
    }
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut difference = 0_u8;
    for (left, right) in a.iter().zip(b) {
        difference |= left ^ right;
    }
    difference == 0
}

/// Pairing timeout used by the CLI when waiting for a peer.
pub const PAIR_TIMEOUT: Duration = Duration::from_secs(300);

/// Convenience wrapper that adds a timeout to [`pair_listen`].
pub async fn pair_listen_timeout(
    listener: TcpListener,
    identity: &Identity,
    options: PairServerOptions,
) -> Result<PairedPeer, NetError> {
    tokio::time::timeout(PAIR_TIMEOUT, pair_listen(listener, identity, options))
        .await
        .map_err(|_| NetError::Peer {
            code: ErrorCode::TIMEOUT,
            message: "timed out waiting for a pairing peer".to_owned(),
        })?
}

/// Convenience wrapper that adds a timeout to [`pair_connect`].
pub async fn pair_connect_timeout(
    addr: &PeerAddr,
    identity: &Identity,
    options: PairClientOptions,
) -> Result<PairedPeer, NetError> {
    tokio::time::timeout(PAIR_TIMEOUT, pair_connect(addr, identity, options))
        .await
        .map_err(|_| NetError::Peer {
            code: ErrorCode::TIMEOUT,
            message: "pairing timed out".to_owned(),
        })?
}

/// Timestamp helper used by callers that store paired devices.
#[must_use]
pub fn pairing_now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |duration| duration.as_secs().min(i64::MAX as u64) as i64)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sas_is_symmetric_and_six_digits() {
        let a = [1_u8; 32];
        let b = [2_u8; 32];
        assert_eq!(sas_code(a, b), sas_code(b, a));
        assert!(sas_code(a, b) < 1_000_000);
        assert!(sas_code(a, b) != sas_code(a, [3_u8; 32]));
        assert_eq!(format_sas(123_456), "123 456");
        assert_eq!(format_sas(42), "000 042");
    }

    #[test]
    fn pin_is_stable_and_six_digits() {
        let token = [7_u8; 32];
        let pin = pin_from_token(&token);
        assert_eq!(pin.len(), 6);
        assert!(pin.bytes().all(|byte| byte.is_ascii_digit()));
        assert_eq!(pin, pin_from_token(&token));
        assert_ne!(pin, pin_from_token(&[8_u8; 32]));
    }

    #[test]
    fn ticket_roundtrips_including_ipv6() {
        let ticket = PairingTicket::new(PeerAddr::new("fe80::1", 47_200), [0xAB; 32], [0xCD; 32]);
        let uri = ticket.to_uri();
        assert!(uri.starts_with("sparkdrop://pair?"));
        assert!(!uri.contains("fe80::1"), "host must be percent-encoded");
        assert_eq!(PairingTicket::parse(&uri).expect("parse"), ticket);
    }

    #[test]
    fn ticket_carries_the_link_kind_additively() {
        let ticket = PairingTicket::new(
            PeerAddr::new("192.168.49.1", 47_200),
            [0xAB; 32],
            [0xCD; 32],
        )
        .with_kind(Some("wifi_direct"));
        let uri = ticket.to_uri();
        assert!(uri.contains("kind=wifi_direct"));
        let parsed = PairingTicket::parse(&uri).expect("parse");
        assert_eq!(parsed.kind.as_deref(), Some("wifi_direct"));
        // An old QR without `kind` still parses and has no label.
        let legacy =
            PairingTicket::parse(&uri.replace("&kind=wifi_direct", "")).expect("legacy parse");
        assert!(legacy.kind.is_none());
    }

    #[test]
    fn ticket_accepts_ip_alias_and_ignores_unknown_fields() {
        let fp = "ab".repeat(32);
        let token = "cd".repeat(32);
        let uri = format!(
            "sparkdrop://pair?v=1&ip=192.168.1.2&port=47200&fp={fp}&token={token}&name=laptop"
        );
        let ticket = PairingTicket::parse(&uri).expect("parse");
        assert_eq!(ticket.addr.host, "192.168.1.2");
        assert_eq!(ticket.addr.port, 47_200);
        assert_eq!(ticket.fingerprint, [0xAB; 32]);
        assert_eq!(ticket.token, [0xCD; 32]);
    }

    #[test]
    fn ticket_rejects_bad_links() {
        assert_eq!(PairingTicket::parse("http://x"), Err(PairingError::Scheme));
        assert_eq!(
            PairingTicket::parse("sparkdrop://pair?host=a&port=0&fp=").unwrap_err(),
            PairingError::Invalid("port", "0".into())
        );
        assert!(matches!(
            PairingTicket::parse("sparkdrop://pair?host=a&host=b&port=1&fp=x&token=y"),
            Err(PairingError::Duplicate("host"))
        ));
        assert!(PairingTicket::parse("sparkdrop://pair?host=a&port=1").is_err());
        assert!(PairingTicket::parse("sparkdrop://pair?host=a&port=1&fp=zz&token=00").is_err());
    }

    #[test]
    fn percent_decoding_is_checked() {
        assert_eq!(percent_decode("a%20b").expect("decode"), "a b");
        assert!(percent_decode("%2").is_err());
        assert!(percent_decode("%zz").is_err());
    }

    #[test]
    fn constant_time_equality() {
        assert!(constant_time_eq(b"123456", b"123456"));
        assert!(!constant_time_eq(b"123456", b"123457"));
        assert!(!constant_time_eq(b"123456", b"12345"));
    }

    #[test]
    fn random_secret_has_a_valid_pin() {
        let (token, pin) = random_pairing_secret().expect("secret");
        assert_eq!(pin, pin_from_token(&token));
        assert_eq!(pin.len(), 6);
    }

    #[test]
    fn protocol_version_is_v6() {
        assert_eq!(sparkdrop_proto::PROTOCOL_VERSION, 6);
        assert_ne!(
            sparkdrop_proto::CAPABILITIES & sparkdrop_proto::control::CAP_PAIRING,
            0
        );
        assert_ne!(
            sparkdrop_proto::CAPABILITIES & sparkdrop_proto::control::CAP_CHAT,
            0
        );
    }
}
