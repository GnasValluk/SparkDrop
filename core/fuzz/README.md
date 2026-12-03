# Fuzz

Parser fuzz targets for `sparkdrop-proto` and `sparkdrop-net`.

`cargo-fuzz`/libFuzzer does not run on Windows. Use Linux, macOS, WSL or the
`fuzz` GitHub workflow:

```bash
rustup toolchain install nightly
cargo install cargo-fuzz --locked
cd core

cargo +nightly fuzz run frame -- -max_total_time=60
cargo +nightly fuzz run control -- -max_total_time=60
cargo +nightly fuzz run batch -- -max_total_time=60
cargo +nightly fuzz run discovery -- -max_total_time=60
cargo +nightly fuzz run pairing -- -max_total_time=60
```

Crashes are written to `core/fuzz/artifacts/<target>/`. Keep the reproducer,
add a regression test to the owning crate, then fix the parser.

The same invariants run everywhere (including Windows) as `proptest` cases in
`sparkdrop-proto/tests/properties.rs` and `sparkdrop-net/tests/parsers.rs`.
