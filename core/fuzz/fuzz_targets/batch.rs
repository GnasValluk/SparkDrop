#![no_main]

use libfuzzer_sys::fuzz_target;
use sparkdrop_proto::decode_batch;

fuzz_target!(|data: &[u8]| {
    let _ = decode_batch(data);
});
