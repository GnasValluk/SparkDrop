#![no_main]

use libfuzzer_sys::fuzz_target;
use sparkdrop_proto::Frame;

fuzz_target!(|data: &[u8]| {
    let _ = Frame::parse(data);
});
