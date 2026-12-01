//! `meshgate` CLI: a thin harness for protocol tests, manual transfers and
//! throughput baselines.
//!
//! Commands:
//! - `nettest` — raw-TCP reference used to calibrate KPI percentages.
//! - `send` / `receive` — one-file, mutual-TLS transfer (M1).

use std::{
    env,
    error::Error,
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    path::PathBuf,
    process::ExitCode,
    str::FromStr,
    sync::{
        Arc,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

use meshgate_net::{
    ConfirmFn, DEFAULT_MAX_BYTES, DEFAULT_PORT, Identity, PeerAddr, Progress, ReceiveOptions,
    ReceiveReport, SendOptions, hex_fingerprint, hex_session, parse_fingerprint, parse_session,
    random_session, receive_once, send_path,
};
use meshgate_proto::ConflictPolicy;

const BUFFER_SIZE: usize = 1024 * 1024;
const DEFAULT_SECONDS: u64 = 10;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("nettest") => nettest(&args[1..]),
        Some("send") => run_send(&args[1..]),
        Some("receive") => run_receive(&args[1..]),
        Some("--version" | "-V") => {
            println!("meshgate {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        Some("help" | "--help" | "-h") | None => {
            print_help();
            Ok(())
        }
        Some(other) => Err(format!("unknown command: {other}").into()),
    };

    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("error: {error}");
            ExitCode::FAILURE
        }
    }
}

fn print_help() {
    println!(
        "meshgate {}

Usage:
  meshgate nettest --server [--port {DEFAULT_PORT}]
  meshgate nettest --client <host:port> [--seconds {DEFAULT_SECONDS}]
  meshgate send <host:port> <file-or-dir> [--fingerprint <hex> | --insecure]
  meshgate receive [--port {DEFAULT_PORT}] [--out <dir>] [--yes]
  meshgate --version

nettest measures raw TCP throughput between two machines.
send/receive move files or directory trees over mutual TLS with BLAKE3
verification. Existing files are renamed by default; use --overwrite or
--skip to change that.

Common flags:
  --name <name>         device name shown to the peer
  --identity <path>     identity file (default: platform app-data directory)
  --fingerprint <hex>   pin the peer certificate (SHA-256, 64 hex characters)

Identity fingerprint is printed by `receive`; pass it to `send`.
Use --insecure only for first contact or isolated lab networks.",
        env!("CARGO_PKG_VERSION")
    );
}

fn print_transfer_help(command: &str) {
    match command {
        "send" => println!(
            "meshgate send <host:port> <file-or-dir> [options]

Options:
  --fingerprint <hex>   receiver certificate fingerprint (required unless --insecure)
  --insecure            do not pin the receiver certificate
  --streams <n>         fixed number of data connections (default: adaptive, start 2, max 8)
  --resume <session>    32-hex session id printed by a previous send
  --drop-at <bytes,...> test hook: cut a data connection at these byte offsets
  --name <name>         device name shown to the receiver
  --identity <path>     identity file to load or create"
        ),
        _ => println!(
            "meshgate receive [options]

Options:
  --port <port>         listen port (default {DEFAULT_PORT})
  --out <dir>           destination directory (default: current directory)
  --overwrite           replace files that already exist
  --skip                keep existing files and skip incoming copies
  --skip-identical      skip files whose content already matches
  --yes                 accept offers without prompting
  --max-bytes <bytes>   reject offers above this size (default {DEFAULT_MAX_BYTES})
  --fingerprint <hex>   pin the sender certificate
  --name <name>         device name shown to the sender
  --identity <path>     identity file to load or create

Existing files are renamed by default (name (1).ext, name (2).ext, ...)."
        ),
    }
}

fn next_value(args: &[String], index: &mut usize, flag: &str) -> Result<String, Box<dyn Error>> {
    *index += 1;
    args.get(*index)
        .cloned()
        .ok_or_else(|| format!("{flag} needs a value").into())
}

fn unknown_flag(flag: &str) -> Box<dyn Error> {
    format!("unknown option: {flag}").into()
}

fn run_send(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_transfer_help("send");
        return Ok(());
    }

    let mut address: Option<String> = None;
    let mut path: Option<String> = None;
    let mut fingerprint = None;
    let mut insecure = false;
    let mut streams = None;
    let mut resume = None;
    let mut drop_at = None;
    let mut device_name = default_device_name();
    let mut identity_path = default_identity_path();

    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--fingerprint" | "--fp" => {
                let value = next_value(args, &mut index, "--fingerprint")?;
                fingerprint = Some(parse_fingerprint(&value)?);
            }
            "--insecure" => insecure = true,
            "--streams" => {
                streams = Some(next_value(args, &mut index, "--streams")?.parse::<usize>()?);
            }
            "--resume" => {
                let value = next_value(args, &mut index, "--resume")?;
                resume =
                    Some(parse_session(&value).map_err(|message| format!("--resume: {message}"))?);
            }
            "--drop-at" => {
                // Test hook: comma-separated payload byte offsets that cut a
                // data connection, to exercise resume and B6 by hand.
                let value = next_value(args, &mut index, "--drop-at")?;
                let marks = value
                    .split(',')
                    .filter(|item| !item.is_empty())
                    .map(|item| item.trim().parse::<u64>())
                    .collect::<Result<Vec<_>, _>>()
                    .map_err(|error| format!("--drop-at: {error}"))?;
                drop_at = Some(marks);
            }
            "--name" => device_name = next_value(args, &mut index, "--name")?,
            "--identity" => {
                identity_path = PathBuf::from(next_value(args, &mut index, "--identity")?)
            }
            flag if flag.starts_with('-') => return Err(unknown_flag(flag)),
            value => {
                if address.is_none() {
                    address = Some(value.to_owned());
                } else if path.is_none() {
                    path = Some(value.to_owned());
                } else {
                    return Err("send accepts exactly one address and one file or directory".into());
                }
            }
        }
        index += 1;
    }

    let address = PeerAddr::from_str(
        address
            .as_deref()
            .ok_or("send needs <host:port> and <file-or-dir>")?,
    )?;
    let path = PathBuf::from(path.ok_or("send needs <file-or-dir>")?);
    if fingerprint.is_none() && !insecure {
        return Err(
            "receiver fingerprint is required; pass --fingerprint <hex> or --insecure".into(),
        );
    }

    let identity = Identity::load_or_create(&identity_path)?;
    println!("identity: {}", hex_fingerprint(identity.fingerprint()));
    if insecure {
        eprintln!("warning: --insecure, the receiver certificate is not pinned");
    }
    // Print the id before transferring so a session that dies after the
    // reconnect window can still be resumed from the command line.
    let session_id = match resume {
        Some(id) => id,
        None => random_session().map_err(|(_, message)| -> Box<dyn Error> { message.into() })?,
    };
    println!("session: {}", hex_session(&session_id));

    let progress = Arc::new(AtomicU64::new(0));
    let runtime = runtime()?;
    let report = runtime.block_on(async {
        let ticker = start_progress(Arc::clone(&progress));
        let mut options = SendOptions::new(device_name);
        options.expected_fingerprint = fingerprint;
        options.progress = Some(progress);
        options.streams = streams;
        options.resume = resume;
        options.session_id = Some(session_id);
        options.drop_at_bytes = drop_at;
        let result = send_path(&address, &path, &identity, options).await;
        ticker.abort();
        result
    })?;
    eprintln!();

    println!(
        "sent {} file(s), {} in {:.2}s ({}/s) over {} stream(s)",
        report.files + report.skipped_files,
        human_bytes(report.bytes + report.skipped_bytes),
        report.elapsed.as_secs_f64(),
        rate(report.bytes + report.skipped_bytes, report.elapsed),
        report.streams
    );
    if report.skipped_files > 0 {
        println!(
            "receiver skipped {} file(s), {}",
            report.skipped_files,
            human_bytes(report.skipped_bytes)
        );
    }
    println!("receiver: {}", hex_fingerprint(report.peer_fingerprint));
    if resume.is_some() || report.reconnects > 0 {
        println!(
            "resumed after {} reconnect(s), {} on the wire",
            report.reconnects,
            human_bytes(report.wire_bytes)
        );
    }
    println!("digest: {}", hex_fingerprint(report.digest));
    Ok(())
}

fn run_receive(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_transfer_help("receive");
        return Ok(());
    }

    let mut port = DEFAULT_PORT;
    let mut out_dir = env::current_dir()?;
    let mut conflict = ConflictPolicy::Rename;
    let mut auto_yes = false;
    let mut max_bytes = DEFAULT_MAX_BYTES;
    let mut fingerprint = None;
    let mut device_name = default_device_name();
    let mut identity_path = default_identity_path();

    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--port" => {
                let value = next_value(args, &mut index, "--port")?;
                port = value.parse()?;
            }
            "--out" => out_dir = PathBuf::from(next_value(args, &mut index, "--out")?),
            "--overwrite" => conflict = ConflictPolicy::Overwrite,
            "--skip" => conflict = ConflictPolicy::Skip,
            "--skip-identical" => conflict = ConflictPolicy::SkipIdentical,
            "--yes" => auto_yes = true,
            "--max-bytes" => {
                max_bytes = next_value(args, &mut index, "--max-bytes")?.parse()?;
            }
            "--fingerprint" | "--fp" => {
                let value = next_value(args, &mut index, "--fingerprint")?;
                fingerprint = Some(parse_fingerprint(&value)?);
            }
            "--name" => device_name = next_value(args, &mut index, "--name")?,
            "--identity" => {
                identity_path = PathBuf::from(next_value(args, &mut index, "--identity")?)
            }
            flag if flag.starts_with('-') => return Err(unknown_flag(flag)),
            other => return Err(format!("unexpected argument: {other}").into()),
        }
        index += 1;
    }

    std::fs::create_dir_all(&out_dir)?;
    let identity = Identity::load_or_create(&identity_path)?;
    println!("identity: {}", hex_fingerprint(identity.fingerprint()));

    let runtime = runtime()?;
    let listener = runtime.block_on(async {
        tokio::net::TcpListener::bind(("0.0.0.0", port))
            .await
            .map_err(|error| format!("failed to bind port {port}: {error}"))
    })?;
    println!("listening on {}", listener.local_addr()?);
    println!("waiting for one sender... (Ctrl+C to stop)");

    let confirm: ConfirmFn = if auto_yes {
        Box::new(|_| true)
    } else {
        Box::new(|offer| {
            println!();
            println!("incoming: {}", offer.session_name);
            if offer.scanning {
                println!("the sender is still scanning the directory");
            }
            println!(
                "estimated: {} item(s), {} ({} bytes)",
                offer.estimated_items,
                human_bytes(offer.estimated_bytes),
                offer.estimated_bytes
            );
            print!("accept? [y/N] ");
            let _ = std::io::stdout().flush();
            let mut line = String::new();
            std::io::stdin().read_line(&mut line).is_ok()
                && matches!(line.trim().to_ascii_lowercase().as_str(), "y" | "yes")
        })
    };

    let progress = Arc::new(AtomicU64::new(0));
    let report: ReceiveReport = runtime.block_on(async {
        let ticker = start_progress(Arc::clone(&progress));
        let mut options = ReceiveOptions::auto_accept(device_name, out_dir);
        options.expected_fingerprint = fingerprint;
        options.conflict = conflict;
        options.max_bytes = max_bytes;
        options.confirm = confirm;
        options.progress = Some(progress);
        let result = receive_once(listener, &identity, options).await;
        ticker.abort();
        result
    })?;
    eprintln!();

    println!(
        "received {} file(s), {} in {:.2}s ({}/s)",
        report.files + report.skipped_files,
        human_bytes(report.bytes + report.skipped_bytes),
        report.elapsed.as_secs_f64(),
        rate(report.bytes + report.skipped_bytes, report.elapsed)
    );
    if report.skipped_files > 0 {
        println!(
            "skipped {} file(s), {}",
            report.skipped_files,
            human_bytes(report.skipped_bytes)
        );
    }
    println!("saved to: {}", report.path.display());
    println!("sender: {}", hex_fingerprint(report.peer_fingerprint));
    println!("session: {}", hex_session(&report.session_id));
    println!("digest: {}", hex_fingerprint(report.digest));
    Ok(())
}

fn runtime() -> Result<tokio::runtime::Runtime, Box<dyn Error>> {
    Ok(tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()?)
}

fn start_progress(progress: Progress) -> tokio::task::JoinHandle<()> {
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(1)).await;
            let bytes = progress.load(Ordering::Relaxed);
            eprint!("\r  {} transferred", human_bytes(bytes));
        }
    })
}

fn human_bytes(bytes: u64) -> String {
    const UNITS: [&str; 6] = ["B", "KB", "MB", "GB", "TB", "PB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1000.0 && unit < UNITS.len() - 1 {
        value /= 1000.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{bytes} B")
    } else {
        format!("{value:.1} {}", UNITS[unit])
    }
}

fn rate(bytes: u64, elapsed: Duration) -> String {
    let seconds = elapsed.as_secs_f64();
    if seconds <= 0.0 {
        return "0 B".to_owned();
    }
    human_bytes((bytes as f64 / seconds) as u64)
}

fn default_device_name() -> String {
    env::var("MESHGATE_DEVICE_NAME")
        .ok()
        .or_else(|| env::var("COMPUTERNAME").ok())
        .or_else(|| env::var("HOSTNAME").ok())
        .filter(|name| !name.trim().is_empty())
        .unwrap_or_else(|| "Meshgate device".to_owned())
}

fn default_identity_path() -> PathBuf {
    if let Some(path) = env::var_os("MESHGATE_IDENTITY") {
        return PathBuf::from(path);
    }

    #[cfg(target_os = "windows")]
    if let Some(app_data) = env::var_os("APPDATA") {
        return PathBuf::from(app_data)
            .join("Meshgate")
            .join("identity.bin");
    }

    #[cfg(target_os = "macos")]
    if let Some(home) = env::var_os("HOME") {
        return PathBuf::from(home)
            .join("Library")
            .join("Application Support")
            .join("Meshgate")
            .join("identity.bin");
    }

    #[cfg(all(unix, not(target_os = "macos")))]
    {
        if let Some(data_home) = env::var_os("XDG_DATA_HOME") {
            return PathBuf::from(data_home)
                .join("meshgate")
                .join("identity.bin");
        }
        if let Some(home) = env::var_os("HOME") {
            return PathBuf::from(home)
                .join(".local")
                .join("share")
                .join("meshgate")
                .join("identity.bin");
        }
    }

    PathBuf::from("meshgate-identity.bin")
}

fn nettest(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.is_empty() || args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_nettest_help();
        return Ok(());
    }

    if args.iter().any(|arg| arg == "--server") {
        let port = match flag_value(args, "--port") {
            Some(value) => value.parse::<u16>()?,
            None if args.iter().any(|arg| arg == "--port") => {
                return Err("--port needs a number".into());
            }
            None => DEFAULT_PORT,
        };
        run_server(port)
    } else if args.iter().any(|arg| arg == "--client") {
        let address = flag_value(args, "--client").ok_or("--client needs <host:port>")?;
        let seconds = match flag_value(args, "--seconds") {
            Some(value) => value.parse::<u64>()?,
            None if args.iter().any(|arg| arg == "--seconds") => {
                return Err("--seconds needs a number".into());
            }
            None => DEFAULT_SECONDS,
        };
        if seconds == 0 {
            return Err("--seconds must be greater than zero".into());
        }
        let peer = PeerAddr::from_str(address)?;
        run_client(&peer, Duration::from_secs(seconds))
    } else {
        Err("nettest needs either --server or --client <host:port>".into())
    }
}

fn print_nettest_help() {
    println!(
        "meshgate nettest {}

Raw TCP throughput baseline. Start the server first, then point the
client at its address.

Usage:
  meshgate nettest --server [--port {DEFAULT_PORT}]
  meshgate nettest --client <host:port> [--seconds {DEFAULT_SECONDS}]

Examples:
  meshgate nettest --server
  meshgate nettest --client 192.168.1.20:47200 --seconds 30",
        env!("CARGO_PKG_VERSION")
    );
}

fn flag_value<'a>(args: &'a [String], flag: &str) -> Option<&'a str> {
    args.iter()
        .position(|arg| arg == flag)
        .and_then(|index| args.get(index + 1))
        .map(String::as_str)
}

fn run_server(port: u16) -> Result<(), Box<dyn Error>> {
    let listener = TcpListener::bind(("0.0.0.0", port))?;
    println!("listening on {}", listener.local_addr()?);
    println!("waiting for a client...");

    let (mut stream, peer) = listener.accept()?;
    stream.set_nodelay(true)?;
    println!("client connected from {peer}");

    let mut buffer = vec![0_u8; BUFFER_SIZE];
    let mut total: u64 = 0;
    let started = Instant::now();
    loop {
        let read = stream.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        total += read as u64;
    }
    let elapsed = started.elapsed();
    report("received", total, elapsed);
    Ok(())
}

fn run_client(peer: &PeerAddr, duration: Duration) -> Result<(), Box<dyn Error>> {
    let mut stream = TcpStream::connect((peer.host.as_str(), peer.port))?;
    stream.set_nodelay(true)?;
    println!("connected to {peer}; sending for {}s", duration.as_secs());

    let buffer = vec![0xA5_u8; BUFFER_SIZE];
    let mut total: u64 = 0;
    let started = Instant::now();
    while started.elapsed() < duration {
        stream.write_all(&buffer)?;
        total += buffer.len() as u64;
    }
    stream.shutdown(std::net::Shutdown::Write)?;
    let elapsed = started.elapsed();
    report("sent", total, elapsed);
    Ok(())
}

fn report(verb: &str, bytes: u64, elapsed: Duration) {
    let seconds = elapsed.as_secs_f64();
    let mib = bytes as f64 / (1024.0 * 1024.0);
    let rate = if seconds > 0.0 { mib / seconds } else { 0.0 };
    println!("{verb} {:.1} MiB in {:.2}s ({rate:.1} MiB/s)", mib, seconds);
}
