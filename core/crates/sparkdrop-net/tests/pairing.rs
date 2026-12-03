//! Pairing handshake tests over loopback mutual TLS.

use std::{sync::Arc, time::Duration};

use sparkdrop_net::{
    Identity, NetError, PairClientOptions, PairServerOptions, PairTrust, PairingTicket, PeerAddr,
    pair_connect, pair_listen, random_pairing_secret,
};
use sparkdrop_proto::ErrorCode;
use tokio::{net::TcpListener, time::timeout};

const LIMIT: Duration = Duration::from_secs(10);

fn listener() -> (TcpListener, PeerAddr) {
    let std_listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
    std_listener.set_nonblocking(true).expect("nonblocking");
    let addr = std_listener.local_addr().expect("local addr");
    let listener = TcpListener::from_std(std_listener).expect("tokio listener");
    (listener, PeerAddr::new("127.0.0.1", addr.port()))
}

#[tokio::test]
async fn pairs_two_identities_with_a_pin() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, pin) = random_pairing_secret().expect("secret");

    let sender_id = sender.device_id();
    let sender_fp = sender.fingerprint();
    let mut server_options = PairServerOptions::new("receiver", token);
    server_options.trust = Arc::new(move |id, fp| {
        if id == sender_id && fp == sender_fp {
            PairTrust::Known
        } else {
            PairTrust::New
        }
    });

    let receiver_id = receiver.device_id();
    let receiver_fp = receiver.fingerprint();
    let mut client_options = PairClientOptions::new("sender");
    client_options.pin = Some(pin);
    client_options.expected_fingerprint = Some(receiver.fingerprint());
    client_options.trust = Arc::new(move |id, fp| {
        if id == receiver_id && fp == receiver_fp {
            PairTrust::Known
        } else {
            PairTrust::New
        }
    });

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options)
        .await
        .expect("client pairing");
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join")
        .expect("server pairing");

    assert_eq!(client.sas, server.sas);
    assert_eq!(client.fingerprint, receiver_fp);
    assert_eq!(server.fingerprint, sender.fingerprint());
    assert_eq!(client.device_id, receiver_id);
    assert_eq!(server.device_id, sender.device_id());
    assert_eq!(client.name, "receiver");
    assert_eq!(server.name, "sender");
    assert_eq!(client.trust, PairTrust::Known);
    assert_eq!(server.trust, PairTrust::Known);
}

#[tokio::test]
async fn a_qr_token_is_enough_without_typing_the_pin() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, _pin) = random_pairing_secret().expect("secret");

    let server_options = PairServerOptions::new("receiver", token);
    let mut client_options = PairClientOptions::new("sender");
    client_options.token = Some(token);
    client_options.expected_fingerprint = Some(receiver.fingerprint());

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options)
        .await
        .expect("client pairing");
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join")
        .expect("server pairing");
    assert_eq!(client.sas, server.sas);
}

#[tokio::test]
async fn a_wrong_pin_is_rejected_by_both_sides() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, pin) = random_pairing_secret().expect("secret");
    let wrong = if pin == "000000" { "000001" } else { "000000" };

    let server_options = PairServerOptions::new("receiver", token);
    let mut client_options = PairClientOptions::new("sender");
    client_options.pin = Some(wrong.to_owned());
    client_options.expected_fingerprint = Some(receiver.fingerprint());

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options).await;
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join");

    assert!(matches!(
        client,
        Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            ..
        })
    ));
    assert!(matches!(
        server,
        Err(NetError::Rejected {
            code: ErrorCode::AUTH_FAILED,
            ..
        })
    ));
}

#[tokio::test]
async fn a_changed_fingerprint_is_blocked_before_the_pin() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, pin) = random_pairing_secret().expect("secret");

    let mut server_options = PairServerOptions::new("receiver", token);
    server_options.trust = Arc::new(|_, _| PairTrust::Changed { stored: [0x55; 32] });

    let mut client_options = PairClientOptions::new("sender");
    client_options.pin = Some(pin);
    client_options.expected_fingerprint = Some(receiver.fingerprint());

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options).await;
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join");

    assert!(matches!(
        client,
        Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            ..
        })
    ));
    assert!(matches!(
        server,
        Err(NetError::Peer {
            code: ErrorCode::AUTH_FAILED,
            ..
        })
    ));
}

#[tokio::test]
async fn known_devices_skip_the_sas_prompt() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, pin) = random_pairing_secret().expect("secret");

    let mut server_options = PairServerOptions::new("receiver", token);
    server_options.trust = Arc::new(|_, _| PairTrust::Known);
    server_options.confirm = Arc::new(|_| false);

    let mut client_options = PairClientOptions::new("sender");
    client_options.pin = Some(pin);
    client_options.expected_fingerprint = Some(receiver.fingerprint());
    client_options.trust = Arc::new(|_, _| PairTrust::Known);
    client_options.confirm = Arc::new(|_| false);

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options)
        .await
        .expect("client pairing");
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join")
        .expect("server pairing");
    assert_eq!(client.sas, server.sas);
}

#[tokio::test]
async fn a_mismatched_certificate_pin_fails_the_tls_handshake() {
    let (listener, addr) = listener();
    let receiver = Identity::generate().expect("receiver identity");
    let sender = Identity::generate().expect("sender identity");
    let (token, pin) = random_pairing_secret().expect("secret");

    let server_options = PairServerOptions::new("receiver", token);
    let mut client_options = PairClientOptions::new("sender");
    client_options.pin = Some(pin);
    client_options.expected_fingerprint = Some([0x99; 32]);

    let server =
        tokio::spawn(async move { pair_listen(listener, &receiver, server_options).await });
    let client = pair_connect(&addr, &sender, client_options).await;
    let server = timeout(LIMIT, server)
        .await
        .expect("server timeout")
        .expect("server join");
    assert!(matches!(client, Err(NetError::Tls(_))));
    assert!(server.is_err());
}

#[test]
fn ticket_uri_can_be_shared_as_text() {
    let ticket = PairingTicket::new(PeerAddr::new("192.168.1.20", 47_200), [1; 32], [2; 32]);
    let text = ticket.to_uri();
    assert_eq!(PairingTicket::parse(&text).expect("parse"), ticket);
}
