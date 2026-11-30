//! End-to-end checks: mutual TLS, fingerprint pinning, multi-stream transfer,
//! chunk integrity and the on-disk result.

use std::time::Duration;

use meshgate_net::{Identity, PeerAddr, ReceiveOptions, SendOptions, receive_once, send_file};
use tokio::net::TcpListener;

fn payload(len: usize) -> Vec<u8> {
    (0..len).map(|index| (index % 251) as u8).collect()
}

async fn listener() -> (TcpListener, PeerAddr) {
    let listener = TcpListener::bind(("127.0.0.1", 0))
        .await
        .expect("bind loopback");
    let port = listener.local_addr().expect("local addr").port();
    (listener, PeerAddr::new("127.0.0.1", port))
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn transfers_one_file_over_mutual_tls() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("payload.bin");
    let out_dir = dir.path().join("received");
    let data = payload(3 * 1024 * 1024 + 17);
    std::fs::write(&source, &data).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let sender_fp = sender.fingerprint();
    let receiver_fp = receiver.fingerprint();

    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.expected_fingerprint = Some(sender_fp);
            receive_once(listener, &receiver, options).await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.chunk_size = Some(64 * 1024);
    options.streams = Some(4);
    let sent = tokio::time::timeout(
        Duration::from_secs(30),
        send_file(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");

    let received = tokio::time::timeout(Duration::from_secs(30), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");

    assert_eq!(sent.bytes, data.len() as u64);
    assert_eq!(sent.streams, 4);
    assert_eq!(received.bytes, data.len() as u64);
    assert_eq!(sent.digest, received.digest);
    assert_eq!(sent.peer_fingerprint, receiver_fp);
    assert_eq!(received.peer_fingerprint, sender_fp);
    assert_eq!(std::fs::read(&received.path).expect("read file"), data);
    assert!(received.path.starts_with(&out_dir));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn transfers_an_empty_file() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("empty.bin");
    std::fs::write(&source, b"").expect("write source");
    let out_dir = dir.path().join("received");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let sent = send_file(&addr, &source, &sender, SendOptions::new("sender"))
        .await
        .expect("send");
    let received = server.await.expect("join").expect("receive");

    assert_eq!(sent.bytes, 0);
    assert_eq!(sent.streams, 0);
    assert_eq!(received.bytes, 0);
    assert_eq!(std::fs::read(&received.path).expect("read file"), b"");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn rejects_a_wrong_server_fingerprint() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("payload.bin");
    std::fs::write(&source, payload(1024)).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = dir.path().join("received");
        async move {
            receive_once(
                listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some([0x11; 32]);
    let result = tokio::time::timeout(
        Duration::from_secs(10),
        send_file(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out");

    assert!(result.is_err(), "handshake must fail on a wrong pin");
    assert!(server.await.expect("join").is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn rejects_offers_above_the_size_limit() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("large.bin");
    std::fs::write(&source, payload(2048)).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = dir.path().join("received");
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.max_bytes = 1024;
            receive_once(listener, &receiver, options).await
        }
    });

    let result = send_file(&addr, &source, &sender, SendOptions::new("sender")).await;
    assert!(matches!(
        result,
        Err(meshgate_net::NetError::Rejected {
            code: meshgate_proto::ErrorCode::LIMIT_EXCEEDED,
            ..
        })
    ));
    assert!(server.await.expect("join").is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn refuses_to_overwrite_without_the_flag() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("keep.txt");
    std::fs::write(&source, b"new").expect("write source");
    let out_dir = dir.path().join("received");
    std::fs::create_dir_all(&out_dir).expect("create out");
    std::fs::write(out_dir.join("keep.txt"), b"old").expect("write existing");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let result = send_file(&addr, &source, &sender, SendOptions::new("sender")).await;
    assert!(matches!(
        result,
        Err(meshgate_net::NetError::Rejected { .. })
    ));
    assert!(server.await.expect("join").is_err());
    assert_eq!(
        std::fs::read(out_dir.join("keep.txt")).expect("read existing"),
        b"old"
    );
}
