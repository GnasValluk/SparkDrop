#![no_main]

use libfuzzer_sys::fuzz_target;
use sparkdrop_proto::ControlMessage;

fuzz_target!(|data: &[u8]| {
    let _ = ControlMessage::decode(data);
});
