//! `sparkdrop` CLI: a thin harness for protocol tests, manual transfers and
//! throughput baselines.
//!
//! Commands:
//! - `nettest` — raw-TCP reference used to calibrate KPI percentages.
//! - `send` / `receive` — one-file, mutual-TLS transfer (M1).
//! - `discover` / `pair` / `trusted` — LAN discovery, PIN/QR pairing and the
//!   SQLite trust store (M5).

use std::{
    env,
    error::Error,
    io::{Read, Write},
    net::{IpAddr, Ipv4Addr, TcpListener, TcpStream},
    path::{Path, PathBuf},
    process::ExitCode,
    str::FromStr,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

use sparkdrop_net::{
    Announcement, ConfirmFn, DEFAULT_MAX_BYTES, DEFAULT_PORT, DiscoverySession, Identity,
    PairClientOptions, PairServerOptions, PairTrust, PairedPeer, PairingTicket, PeerAddr, Progress,
    ReceiveOptions, ReceiveReport, SasConfirm, SendOptions, TrustLookup, format_sas,
    hex_fingerprint, hex_session, pair_connect_timeout, pair_listen_timeout, parse_fingerprint,
    parse_session, random_pairing_secret, random_session, receive_once, send_path,
};
use sparkdrop_proto::{ConflictPolicy, Platform};
use sparkdrop_store::{TrustStore, TrustVerdict, TrustedDevice, now_unix};

const BUFFER_SIZE: usize = 1024 * 1024;
const DEFAULT_SECONDS: u64 = 10;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("nettest") => nettest(&args[1..]),
        Some("send") => run_send(&args[1..]),
        Some("receive") => run_receive(&args[1..]),
        Some("discover") => run_discover(&args[1..]),
        Some("pair") => run_pair(&args[1..]),
        Some("trusted") => run_trusted(&args[1..]),
        Some("--version" | "-V") => {
            println!("sparkdrop {}", env!("CARGO_PKG_VERSION"));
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
        "sparkdrop {}

Usage:
  sparkdrop nettest --server [--port {DEFAULT_PORT}]
  sparkdrop nettest --client <host:port> [--seconds {DEFAULT_SECONDS}]
  sparkdrop send <host:port> <file-or-dir> [--fingerprint <hex> | --insecure]
  sparkdrop receive [--port {DEFAULT_PORT}] [--out <dir>] [--yes]
  sparkdrop discover [--seconds 5]
  sparkdrop pair [--listen] [<host:port> | --qr <link>] [--pin <6 digits>]
  sparkdrop trusted [list|remove <id>|auto <id> on|off]
  sparkdrop --version

nettest measures raw TCP throughput between two machines.
send/receive move files or directory trees over mutual TLS with BLAKE3
verification. Existing files are renamed by default; use --overwrite or
--skip to change that.
discover listens for mDNS and UDP multicast announcements. pair either shows
a PIN/QR on the receiver or redeems one on the sender. trusted lists the
SQLite trust store written by successful pairing.

Common flags:
  --name <name>         device name shown to the peer
  --identity <path>     identity file (default: platform app-data directory)
  --store <path>        trust database (default: next to the identity file)
  --fingerprint <hex>   pin the peer certificate (SHA-256, 64 hex characters)

Identity fingerprint is printed by `receive`; pass it to `send`.
Use --insecure only for first contact or isolated lab networks.",
        env!("CARGO_PKG_VERSION")
    );
}

fn print_transfer_help(command: &str) {
    match command {
        "send" => println!(
            "sparkdrop send <host:port> <file-or-dir> [options]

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
            "sparkdrop receive [options]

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
    if report.restarted_from_scratch {
        println!("the receiver had no state to resume; sent the files again from the start");
    }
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
        Box::new(|_, _| true)
    } else {
        Box::new(|offer, _| {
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
        let result = receive_once(&listener, &identity, options).await;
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

fn print_pair_help() {
    println!(
        "sparkdrop pair [options]

Receiver (default when no address or QR is given):
  --listen              listen for one sender
  --port <port>         TCP port (default {DEFAULT_PORT}; 0 picks a free port)

Sender:
  --qr <link>           redeem a sparkdrop://pair?... link from the receiver
  --pin <6 digits>      type the PIN shown by the receiver
  --connect <host:port> connect to an explicit address (manual IP mode)
  --fingerprint <hex>   pin the receiver certificate

Both sides:
  --yes                 accept the SAS without prompting
  --no-save             do not write the peer to the trust store
  --name <name>         device name shown to the peer
  --identity <path>     identity file to load or create
  --store <path>        SQLite trust database (default next to the identity)"
    );
}

fn print_discover_help() {
    println!(
        "sparkdrop discover [options]

  --seconds <n>         how long to listen (default 5)
  --port <port>         control port announced to peers (default {DEFAULT_PORT})
  --name <name>         device name shown to peers
  --identity <path>     identity file to load or create

Peers are merged by device_id across mDNS and UDP multicast."
    );
}

fn print_trusted_help() {
    println!(
        "sparkdrop trusted [list]
sparkdrop trusted remove <device-id>
sparkdrop trusted auto <device-id> on|off

  --store <path>        SQLite trust database (default next to the identity)"
    );
}

fn run_pair(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_pair_help();
        return Ok(());
    }

    let mut listen = false;
    let mut connect: Option<String> = None;
    let mut port = DEFAULT_PORT;
    let mut pin: Option<String> = None;
    let mut qr: Option<String> = None;
    let mut fingerprint = None;
    let mut auto_yes = false;
    let mut save = true;
    let mut device_name = default_device_name();
    let mut identity_path = default_identity_path();
    let mut store_path: Option<PathBuf> = None;

    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--listen" => listen = true,
            "--connect" | "--to" => connect = Some(next_value(args, &mut index, "--connect")?),
            "--port" => port = next_value(args, &mut index, "--port")?.parse()?,
            "--pin" => pin = Some(next_value(args, &mut index, "--pin")?),
            "--qr" => qr = Some(next_value(args, &mut index, "--qr")?),
            "--fingerprint" | "--fp" => {
                let value = next_value(args, &mut index, "--fingerprint")?;
                fingerprint = Some(parse_fingerprint(&value)?);
            }
            "--yes" | "-y" => auto_yes = true,
            "--no-save" => save = false,
            "--name" => device_name = next_value(args, &mut index, "--name")?,
            "--identity" => {
                identity_path = PathBuf::from(next_value(args, &mut index, "--identity")?)
            }
            "--store" => {
                store_path = Some(PathBuf::from(next_value(args, &mut index, "--store")?));
            }
            flag if flag.starts_with('-') => return Err(unknown_flag(flag)),
            value if value.starts_with("sparkdrop://") => qr = Some(value.to_owned()),
            value => {
                if connect.is_some() {
                    return Err("pair accepts only one address".into());
                }
                connect = Some(value.to_owned());
            }
        }
        index += 1;
    }

    if let Some(pin) = &pin {
        if pin.len() != 6 || !pin.bytes().all(|byte| byte.is_ascii_digit()) {
            return Err("--pin must contain exactly six digits".into());
        }
    }
    let ticket = match qr.as_deref() {
        Some(uri) => Some(PairingTicket::parse(uri)?),
        None => None,
    };
    if listen && (connect.is_some() || ticket.is_some()) {
        return Err("--listen cannot be combined with an address or QR link".into());
    }

    let identity = Identity::load_or_create(&identity_path)?;
    println!("identity: {}", hex_fingerprint(identity.fingerprint()));
    let store_path = store_path.unwrap_or_else(|| default_store_path(&identity_path));
    let store = Arc::new(Mutex::new(TrustStore::open(&store_path)?));

    if listen || (connect.is_none() && ticket.is_none()) {
        pair_as_receiver(
            &identity,
            &store,
            &store_path,
            &device_name,
            port,
            save,
            auto_yes,
        )
    } else {
        pair_as_sender(
            &identity,
            &store,
            &store_path,
            &device_name,
            connect.as_deref(),
            ticket,
            pin,
            fingerprint,
            save,
            auto_yes,
        )
    }
}

#[allow(clippy::too_many_arguments)]
fn pair_as_receiver(
    identity: &Identity,
    store: &Arc<Mutex<TrustStore>>,
    store_path: &Path,
    device_name: &str,
    port: u16,
    save: bool,
    auto_yes: bool,
) -> Result<(), Box<dyn Error>> {
    let runtime = runtime()?;
    let listener = runtime
        .block_on(tokio::net::TcpListener::bind(("0.0.0.0", port)))
        .map_err(|error| format!("failed to bind port {port}: {error}"))?;
    let actual_port = listener.local_addr()?.port();
    let (token, pin) = random_pairing_secret()?;
    let ticket = PairingTicket::new(
        PeerAddr::new(reachable_host(), actual_port),
        identity.fingerprint(),
        token,
    );

    println!("listening on 0.0.0.0:{actual_port}");
    println!("PIN: {pin}");
    println!("QR:  {}", ticket.to_uri());
    println!("waiting for one sender... (Ctrl+C to stop)");

    let announcement = Announcement::new(
        identity,
        device_name.to_owned(),
        local_platform(),
        actual_port,
    );
    let discovery = runtime.spawn(async move {
        let mut session = DiscoverySession::start(Some(announcement)).await;
        session.run(Duration::from_secs(300)).await;
    });

    let mut options = PairServerOptions::new(device_name.to_owned(), token);
    options.trust = trust_lookup(Arc::clone(store));
    options.confirm = sas_confirm(auto_yes);
    let peer = runtime.block_on(pair_listen_timeout(listener, identity, options));
    discovery.abort();
    finish_pairing(store, &peer?, save, store_path)
}

#[allow(clippy::too_many_arguments)]
fn pair_as_sender(
    identity: &Identity,
    store: &Arc<Mutex<TrustStore>>,
    store_path: &Path,
    device_name: &str,
    connect: Option<&str>,
    ticket: Option<PairingTicket>,
    pin: Option<String>,
    fingerprint: Option<[u8; 32]>,
    save: bool,
    auto_yes: bool,
) -> Result<(), Box<dyn Error>> {
    let addr = match (connect, &ticket) {
        (Some(text), _) => PeerAddr::from_str(text)?,
        (None, Some(ticket)) => ticket.addr.clone(),
        (None, None) => return Err("pair needs an address, --pin or --qr".into()),
    };

    let mut options = PairClientOptions::new(device_name.to_owned());
    if let Some(ticket) = &ticket {
        options.token = Some(ticket.token);
        options.expected_fingerprint = Some(ticket.fingerprint);
    } else {
        options.pin = pin;
    }
    if let Some(fingerprint) = fingerprint {
        options.expected_fingerprint = Some(fingerprint);
    }
    if options.pin.is_none() && options.token.is_none() {
        return Err("pairing needs --pin <6 digits> or --qr <link>".into());
    }
    options.trust = trust_lookup(Arc::clone(store));
    options.confirm = sas_confirm(auto_yes);

    let runtime = runtime()?;
    let peer = runtime.block_on(pair_connect_timeout(&addr, identity, options))?;
    finish_pairing(store, &peer, save, store_path)
}

fn finish_pairing(
    store: &Arc<Mutex<TrustStore>>,
    peer: &PairedPeer,
    save: bool,
    store_path: &Path,
) -> Result<(), Box<dyn Error>> {
    println!();
    println!("paired with {} ({})", peer.name, hex_device(peer.device_id));
    println!("fingerprint: {}", hex_fingerprint(peer.fingerprint));
    println!("SAS: {}", format_sas(peer.sas));
    println!(
        "trust: {}",
        match peer.trust {
            PairTrust::Known => "known device",
            PairTrust::New => "new device",
            PairTrust::Changed { .. } => "changed fingerprint",
        }
    );

    if save {
        let store = store.lock().map_err(|_| "trust store lock is poisoned")?;
        let existing = store.get(peer.device_id)?;
        let now = now_unix();
        let mut device = TrustedDevice::new(
            peer.device_id,
            peer.name.clone(),
            platform_label(peer.platform),
            peer.fingerprint,
            now,
        );
        device.last_seen = Some(now);
        device.auto_accept = existing.is_some_and(|device| device.auto_accept);
        store.upsert(&device)?;
        println!("saved to: {}", store_path.display());
    } else {
        println!("not saved (--no-save)");
    }
    Ok(())
}

fn run_discover(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_discover_help();
        return Ok(());
    }

    let mut seconds = 5_u64;
    let mut port = DEFAULT_PORT;
    let mut device_name = default_device_name();
    let mut identity_path = default_identity_path();

    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--seconds" | "--timeout" => {
                seconds = next_value(args, &mut index, "--seconds")?.parse()?;
            }
            "--port" => port = next_value(args, &mut index, "--port")?.parse()?,
            "--name" => device_name = next_value(args, &mut index, "--name")?,
            "--identity" => {
                identity_path = PathBuf::from(next_value(args, &mut index, "--identity")?)
            }
            flag if flag.starts_with('-') => return Err(unknown_flag(flag)),
            other => return Err(format!("unexpected argument: {other}").into()),
        }
        index += 1;
    }
    if seconds == 0 {
        return Err("--seconds must be greater than zero".into());
    }

    let identity = Identity::load_or_create(&identity_path)?;
    let announcement = Announcement::new(&identity, device_name, local_platform(), port);
    let runtime = runtime()?;
    let peers = runtime.block_on(async {
        let mut session = DiscoverySession::start(Some(announcement)).await;
        let warnings = session.warnings().to_vec();
        for warning in warnings {
            eprintln!("warning: {warning}");
        }
        session.run(Duration::from_secs(seconds)).await
    });

    println!("identity: {}", hex_fingerprint(identity.fingerprint()));
    if peers.is_empty() {
        println!("no peers found in {seconds}s");
        return Ok(());
    }
    println!("found {} peer(s):", peers.len());
    for peer in peers {
        let addr = peer
            .addr()
            .map_or_else(|| "unknown address".to_owned(), |addr| addr.to_string());
        println!(
            "  {}  {}  {}  id={}",
            peer.name,
            addr,
            platform_label(peer.platform),
            hex_device(peer.device_id)
        );
        if let Some(fingerprint) = peer.fingerprint_hex() {
            println!("    fingerprint: {fingerprint}");
        }
    }
    Ok(())
}

fn run_trusted(args: &[String]) -> Result<(), Box<dyn Error>> {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_trusted_help();
        return Ok(());
    }

    let mut store_path: Option<PathBuf> = None;
    let mut positionals: Vec<String> = Vec::new();
    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--store" => {
                store_path = Some(PathBuf::from(next_value(args, &mut index, "--store")?));
            }
            flag if flag.starts_with('-') => return Err(unknown_flag(flag)),
            value => positionals.push(value.to_owned()),
        }
        index += 1;
    }

    let identity_path = default_identity_path();
    let store_path = store_path.unwrap_or_else(|| default_store_path(&identity_path));
    let store = TrustStore::open(&store_path)?;
    match positionals.as_slice() {
        [] => list_trusted(&store, &store_path)?,
        [action] if action == "list" => list_trusted(&store, &store_path)?,
        [action, id] if action == "remove" || action == "unpair" => {
            let id = parse_device_id(id)?;
            if store.remove(id)? {
                println!("removed {}", hex_device(id));
            } else {
                return Err(format!("no trusted device {}", hex_device(id)).into());
            }
        }
        [action, id, state] if action == "auto" && (state == "on" || state == "off") => {
            let id = parse_device_id(id)?;
            if store.set_auto_accept(id, state == "on")? {
                println!("auto-accept for {} is {}", hex_device(id), state);
            } else {
                return Err(format!("no trusted device {}", hex_device(id)).into());
            }
        }
        _ => return Err("usage: trusted [list|remove <id>|auto <id> on|off]".into()),
    }
    Ok(())
}

fn list_trusted(store: &TrustStore, store_path: &Path) -> Result<(), Box<dyn Error>> {
    let devices = store.list()?;
    if devices.is_empty() {
        println!("no trusted devices in {}", store_path.display());
        return Ok(());
    }
    println!("{} trusted device(s):", devices.len());
    for device in devices {
        println!(
            "  {}  {:<20}  {:<8}  auto={}  fp={}",
            hex_device(device.device_id),
            device.name,
            device.platform,
            device.auto_accept,
            hex_fingerprint(device.fingerprint)
        );
    }
    Ok(())
}

fn trust_lookup(store: Arc<Mutex<TrustStore>>) -> TrustLookup {
    Arc::new(move |device_id, fingerprint| {
        let Ok(store) = store.lock() else {
            return PairTrust::New;
        };
        match store.check(device_id, fingerprint) {
            Ok(TrustVerdict::Trusted) => PairTrust::Known,
            Ok(TrustVerdict::Changed { stored }) => PairTrust::Changed { stored },
            Ok(TrustVerdict::Unknown) | Err(_) => PairTrust::New,
        }
    })
}

fn sas_confirm(auto_yes: bool) -> SasConfirm {
    Arc::new(move |sas| {
        println!("SAS: {}", format_sas(sas));
        if auto_yes {
            return true;
        }
        print!("does the other device show the same code? [y/N] ");
        let _ = std::io::stdout().flush();
        let mut line = String::new();
        std::io::stdin().read_line(&mut line).is_ok()
            && matches!(line.trim().to_ascii_lowercase().as_str(), "y" | "yes")
    })
}

fn reachable_host() -> String {
    sparkdrop_net::local_addresses()
        .into_iter()
        .find(|addr| !addr.is_loopback())
        .unwrap_or(IpAddr::V4(Ipv4Addr::LOCALHOST))
        .to_string()
}

fn default_store_path(identity_path: &Path) -> PathBuf {
    if let Some(path) = env::var_os("SPARKDROP_STORE") {
        return PathBuf::from(path);
    }
    identity_path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .map_or_else(
            || PathBuf::from("sparkdrop.sqlite3"),
            |parent| parent.join("sparkdrop.sqlite3"),
        )
}

fn parse_device_id(input: &str) -> Result<[u8; 16], Box<dyn Error>> {
    let cleaned: String = input
        .chars()
        .filter(|character| !matches!(character, ':' | ' ' | '-' | '_'))
        .collect();
    if cleaned.len() != 32 {
        return Err(format!("device id must be 32 hex characters, got {}", cleaned.len()).into());
    }
    let mut out = [0_u8; 16];
    for (index, byte) in out.iter_mut().enumerate() {
        let start = index * 2;
        *byte = u8::from_str_radix(&cleaned[start..start + 2], 16)
            .map_err(|_| "device id is not hexadecimal")?;
    }
    Ok(out)
}

fn hex_device(id: [u8; 16]) -> String {
    let mut out = String::with_capacity(32);
    for byte in id {
        out.push_str(&format!("{byte:02x}"));
    }
    out
}

fn platform_label(platform: Platform) -> &'static str {
    match platform {
        Platform::Windows => "windows",
        Platform::Macos => "macos",
        Platform::Android => "android",
        Platform::Ios => "ios",
        Platform::Unknown => "unknown",
    }
}

fn local_platform() -> Platform {
    if cfg!(target_os = "windows") {
        Platform::Windows
    } else if cfg!(target_os = "macos") {
        Platform::Macos
    } else if cfg!(target_os = "android") {
        Platform::Android
    } else if cfg!(target_os = "ios") {
        Platform::Ios
    } else {
        Platform::Unknown
    }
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
    env::var("SPARKDROP_DEVICE_NAME")
        .ok()
        .or_else(|| env::var("COMPUTERNAME").ok())
        .or_else(|| env::var("HOSTNAME").ok())
        .filter(|name| !name.trim().is_empty())
        .unwrap_or_else(|| "SparkDrop device".to_owned())
}

fn default_identity_path() -> PathBuf {
    if let Some(path) = env::var_os("SPARKDROP_IDENTITY") {
        return PathBuf::from(path);
    }

    #[cfg(target_os = "windows")]
    if let Some(app_data) = env::var_os("APPDATA") {
        return PathBuf::from(app_data)
            .join("SparkDrop")
            .join("identity.bin");
    }

    #[cfg(target_os = "macos")]
    if let Some(home) = env::var_os("HOME") {
        return PathBuf::from(home)
            .join("Library")
            .join("Application Support")
            .join("SparkDrop")
            .join("identity.bin");
    }

    #[cfg(all(unix, not(target_os = "macos")))]
    {
        if let Some(data_home) = env::var_os("XDG_DATA_HOME") {
            return PathBuf::from(data_home)
                .join("sparkdrop")
                .join("identity.bin");
        }
        if let Some(home) = env::var_os("HOME") {
            return PathBuf::from(home)
                .join(".local")
                .join("share")
                .join("sparkdrop")
                .join("identity.bin");
        }
    }

    PathBuf::from("sparkdrop-identity.bin")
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
        "sparkdrop nettest {}

Raw TCP throughput baseline. Start the server first, then point the
client at its address.

Usage:
  sparkdrop nettest --server [--port {DEFAULT_PORT}]
  sparkdrop nettest --client <host:port> [--seconds {DEFAULT_SECONDS}]

Examples:
  sparkdrop nettest --server
  sparkdrop nettest --client 192.168.1.20:47200 --seconds 30",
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
