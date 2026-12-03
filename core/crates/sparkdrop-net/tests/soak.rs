//! Soak and throughput harness.
//!
//! Run explicitly with:
//!
//! ```text
//! SPARKDROP_SOAK_SECONDS=60 cargo test -p sparkdrop-net --release \
//!   --test soak -- --ignored --nocapture --test-threads=1
//! ```
//!
//! Environment:
//!
//! - `SPARKDROP_SOAK_SECONDS` wall-clock budget (default `60`).
//! - `SPARKDROP_SOAK_ITERATIONS` minimum iterations (default `0`).
//! - `SPARKDROP_SOAK_FILE_MIB` payload size (default `16`).
//! - `SPARKDROP_SOAK_STREAMS` fixed streams; unset uses adaptive.
//! - `SPARKDROP_SOAK_MAX_GROWTH_MIB` allowed RSS growth (default `64`).
//!
//! The short in-process transfer verifies the same path as a normal test; the
//! ignored variant is the long-running soak/benchmark entry point.

use std::{
    path::Path,
    time::{Duration, Instant},
};

use sparkdrop_net::{Identity, PeerAddr, ReceiveOptions, SendOptions, receive_once, send_file};
use sysinfo::{Pid, ProcessesToUpdate, System};
use tokio::net::TcpListener;

fn env_u64(name: &str, default: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(default)
}

fn env_usize(name: &str, default: usize) -> usize {
    std::env::var(name)
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(default)
}

fn payload(len: usize) -> Vec<u8> {
    (0..len).map(|index| (index % 251) as u8).collect()
}

fn rss_bytes() -> Option<u64> {
    let mut system = System::new();
    let pid = Pid::from_u32(std::process::id());
    system.refresh_processes(ProcessesToUpdate::Some(&[pid]), true);
    system.process(pid).map(sysinfo::Process::memory)
}

fn sample_peak(peak: &mut u64) -> u64 {
    let current = rss_bytes().unwrap_or(0);
    *peak = (*peak).max(current);
    current
}

async fn run_iteration(
    sender: &Identity,
    receiver: &Identity,
    source: &Path,
    received_root: &Path,
    streams: Option<usize>,
    iteration: usize,
) -> (u64, Duration) {
    let out_dir = received_root.join(format!("run-{iteration}"));
    let listener = TcpListener::bind(("127.0.0.1", 0))
        .await
        .expect("bind loopback");
    let port = listener.local_addr().expect("local addr").port();
    let addr = PeerAddr::new("127.0.0.1", port);
    let server = tokio::spawn({
        let out_dir = out_dir.clone();
        let receiver = receiver.clone();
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
    options.expected_fingerprint = Some(receiver.fingerprint());
    options.streams = streams;
    let started = Instant::now();
    let sent = send_file(&addr, source, sender, options)
        .await
        .expect("send");
    let received = server.await.expect("join").expect("receive");
    let elapsed = started.elapsed();

    assert_eq!(sent.digest, received.digest, "session digest mismatch");
    assert_eq!(sent.bytes, received.bytes, "byte count mismatch");
    let received_file = received
        .path
        .join(source.file_name().expect("source has a file name"));
    let size = std::fs::metadata(&received_file)
        .expect("received file metadata")
        .len();
    assert_eq!(size, sent.bytes, "received file size mismatch");
    std::fs::remove_dir_all(&out_dir).expect("clean receive dir");

    (sent.bytes, elapsed)
}

async fn run_soak(
    seconds: u64,
    min_iterations: u64,
    file_mib: usize,
    streams: Option<usize>,
    max_growth_mib: u64,
) {
    let dir = tempfile::tempdir().expect("temp dir");
    let source = dir.path().join("soak.bin");
    let data = payload(file_mib * 1024 * 1024);
    std::fs::write(&source, &data).expect("write source");
    drop(data);

    let sender = Identity::generate().expect("sender identity");
    let receiver = Identity::generate().expect("receiver identity");
    let received_root = dir.path().join("received");
    std::fs::create_dir_all(&received_root).expect("received root");

    let mut peak_rss = 0_u64;
    let baseline_rss = sample_peak(&mut peak_rss);
    let deadline = Instant::now() + Duration::from_secs(seconds);
    let mut total_bytes = 0_u64;
    let mut iterations = 0_u64;
    let started = Instant::now();

    loop {
        if iterations >= min_iterations && Instant::now() >= deadline {
            break;
        }
        let (bytes, elapsed) = run_iteration(
            &sender,
            &receiver,
            &source,
            &received_root,
            streams,
            iterations as usize,
        )
        .await;
        total_bytes += bytes;
        iterations += 1;
        let rate = if elapsed.as_secs_f64() > 0.0 {
            bytes as f64 / elapsed.as_secs_f64() / 1_000_000.0
        } else {
            0.0
        };
        let rss = sample_peak(&mut peak_rss);
        println!(
            "soak iter={iterations} bytes={bytes} elapsed={:.3}s rate={rate:.1} MB/s rss={:.1} MiB",
            elapsed.as_secs_f64(),
            rss as f64 / (1024.0 * 1024.0)
        );
        if iterations >= min_iterations && seconds > 0 && Instant::now() >= deadline {
            break;
        }
        if iterations >= min_iterations && seconds == 0 {
            break;
        }
    }

    let elapsed = started.elapsed();
    let final_rss = sample_peak(&mut peak_rss);
    let growth = final_rss.saturating_sub(baseline_rss);
    let rate = if elapsed.as_secs_f64() > 0.0 {
        total_bytes as f64 / elapsed.as_secs_f64() / 1_000_000.0
    } else {
        0.0
    };
    println!(
        "soak summary iterations={iterations} bytes={total_bytes} elapsed={:.2}s rate={rate:.1} MB/s peak_rss={:.1} MiB growth={:.1} MiB",
        elapsed.as_secs_f64(),
        peak_rss as f64 / (1024.0 * 1024.0),
        growth as f64 / (1024.0 * 1024.0)
    );

    if iterations >= 2 {
        let limit = u64::max(
            max_growth_mib * 1024 * 1024,
            (baseline_rss as f64 * 0.05) as u64,
        );
        assert!(
            growth <= limit,
            "RSS grew by {} MiB (limit {} MiB); possible leak",
            growth / (1024 * 1024),
            limit / (1024 * 1024)
        );
    }
}

/// Fast path: four small transfers must complete and verify. Runs in CI.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn soak_smoke_transfers_repeatably() {
    run_soak(0, 4, 4, Some(2), 64).await;
}

/// Long-running soak/benchmark. Not part of the default test run.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
#[ignore = "soak test; run explicitly with SPARKDROP_SOAK_SECONDS"]
async fn soak_loopback() {
    run_soak(
        env_u64("SPARKDROP_SOAK_SECONDS", 60),
        env_u64("SPARKDROP_SOAK_ITERATIONS", 0),
        env_usize("SPARKDROP_SOAK_FILE_MIB", 16),
        std::env::var("SPARKDROP_SOAK_STREAMS")
            .ok()
            .and_then(|value| value.parse().ok()),
        env_u64("SPARKDROP_SOAK_MAX_GROWTH_MIB", 64),
    )
    .await;
}
