//! Property tests for the wire-format parsers.
//!
//! The fuzz targets in `core/fuzz` run under `cargo fuzz` on Linux. These
//! properties keep the same invariants in the normal test suite on every
//! platform: arbitrary bytes must never panic, and valid values must survive a
//! round trip.

use proptest::prelude::*;
use sparkdrop_proto::{
    BatchEntry, ControlMessage, Frame, FrameHeader, FrameType, decode_batch, encode_batch,
};

fn arbitrary_bytes(max: usize) -> impl Strategy<Value = Vec<u8>> {
    prop::collection::vec(any::<u8>(), 0..max)
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(512))]

    #[test]
    fn frame_header_parse_never_panics(data in arbitrary_bytes(64)) {
        let _ = FrameHeader::parse(&data);
    }

    #[test]
    fn frame_parse_never_panics(data in arbitrary_bytes(4096)) {
        let _ = Frame::parse(&data);
    }

    #[test]
    fn control_decode_never_panics(data in arbitrary_bytes(1024)) {
        let _ = ControlMessage::decode(&data);
    }

    #[test]
    fn batch_decode_never_panics(data in arbitrary_bytes(8192)) {
        let _ = decode_batch(&data);
    }

    #[test]
    fn frame_roundtrip(
        kind in 1_u8..=0x0E,
        flags in any::<u8>(),
        file_id in any::<u32>(),
        offset in any::<u64>(),
        payload in arbitrary_bytes(2048),
    ) {
        let frame = Frame::new(
            FrameType::from_u8(kind).expect("known frame type"),
            flags,
            file_id,
            offset,
            payload,
        )
        .expect("payload within limit");
        let bytes = frame.to_bytes();
        prop_assert_eq!(&Frame::parse(&bytes).expect("parse own bytes"), &frame);
    }

    #[test]
    fn batch_roundtrip(
        entries in prop::collection::vec(
            (any::<u32>(), prop::collection::vec(any::<u8>(), 0..32), prop::array::uniform32(any::<u8>())),
            0..8,
        )
    ) {
        let mut data = Vec::new();
        let mut batch_entries = Vec::new();
        for (file_id, file_data, hash) in entries {
            batch_entries.push(BatchEntry {
                file_id,
                len: file_data.len() as u32,
                hash,
            });
            data.extend_from_slice(&file_data);
        }
        let encoded = encode_batch(&batch_entries, &data).expect("encode");
        let (decoded_entries, decoded_data) = decode_batch(&encoded).expect("decode");
        prop_assert_eq!(decoded_entries, batch_entries);
        prop_assert_eq!(decoded_data, data.as_slice());
    }
}
