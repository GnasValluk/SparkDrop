//! `meshgate` CLI: a thin harness for protocol tests and throughput baselines.
//!
//! Today it ships `nettest`, the raw-TCP reference used to calibrate KPI
//! percentages in `docs/benchmarks.md`. Transfer commands arrive with M1.

use std::{
    error::Error,
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    process::ExitCode,
    str::FromStr,
    time::{Duration, Instant},
};

use meshgate_net::{DEFAULT_PORT, PeerAddr};

const BUFFER_SIZE: usize = 1024 * 1024;
const DEFAULT_SECONDS: u64 = 10;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("nettest") => nettest(&args[1..]),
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
  meshgate --version

nettest measures raw TCP throughput between two machines. Run the
server on one device and the client on the other.",
        env!("CARGO_PKG_VERSION")
    );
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
