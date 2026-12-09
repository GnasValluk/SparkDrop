#!/bin/bash
# Builds the Rust bridge for the iOS SDK in use and writes a universal static
# library to ios/Rust/libsparkdrop_bridge.a. The Runner target links that file
# with -force_load so the symbols are present in the process for
# ExternalLibrary.process().
#
# Run from Xcode or Flutter; no manual step is needed once the Rust targets
# are installed:
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
set -euo pipefail

export PATH="$HOME/.cargo/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"

# Xcode exports SRCROOT; a plain `bash ios/build_rust.sh` from CI does not.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRCROOT="${SRCROOT:-$SCRIPT_DIR}"

if [ "${SPARKDROP_SKIP_RUST:-0}" = "1" ]; then
  echo "note: SPARKDROP_SKIP_RUST=1, keeping the existing Rust library"
  exit 0
fi

CORE_DIR="$SRCROOT/../../core"
OUT_DIR="$SRCROOT/Rust"
OUT_LIB="$OUT_DIR/libsparkdrop_bridge.a"

if [ ! -f "$CORE_DIR/Cargo.toml" ]; then
  echo "error: Rust workspace not found at $CORE_DIR" >&2
  exit 1
fi

case "${PLATFORM_NAME:-iphonesimulator}" in
  iphoneos)
    TARGETS=(aarch64-apple-ios)
    ;;
  iphonesimulator)
    TARGETS=(aarch64-apple-ios-sim x86_64-apple-ios)
    ;;
  *)
    echo "error: unsupported PLATFORM_NAME '$PLATFORM_NAME'" >&2
    exit 1
    ;;
esac

for target in "${TARGETS[@]}"; do
  if ! rustup target list --installed | grep -qx "$target"; then
    echo "error: Rust target $target is not installed." >&2
    echo "       rustup target add $target" >&2
    exit 1
  fi
done

mkdir -p "$OUT_DIR"
ARCHIVES=()
for target in "${TARGETS[@]}"; do
  echo "Building sparkdrop-bridge for $target"
  cargo build \
    --manifest-path "$CORE_DIR/Cargo.toml" \
    --package sparkdrop-bridge \
    --release \
    --target "$target"
  ARCHIVES+=("$CORE_DIR/target/$target/release/libsparkdrop_bridge.a")
done

if [ "${#ARCHIVES[@]}" -eq 1 ]; then
  cp "${ARCHIVES[0]}" "$OUT_LIB"
else
  lipo -create "${ARCHIVES[@]}" -output "$OUT_LIB"
fi

echo "Wrote $OUT_LIB"
