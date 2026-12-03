//! Device identity and mutual-TLS configuration.
//!
//! Every node owns a self-signed certificate. Trust is established by pinning
//! the SHA-256 fingerprint of the peer certificate, not by a certificate
//! authority. M1 keeps the identity in a file next to the application data;
//! M5 moves the private key into the platform key store and adds SAS pairing.

use std::{
    fmt, fs,
    path::{Path, PathBuf},
    sync::Arc,
};

use rcgen::CertifiedKey;
use rustls::{
    ClientConfig, DigitallySignedStruct, DistinguishedName, Error as RustlsError, ServerConfig,
    SignatureScheme,
    client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier},
    crypto::{
        CryptoProvider, ring::default_provider, verify_tls12_signature, verify_tls13_signature,
    },
    pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, UnixTime},
    server::danger::{ClientCertVerified, ClientCertVerifier},
};
use sha2::{Digest, Sha256};

use crate::NetError;

/// DNS name embedded in every generated certificate. The pinning verifier
/// ignores it, but rustls still needs a syntactically valid server name.
pub const SERVER_NAME: &str = "sparkdrop.local";

const IDENTITY_MAGIC: &[u8; 4] = b"MGID";
const IDENTITY_VERSION: u8 = 1;

/// A device certificate and its PKCS#8 private key.
#[derive(Clone)]
pub struct Identity {
    cert_der: Vec<u8>,
    key_pkcs8: Vec<u8>,
}

impl fmt::Debug for Identity {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Identity")
            .field("fingerprint", &hex_fingerprint(self.fingerprint()))
            .finish_non_exhaustive()
    }
}

impl Identity {
    /// Generate a fresh self-signed identity.
    pub fn generate() -> Result<Self, NetError> {
        let CertifiedKey { cert, key_pair } =
            rcgen::generate_simple_self_signed(vec![SERVER_NAME.to_owned()])
                .map_err(|error| NetError::Certificate(error.to_string()))?;
        Ok(Self {
            cert_der: cert.der().to_vec(),
            key_pkcs8: key_pair.serialize_der(),
        })
    }

    /// Load an identity from `path`, creating and persisting one on first run.
    ///
    /// A zero-length file is treated as an interrupted first-run write and is
    /// replaced. Any other corrupt file is rejected so a damaged or replaced
    /// identity is never silently trusted.
    pub fn load_or_create(path: &Path) -> Result<Self, NetError> {
        if path.exists() {
            let bytes = fs::read(path).map_err(NetError::Io)?;
            if bytes.is_empty() {
                let identity = Self::generate()?;
                identity.save(path)?;
                return Ok(identity);
            }
            return Self::from_bytes(&bytes);
        }
        let identity = Self::generate()?;
        identity.save(path)?;
        Ok(identity)
    }

    /// Persist the identity. The file contains a private key: on Unix it is
    /// created with `0600`; on Windows it inherits the user profile ACL.
    pub fn save(&self, path: &Path) -> Result<(), NetError> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(NetError::Io)?;
        }
        let bytes = self.to_bytes();
        let temp = temp_path(path);
        fs::write(&temp, &bytes).map_err(NetError::Io)?;
        restrict_permissions(&temp)?;
        if path.exists() {
            fs::remove_file(path).map_err(NetError::Io)?;
        }
        fs::rename(&temp, path).map_err(NetError::Io)?;
        Ok(())
    }

    /// SHA-256 of the DER certificate.
    #[must_use]
    pub fn fingerprint(&self) -> [u8; 32] {
        fingerprint(&self.cert_der)
    }

    /// First 16 bytes of the fingerprint (`device_id` in `docs/protocol.md`).
    #[must_use]
    pub fn device_id(&self) -> [u8; 16] {
        let fingerprint = self.fingerprint();
        let mut id = [0_u8; 16];
        id.copy_from_slice(&fingerprint[..16]);
        id
    }

    /// TLS server configuration that requires a client certificate and pins
    /// the client fingerprint when `expected_client` is set.
    pub fn server_config(
        &self,
        expected_client: Option<[u8; 32]>,
    ) -> Result<Arc<ServerConfig>, NetError> {
        let provider = Arc::new(default_provider());
        let verifier = Arc::new(PinnedClientVerifier {
            expected: expected_client,
            provider: Arc::clone(&provider),
        });
        let config = ServerConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS13])
            .map_err(NetError::Tls)?
            .with_client_cert_verifier(verifier)
            .with_single_cert(vec![self.certificate()], self.private_key())
            .map_err(NetError::Tls)?;
        Ok(Arc::new(config))
    }

    /// TLS client configuration that presents our certificate and pins the
    /// server fingerprint when `expected_server` is set.
    pub fn client_config(
        &self,
        expected_server: Option<[u8; 32]>,
    ) -> Result<Arc<ClientConfig>, NetError> {
        let provider = Arc::new(default_provider());
        let verifier = Arc::new(PinnedServerVerifier {
            expected: expected_server,
            provider: Arc::clone(&provider),
        });
        let config = ClientConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS13])
            .map_err(NetError::Tls)?
            .dangerous()
            .with_custom_certificate_verifier(verifier)
            .with_client_auth_cert(vec![self.certificate()], self.private_key())
            .map_err(NetError::Tls)?;
        Ok(Arc::new(config))
    }

    fn certificate(&self) -> CertificateDer<'static> {
        CertificateDer::from(self.cert_der.clone())
    }

    fn private_key(&self) -> PrivateKeyDer<'static> {
        PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(self.key_pkcs8.clone()))
    }

    fn to_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(5 + 4 + self.cert_der.len() + self.key_pkcs8.len());
        out.extend_from_slice(IDENTITY_MAGIC);
        out.push(IDENTITY_VERSION);
        out.extend_from_slice(&(self.cert_der.len() as u32).to_le_bytes());
        out.extend_from_slice(&self.cert_der);
        out.extend_from_slice(&self.key_pkcs8);
        out
    }

    fn from_bytes(bytes: &[u8]) -> Result<Self, NetError> {
        if bytes.len() < 9 || &bytes[..4] != IDENTITY_MAGIC {
            return Err(NetError::Identity("missing MGID header".into()));
        }
        if bytes[4] != IDENTITY_VERSION {
            return Err(NetError::Identity(format!(
                "unsupported identity version {}",
                bytes[4]
            )));
        }
        let cert_len = u32::from_le_bytes([bytes[5], bytes[6], bytes[7], bytes[8]]) as usize;
        let cert_start: usize = 9;
        let cert_end = cert_start
            .checked_add(cert_len)
            .filter(|end| *end <= bytes.len())
            .ok_or_else(|| NetError::Identity("certificate length out of range".into()))?;
        if cert_end == bytes.len() {
            return Err(NetError::Identity("missing private key".into()));
        }
        Ok(Self {
            cert_der: bytes[cert_start..cert_end].to_vec(),
            key_pkcs8: bytes[cert_end..].to_vec(),
        })
    }
}

/// SHA-256 fingerprint of a DER certificate.
#[must_use]
pub fn fingerprint(cert_der: &[u8]) -> [u8; 32] {
    Sha256::digest(cert_der).into()
}

/// Lower-case hex fingerprint, e.g. for QR payloads and logs.
#[must_use]
pub fn hex_fingerprint(fingerprint: [u8; 32]) -> String {
    let mut out = String::with_capacity(64);
    for byte in fingerprint {
        use fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

/// Parse a fingerprint printed by [`hex_fingerprint`]. Colons, spaces and
/// upper-case hex are accepted.
pub fn parse_fingerprint(input: &str) -> Result<[u8; 32], NetError> {
    let cleaned: String = input
        .chars()
        .filter(|character| !matches!(character, ':' | ' ' | '-' | '_'))
        .collect();
    if cleaned.len() != 64 {
        return Err(NetError::InvalidFingerprint(format!(
            "expected 64 hex characters, got {}",
            cleaned.len()
        )));
    }
    if !cleaned.is_ascii() {
        return Err(NetError::InvalidFingerprint("not hexadecimal".into()));
    }
    let mut out = [0_u8; 32];
    for (index, byte) in out.iter_mut().enumerate() {
        let start = index * 2;
        *byte = u8::from_str_radix(&cleaned[start..start + 2], 16)
            .map_err(|_| NetError::InvalidFingerprint("not hexadecimal".into()))?;
    }
    Ok(out)
}

fn temp_path(path: &Path) -> PathBuf {
    let mut name = path.as_os_str().to_os_string();
    name.push(".tmp");
    PathBuf::from(name)
}

#[cfg(unix)]
fn restrict_permissions(path: &Path) -> Result<(), NetError> {
    use std::os::unix::fs::PermissionsExt;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600)).map_err(NetError::Io)
}

#[cfg(not(unix))]
fn restrict_permissions(_path: &Path) -> Result<(), NetError> {
    Ok(())
}

/// Accept any well-formed client certificate, then enforce the pin.
#[derive(Debug)]
struct PinnedClientVerifier {
    expected: Option<[u8; 32]>,
    provider: Arc<CryptoProvider>,
}

impl ClientCertVerifier for PinnedClientVerifier {
    fn offer_client_auth(&self) -> bool {
        true
    }

    fn client_auth_mandatory(&self) -> bool {
        true
    }

    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }

    fn verify_client_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: UnixTime,
    ) -> Result<ClientCertVerified, RustlsError> {
        check_pin(self.expected, end_entity.as_ref())?;
        Ok(ClientCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, RustlsError> {
        verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, RustlsError> {
        verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

/// Accept any well-formed server certificate, then enforce the pin.
#[derive(Debug)]
struct PinnedServerVerifier {
    expected: Option<[u8; 32]>,
    provider: Arc<CryptoProvider>,
}

impl ServerCertVerifier for PinnedServerVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &rustls::pki_types::ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, RustlsError> {
        check_pin(self.expected, end_entity.as_ref())?;
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, RustlsError> {
        verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, RustlsError> {
        verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

fn check_pin(expected: Option<[u8; 32]>, cert_der: &[u8]) -> Result<(), RustlsError> {
    if let Some(expected) = expected {
        let actual = fingerprint(cert_der);
        if actual != expected {
            return Err(RustlsError::General(format!(
                "certificate fingerprint mismatch: expected {}, got {}",
                hex_fingerprint(expected),
                hex_fingerprint(actual)
            )));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_identity_roundtrips() {
        let identity = Identity::generate().expect("identity");
        let bytes = identity.to_bytes();
        let restored = Identity::from_bytes(&bytes).expect("restore");
        assert_eq!(identity.fingerprint(), restored.fingerprint());
    }

    #[test]
    fn fingerprint_hex_roundtrips() {
        let identity = Identity::generate().expect("identity");
        let hex = hex_fingerprint(identity.fingerprint());
        assert_eq!(
            parse_fingerprint(&hex).expect("parse"),
            identity.fingerprint()
        );
        assert_eq!(
            parse_fingerprint(&hex.to_ascii_uppercase()).expect("upper"),
            identity.fingerprint()
        );
    }

    #[test]
    fn bad_fingerprints_are_rejected() {
        assert!(parse_fingerprint("abcd").is_err());
        assert!(parse_fingerprint(&"zz".repeat(32)).is_err());
        assert!(parse_fingerprint(&"𐀀".repeat(64)).is_err());
    }

    #[test]
    fn corrupt_identity_is_rejected() {
        assert!(Identity::from_bytes(b"nope").is_err());
    }

    #[test]
    fn identity_persists_to_disk() {
        let dir = tempfile::tempdir().expect("temp");
        let path = dir.path().join("identity.bin");
        let identity = Identity::load_or_create(&path).expect("create");
        let loaded = Identity::load_or_create(&path).expect("load");
        assert_eq!(identity.fingerprint(), loaded.fingerprint());
    }

    #[test]
    fn empty_identity_is_recreated() {
        let dir = tempfile::tempdir().expect("temp");
        let path = dir.path().join("identity.bin");
        fs::write(&path, b"").expect("empty");
        let identity = Identity::load_or_create(&path).expect("recreate");
        assert!(!identity.fingerprint().iter().all(|byte| *byte == 0));
        let loaded = Identity::load_or_create(&path).expect("load");
        assert_eq!(identity.fingerprint(), loaded.fingerprint());
    }
}
