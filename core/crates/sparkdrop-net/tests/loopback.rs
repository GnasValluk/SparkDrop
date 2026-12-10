//! End-to-end checks: mutual TLS, fingerprint pinning, directory manifests,
//! batching, conflict policy, mtime and chunk integrity.

use std::{
    path::Path,
    sync::{Arc, Mutex},
    time::{Duration, SystemTime},
};

use sparkdrop_net::{
    DiscoverySource, FileStatus, Identity, LinkKind, PeerAddr, ReceiveOptions, RouteCandidate,
    SendOptions, SessionCommand, probe_throughput, receive_once, send_file, send_path,
};
use sparkdrop_proto::ConflictPolicy;
use tokio::{net::TcpListener, sync::mpsc};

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

/// A port that was just released, so a connect is refused immediately.
fn closed_loopback_port() -> u16 {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
    listener.local_addr().expect("local addr").port()
}

fn set_mtime(path: &Path, seconds: u64) {
    let file = std::fs::OpenOptions::new()
        .write(true)
        .open(path)
        .expect("open for mtime");
    file.set_times(
        std::fs::FileTimes::new()
            .set_modified(SystemTime::UNIX_EPOCH + Duration::from_secs(seconds)),
    )
    .expect("set mtime");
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
            receive_once(&listener, &receiver, options).await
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
    assert_eq!(sent.files, 1);
    assert_eq!(sent.streams, 4);
    assert_eq!(received.bytes, data.len() as u64);
    assert_eq!(sent.digest, received.digest);
    assert_eq!(sent.peer_fingerprint, receiver_fp);
    assert_eq!(received.peer_fingerprint, sender_fp);
    assert_eq!(
        std::fs::read(received.path.join("payload.bin")).expect("read file"),
        data
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn control_connection_fails_over_to_the_next_route() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("failover.bin");
    let out_dir = dir.path().join("received");
    let data = payload(512 * 1024 + 9);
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
            receive_once(&listener, &receiver, options).await
        }
    });

    let local_ip = "127.0.0.1".parse().expect("ip");
    let dead = PeerAddr::new("127.0.0.1", closed_loopback_port());
    // The `addr` argument points nowhere on purpose: with routes present, the
    // data connections must follow the route that won the control connection.
    let unused_addr = PeerAddr::new("127.0.0.1", closed_loopback_port());
    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.chunk_size = Some(64 * 1024);
    options.routes = vec![
        RouteCandidate::new(dead, local_ip, LinkKind::WifiLan, DiscoverySource::MANUAL),
        RouteCandidate::new(
            addr.clone(),
            local_ip,
            LinkKind::Ethernet,
            DiscoverySource::MANUAL,
        ),
    ];
    let trace = Arc::new(Mutex::new(None));
    options.route_trace = Some(Arc::clone(&trace));

    let sent = tokio::time::timeout(
        Duration::from_secs(30),
        send_file(&unused_addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("the second route should succeed");

    let received = tokio::time::timeout(Duration::from_secs(30), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");

    assert_eq!(sent.bytes, data.len() as u64);
    assert_eq!(sent.digest, received.digest);
    assert_eq!(
        trace
            .lock()
            .expect("trace")
            .as_ref()
            .map(|route| route.kind),
        Some(LinkKind::Ethernet),
        "the trace must name the route that actually carried the session"
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn transfers_a_medium_file_with_bounded_chunks() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("medium.bin");
    let out_dir = dir.path().join("received");
    let data = payload(10 * 1024 * 1024 + 5);
    std::fs::write(&source, &data).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let sender_fp = sender.fingerprint();
    let receiver_fp = receiver.fingerprint();

    let (listener, addr) = listener().await;
    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                &listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.streams = Some(2);
    let sent = tokio::time::timeout(
        Duration::from_secs(60),
        send_file(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");
    let received = server.await.expect("join").expect("receive");

    assert_eq!(sent.digest, received.digest);
    assert_eq!(
        std::fs::read(received.path.join("medium.bin")).expect("read file"),
        data
    );
    assert_eq!(received.peer_fingerprint, sender_fp);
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
                &listener,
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
    assert_eq!(sent.files, 1);
    assert_eq!(received.bytes, 0);
    assert_eq!(received.files, 1);
    assert_eq!(
        std::fs::read(received.path.join("empty.bin")).expect("read file"),
        b""
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn transfers_a_directory_tree_with_mtime() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("tree");
    std::fs::create_dir_all(source.join("nested")).expect("create tree");
    std::fs::create_dir_all(source.join("empty-dir")).expect("create empty dir");
    let root_file = source.join("alpha.txt");
    std::fs::write(&root_file, b"alpha").expect("write alpha");
    set_mtime(&root_file, 1_600_000_000);
    std::fs::write(source.join("empty.bin"), b"").expect("write empty");
    std::fs::write(source.join("nested").join("large.bin"), payload(300 * 1024))
        .expect("write large");
    for index in 0..8 {
        std::fs::write(
            source.join("nested").join(format!("small-{index}.bin")),
            payload(1024 + index),
        )
        .expect("write small");
    }
    let out_dir = dir.path().join("received");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                &listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.streams = Some(2);
    let sent = send_path(&addr, &source, &sender, options)
        .await
        .expect("send");
    let received = server.await.expect("join").expect("receive");

    let root = received.path.join("tree");
    assert_eq!(sent.files, 11);
    assert_eq!(received.files, 11);
    assert_eq!(sent.digest, received.digest);
    assert_eq!(
        std::fs::read(root.join("alpha.txt")).expect("read"),
        b"alpha"
    );
    assert_eq!(
        std::fs::read(root.join("nested").join("large.bin")).expect("read"),
        payload(300 * 1024)
    );
    assert_eq!(
        std::fs::read(root.join("nested").join("small-3.bin")).expect("read"),
        payload(1024 + 3)
    );
    assert!(root.join("empty-dir").is_dir());
    let modified = std::fs::metadata(root.join("alpha.txt"))
        .expect("metadata")
        .modified()
        .expect("mtime")
        .duration_since(SystemTime::UNIX_EPOCH)
        .expect("after epoch");
    assert_eq!(modified.as_secs(), 1_600_000_000);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn pages_a_manifest_with_many_files() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("many");
    std::fs::create_dir_all(&source).expect("create tree");
    for index in 0..300 {
        std::fs::write(
            source.join(format!("file-{index:04}.bin")),
            payload(512 + index),
        )
        .expect("write file");
    }
    let out_dir = dir.path().join("received");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                &listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.streams = Some(3);
    let sent = send_path(&addr, &source, &sender, options)
        .await
        .expect("send");
    let received = server.await.expect("join").expect("receive");

    assert_eq!(sent.files, 300);
    assert_eq!(received.files, 300);
    assert_eq!(sent.digest, received.digest);
    for index in [0_usize, 17, 299] {
        assert_eq!(
            std::fs::read(
                received
                    .path
                    .join("many")
                    .join(format!("file-{index:04}.bin"))
            )
            .expect("read file"),
            payload(512 + index)
        );
    }
}

async fn run_conflict_case(conflict: ConflictPolicy) -> (u64, u64, Vec<u8>, Option<Vec<u8>>) {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("keep.txt");
    std::fs::write(&source, b"new").expect("write source");
    let out_dir = dir.path().join("received");
    std::fs::create_dir_all(&out_dir).expect("create out");
    std::fs::write(out_dir.join("keep.txt"), b"old").expect("write existing");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.conflict = conflict;
            receive_once(&listener, &receiver, options).await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    let sent = send_file(&addr, &source, &sender, options)
        .await
        .expect("send");
    let received = server.await.expect("join").expect("receive");

    let original = std::fs::read(received.path.join("keep.txt")).expect("read original");
    let renamed = std::fs::read(received.path.join("keep (1).txt")).ok();
    (sent.bytes, sent.skipped_bytes, original, renamed)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn renames_existing_files_by_default() {
    let (bytes, skipped, original, renamed) = run_conflict_case(ConflictPolicy::Rename).await;
    assert_eq!(bytes, 3);
    assert_eq!(skipped, 0);
    assert_eq!(original, b"old");
    assert_eq!(renamed.expect("renamed copy"), b"new");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn overwrites_existing_files_on_request() {
    let (bytes, skipped, original, renamed) = run_conflict_case(ConflictPolicy::Overwrite).await;
    assert_eq!(bytes, 3);
    assert_eq!(skipped, 0);
    assert_eq!(original, b"new");
    assert!(renamed.is_none());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn skips_existing_files_on_request() {
    let (bytes, skipped, original, renamed) = run_conflict_case(ConflictPolicy::Skip).await;
    assert_eq!(bytes, 0);
    assert_eq!(skipped, 3);
    assert_eq!(original, b"old");
    assert!(renamed.is_none());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn rejects_manifests_above_the_item_limit() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("many");
    std::fs::create_dir_all(&source).expect("create tree");
    for index in 0..12 {
        std::fs::write(source.join(format!("file-{index}.bin")), payload(64)).expect("write file");
    }

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener().await;

    let server = tokio::spawn({
        let out_dir = dir.path().join("received");
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.max_items = 5;
            receive_once(&listener, &receiver, options).await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    let result = tokio::time::timeout(
        Duration::from_secs(10),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out");
    assert!(result.is_err(), "manifest above max_items must be rejected");
    assert!(server.await.expect("join").is_err());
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
                &listener,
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
            receive_once(&listener, &receiver, options).await
        }
    });

    let result = send_file(&addr, &source, &sender, SendOptions::new("sender")).await;
    assert!(matches!(
        result,
        Err(sparkdrop_net::NetError::Rejected {
            code: sparkdrop_proto::ErrorCode::LIMIT_EXCEEDED,
            ..
        })
    ));
    assert!(server.await.expect("join").is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn resumes_after_a_data_connection_drop() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("resume.bin");
    let out_dir = dir.path().join("received");
    let data = payload(8 * 1024 * 1024 + 123);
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
            receive_once(&listener, &receiver, options).await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.chunk_size = Some(64 * 1024);
    options.streams = Some(2);
    options.drop_at_bytes = Some(vec![4 * 64 * 1024]);
    let sent = tokio::time::timeout(
        Duration::from_secs(60),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");

    let received = tokio::time::timeout(Duration::from_secs(60), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");

    assert!(sent.reconnects >= 1, "the sender never reconnected");
    assert_eq!(sent.digest, received.digest);
    assert_eq!(received.bytes, data.len() as u64);
    assert_eq!(
        std::fs::read(received.path.join("resume.bin")).expect("read file"),
        data
    );
    // Only the chunks that were in flight when the connection died may be sent
    // again, never a whole restart of the file.
    let in_flight = 4 * 64 * 1024;
    assert!(
        sent.wire_bytes <= data.len() as u64 + in_flight,
        "resume resent {} wire bytes for {} logical bytes",
        sent.wire_bytes,
        data.len()
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn resume_without_receiver_state_restarts_from_scratch() {
    // "Continue" from a history row whose receiver already lost the journal used
    // to fail with "no durable state for this session" and leave the card dead.
    // The sender must fall back to a fresh session under the same id.
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("restart.bin");
    let out_dir = dir.path().join("received");
    let data = payload(1024 * 1024 + 7);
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
            receive_once(&listener, &receiver, options).await
        }
    });

    // A session id the receiver has never seen, exactly like a history row from
    // a send that died before the receiver created its journal.
    let stale: sparkdrop_net::SessionId = [0x42; 16];
    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.resume = Some(stale);
    let sent = tokio::time::timeout(
        Duration::from_secs(60),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");

    let received = tokio::time::timeout(Duration::from_secs(60), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");

    assert!(sent.restarted_from_scratch, "the resume did not fall back");
    assert_eq!(sent.session_id, stale, "the history row must stay valid");
    assert_eq!(received.session_id, stale);
    assert_eq!(sent.digest, received.digest);
    assert_eq!(
        std::fs::read(received.path.join("restart.bin")).expect("read file"),
        data
    );
}

/// B6: three disconnects in the middle of a transfer must continue from the
/// receiver's journal, not restart the stream.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn survives_three_data_connection_drops() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("flaky.bin");
    let out_dir = dir.path().join("received");
    let data = payload(6 * 1024 * 1024 + 333);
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
            receive_once(&listener, &receiver, options).await
        }
    });

    let chunk = 64 * 1024_u64;
    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.chunk_size = Some(chunk as usize);
    options.streams = Some(2);
    // Three cuts spread over the logical transfer, like a flaky link.
    options.drop_at_bytes = Some(vec![
        data.len() as u64 / 5,
        data.len() as u64 / 2,
        data.len() as u64 * 4 / 5,
    ]);
    let sent = tokio::time::timeout(
        Duration::from_secs(120),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");

    let received = tokio::time::timeout(Duration::from_secs(60), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");

    assert!(
        sent.reconnects >= 3,
        "expected three reconnects, saw {}",
        sent.reconnects
    );
    assert_eq!(sent.digest, received.digest);
    assert_eq!(received.bytes, data.len() as u64);
    assert_eq!(
        std::fs::read(received.path.join("flaky.bin")).expect("read file"),
        data,
        "resumed file differs from the source"
    );
    eprintln!(
        "flaky transfer: {} logical, {} wire, {} reconnects",
        data.len(),
        sent.wire_bytes,
        sent.reconnects
    );
    // Resume must never replay a whole file. Allow the chunks that were still
    // in flight on each dropped connection, plus the tail verification window.
    // The journal checkpoints in batches, and a fast Linux runner can have many
    // more chunks queued per stream than a desktop build, so the budget is
    // deliberately generous: it still catches a full-file replay.
    let slack = 3 * 24 * chunk;
    assert!(
        sent.wire_bytes <= data.len() as u64 + slack,
        "resume resent {} wire bytes for {} logical bytes",
        sent.wire_bytes,
        data.len()
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn pauses_and_resumes_the_data_path() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("paused.bin");
    let out_dir = dir.path().join("received");
    let data = payload(2 * 1024 * 1024 + 7);
    std::fs::write(&source, &data).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let sender_fp = sender.fingerprint();

    let (listener, addr) = listener().await;
    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.expected_fingerprint = Some(sender_fp);
            receive_once(&listener, &receiver, options).await
        }
    });

    let (commands, command_rx) = mpsc::unbounded_channel();
    let mut options = SendOptions::new("sender");
    options.chunk_size = Some(64 * 1024);
    options.streams = Some(2);
    options.commands = Some(command_rx);
    commands.send(SessionCommand::Pause).expect("pause");
    let resume = tokio::spawn({
        let commands = commands.clone();
        async move {
            tokio::time::sleep(Duration::from_millis(300)).await;
            let _ = commands.send(SessionCommand::Resume);
        }
    });

    let sent = tokio::time::timeout(
        Duration::from_secs(60),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out")
    .expect("send");
    let received = tokio::time::timeout(Duration::from_secs(60), server)
        .await
        .expect("server timed out")
        .expect("join")
        .expect("receive");
    resume.await.expect("resume task");

    // The transfer must actually wait for RESUME, not ignore the pause.
    assert!(
        sent.elapsed >= Duration::from_millis(250),
        "pause lasted only {:?}",
        sent.elapsed
    );
    assert_eq!(sent.digest, received.digest);
    assert_eq!(received.bytes, data.len() as u64);
    assert_eq!(
        std::fs::read(received.path.join("paused.bin")).expect("read file"),
        data
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn cancelling_a_session_fails_both_sides() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("cancelled.bin");
    let out_dir = dir.path().join("received");
    let data = payload(24 * 1024 * 1024 + 11);
    std::fs::write(&source, &data).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");

    let (listener, addr) = listener().await;
    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        async move {
            receive_once(
                &listener,
                &receiver,
                ReceiveOptions::auto_accept("receiver", out_dir),
            )
            .await
        }
    });

    let (commands, command_rx) = mpsc::unbounded_channel();
    let mut options = SendOptions::new("sender");
    options.chunk_size = Some(64 * 1024);
    options.streams = Some(2);
    options.commands = Some(command_rx);
    let cancel = tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(50)).await;
        let _ = commands.send(SessionCommand::Cancel);
    });

    let sent = tokio::time::timeout(
        Duration::from_secs(30),
        send_path(&addr, &source, &sender, options),
    )
    .await
    .expect("send timed out");
    cancel.await.expect("cancel task");
    assert!(matches!(
        sent,
        Err(sparkdrop_net::NetError::Rejected {
            code: sparkdrop_proto::ErrorCode::CANCELLED,
            ..
        })
    ));
    assert!(server.await.expect("join").is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn probes_throughput_on_the_control_connection() {
    let dir = tempfile::tempdir().expect("temp dir");
    let out_dir = dir.path().join("received");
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
            receive_once(&listener, &receiver, options).await
        }
    });

    let report = tokio::time::timeout(
        Duration::from_secs(30),
        probe_throughput(&addr, &sender, Some(receiver_fp), 512 * 1024),
    )
    .await
    .expect("probe timed out")
    .expect("probe");
    assert_eq!(report.bytes, 512 * 1024);
    assert_eq!(report.peer_fingerprint, receiver_fp);
    assert!(report.bytes_per_second() > 0);
    assert!(report.elapsed < Duration::from_secs(30));

    // The probe says goodbye instead of sending an offer, so the receiver is
    // still waiting for a real session.
    server.abort();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn reports_pending_then_completed_file_events() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("events");
    std::fs::create_dir_all(&source).expect("create tree");
    std::fs::write(source.join("one.bin"), payload(64 * 1024)).expect("write one");
    std::fs::write(source.join("two.bin"), payload(48 * 1024 + 7)).expect("write two");
    let out_dir = dir.path().join("received");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener().await;

    let sender_events = Arc::new(Mutex::new(Vec::new()));
    let receiver_events = Arc::new(Mutex::new(Vec::new()));
    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        let events = Arc::clone(&receiver_events);
        async move {
            let mut options = ReceiveOptions::auto_accept("receiver", out_dir);
            options.on_file = Some(Arc::new(move |event| {
                events.lock().expect("events").push(event);
            }));
            receive_once(&listener, &receiver, options).await
        }
    });

    let mut options = SendOptions::new("sender");
    options.expected_fingerprint = Some(receiver_fp);
    options.streams = Some(2);
    options.on_file = Some({
        let events = Arc::clone(&sender_events);
        Arc::new(move |event| {
            events.lock().expect("events").push(event);
        })
    });
    send_path(&addr, &source, &sender, options)
        .await
        .expect("send");
    server.await.expect("join").expect("receive");

    for (side, events) in [("sender", &sender_events), ("receiver", &receiver_events)] {
        let events = events.lock().expect("events");
        let pending = events
            .iter()
            .filter(|event| event.status == FileStatus::Pending)
            .count();
        let completed = events
            .iter()
            .filter(|event| event.status == FileStatus::Completed)
            .count();
        assert_eq!(pending, 2, "{side}: expected one pending event per file");
        assert_eq!(
            completed, 2,
            "{side}: expected one completed event per file, got {events:?}"
        );
        let mut names: Vec<&str> = events
            .iter()
            .filter(|event| event.status == FileStatus::Completed)
            .map(|event| event.path.rsplit(['/', '\\']).next().unwrap_or(&event.path))
            .collect();
        names.sort_unstable();
        assert_eq!(names, ["one.bin", "two.bin"]);
    }
}
