//! Property tests for discovery, pairing and address parsers.
//!
//! These complement the `cargo fuzz` targets and run on every platform.

use proptest::prelude::*;
use sparkdrop_net::{Announcement, PairingTicket, parse_fingerprint, parse_peer};

fn arbitrary_text(max: usize) -> impl Strategy<Value = String> {
    prop::collection::vec(prop::char::any(), 0..max).prop_map(|chars| chars.into_iter().collect())
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(512))]

    #[test]
    fn announcement_decode_never_panics(data in prop::collection::vec(any::<u8>(), 0..512)) {
        let _ = Announcement::decode(&data);
    }

    #[test]
    fn pairing_ticket_parse_never_panics(text in arbitrary_text(256)) {
        let _ = PairingTicket::parse(&text);
    }

    #[test]
    fn fingerprint_parse_never_panics(text in arbitrary_text(128)) {
        let _ = parse_fingerprint(&text);
    }

    #[test]
    fn peer_addr_parse_never_panics(text in arbitrary_text(128)) {
        let _ = parse_peer(&text);
    }
}
