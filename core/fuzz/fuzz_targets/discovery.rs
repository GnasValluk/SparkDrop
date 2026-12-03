#![no_main]

use libfuzzer_sys::fuzz_target;
use sparkdrop_net::Announcement;

fuzz_target!(|data: &[u8]| {
    let _ = Announcement::decode(data);
});
