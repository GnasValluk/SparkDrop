#![no_main]

use libfuzzer_sys::fuzz_target;
use sparkdrop_net::{PairingTicket, parse_fingerprint};

fuzz_target!(|data: &[u8]| {
    if let Ok(text) = std::str::from_utf8(data) {
        let _ = PairingTicket::parse(text);
        let _ = parse_fingerprint(text);
    }
});
