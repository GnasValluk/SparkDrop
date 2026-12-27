//! Concurrent inbound server tests: chat acknowledgement, rejection and
//! receiver-initiated cancellation reaching the sender.

use std::{
    sync::{
        Arc, Mutex as StdMutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
    time::Duration,
};

use sparkdrop_net::{
    AcceptedSession, Identity, InboundOptions, InboundOutcome, NetError, PeerAddr, SendOptions,
    SessionCommand, send_chat, send_path, serve_incoming,
};
use sparkdrop_proto::{ChatAttachment, ChatMessage, ConflictPolicy, ErrorCode};
use tokio::{net::TcpListener, sync::mpsc, time::timeout};

const LIMIT: Duration = Duration::from_secs(15);

fn listener() -> (TcpListener, PeerAddr) {
    let std_listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
    std_listener.set_nonblocking(true).expect("nonblocking");
    let addr = std_listener.local_addr().expect("local addr");
    let listener = TcpListener::from_std(std_listener).expect("tokio listener");
    (listener, PeerAddr::new("127.0.0.1", addr.port()))
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn chat_roundtrips_and_respects_rejection() {
    let dir = tempfile::tempdir().expect("temp dir");
    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let sender_fp = sender.fingerprint();
    let receiver_fp = receiver.fingerprint();
    let (listener, addr) = listener();
    let running = Arc::new(AtomicBool::new(true));
    let (chat_tx, mut chat_rx) = mpsc::unbounded_channel();
    let options = Arc::new(InboundOptions {
        device_name: "receiver".into(),
        out_dir: dir.path().join("received"),
        out_dir_provider: None,
        conflict: ConflictPolicy::Rename,
        max_bytes: sparkdrop_net::DEFAULT_MAX_BYTES,
        max_items: sparkdrop_net::DEFAULT_MAX_ITEMS,
        limiter: None,
        accept: Arc::new(|_, _| None),
        on_outcome: Arc::new(|_| {}),
        on_chat: Some(Arc::new(move |peer, message| {
            if message.text == "blocked" {
                return Err((ErrorCode::REJECTED, "blocked by test".into()));
            }
            let _ = chat_tx.send((peer, message));
            Ok(())
        })),
    });
    let server_running = Arc::clone(&running);
    let server = tokio::spawn(async move {
        serve_incoming(&listener, &receiver, options, server_running).await;
    });

    let message = ChatMessage {
        message_id: [7; 16],
        sent_at: 1_700_000_000_000,
        text: "Xin chào".into(),
        attachments: vec![ChatAttachment {
            name: "ảnh.png".into(),
            size: 2048,
            kind: "image".into(),
            transfer_id: "tr-1".into(),
        }],
    };
    let sent = timeout(
        LIMIT,
        send_chat(
            &addr,
            &sender,
            "sender",
            Some(receiver_fp),
            Vec::new(),
            None,
            message.clone(),
        ),
    )
    .await
    .expect("send_chat timed out");
    assert!(sent.is_ok(), "send_chat failed: {:?}", sent.err());
    let (peer, delivered) = timeout(LIMIT, chat_rx.recv())
        .await
        .expect("chat callback timed out")
        .expect("chat callback dropped");
    assert_eq!(peer, sender_fp);
    assert_eq!(delivered, message);

    let blocked = ChatMessage {
        message_id: [8; 16],
        sent_at: 0,
        text: "blocked".into(),
        attachments: Vec::new(),
    };
    let rejected = timeout(
        LIMIT,
        send_chat(
            &addr,
            &sender,
            "sender",
            Some(receiver_fp),
            Vec::new(),
            None,
            blocked,
        ),
    )
    .await
    .expect("blocked chat timed out");
    match rejected {
        Err(NetError::Peer { code, message }) => {
            assert_eq!(code, ErrorCode::REJECTED);
            assert!(message.contains("blocked"), "{message}");
        }
        other => panic!("expected REJECTED peer error, got {other:?}"),
    }

    running.store(false, Ordering::Relaxed);
    server.abort();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn receiver_cancel_reaches_sender_and_ends_the_session() {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("large.bin");
    let data: Vec<u8> = (0..32 * 1024 * 1024)
        .map(|index| (index % 251) as u8)
        .collect();
    std::fs::write(&source, &data).expect("write source");

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let receiver_fp = receiver.fingerprint();
    let out_dir = dir.path().join("received");
    let (listener, addr) = listener();
    let running = Arc::new(AtomicBool::new(true));
    let progress = Arc::new(AtomicU64::new(0));
    let accept_progress = Arc::clone(&progress);
    let (cmd_tx, cmd_rx) = mpsc::unbounded_channel::<SessionCommand>();
    let cmd_slot = Arc::new(StdMutex::new(Some(cmd_rx)));
    let (outcome_tx, mut outcome_rx) = mpsc::unbounded_channel::<InboundOutcome>();
    let options = Arc::new(InboundOptions {
        device_name: "receiver".into(),
        out_dir: out_dir.clone(),
        out_dir_provider: None,
        conflict: ConflictPolicy::Rename,
        max_bytes: sparkdrop_net::DEFAULT_MAX_BYTES,
        max_items: sparkdrop_net::DEFAULT_MAX_ITEMS,
        limiter: None,
        accept: Arc::new(move |_, _| {
            let cmd_rx = cmd_slot.lock().ok()?.take()?;
            Some(AcceptedSession {
                progress: Arc::clone(&accept_progress),
                on_file: None,
                commands: Some(Arc::new(tokio::sync::Mutex::new(cmd_rx))),
            })
        }),
        on_outcome: Arc::new(move |outcome| {
            let _ = outcome_tx.send(outcome);
        }),
        on_chat: None,
    });
    let server_running = Arc::clone(&running);
    let server = tokio::spawn(async move {
        serve_incoming(&listener, &receiver, options, server_running).await;
    });

    let mut send_options = SendOptions::new("sender");
    send_options.expected_fingerprint = Some(receiver_fp);
    send_options.chunk_size = Some(64 * 1024);
    send_options.streams = Some(2);
    let send_task =
        tokio::spawn(async move { send_path(&addr, &source, &sender, send_options).await });

    timeout(LIMIT, async {
        while progress.load(Ordering::Relaxed) == 0 {
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    })
    .await
    .expect("transfer never started");
    cmd_tx
        .send(SessionCommand::Cancel)
        .expect("queue receiver cancel");

    let sent = timeout(LIMIT, send_task)
        .await
        .expect("sender timed out")
        .expect("sender task");
    match sent {
        Err(NetError::Rejected { code, message }) => {
            assert_eq!(code, ErrorCode::CANCELLED, "{message}");
        }
        other => panic!("expected sender CANCELLED, got {other:?}"),
    }

    let outcome = timeout(LIMIT, outcome_rx.recv())
        .await
        .expect("receiver outcome timed out")
        .expect("receiver outcome dropped");
    match outcome.result {
        Err(NetError::Rejected { code, message }) => {
            assert_eq!(code, ErrorCode::CANCELLED, "{message}");
        }
        other => panic!("expected receiver CANCELLED, got {other:?}"),
    }

    running.store(false, Ordering::Relaxed);
    server.abort();
}
