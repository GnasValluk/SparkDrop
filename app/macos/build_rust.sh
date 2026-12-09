#!/bin/bash
# Builds sparkdrop-bridge as a dylib for every architecture Xcode is building
# and copies the universal binary next to the Runner executable. NodeService
# loads it with ExternalLibrary.open() at runtime.
#
# Installed targets needed:
#   rustup target add aarch64-apple-darwin x86_64-apple-darwin
set -euo pipefail

export PATH="$HOME/.cargo/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"

# Xcode exports SRCROOT; a plain `bash macos/build_rust.sh` from CI does not.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRCROOT="${SRCROOT:-$SCRIPT_DIR}"

if [ "${SPARKDROP_SKIP_RUST:-0}" = "1" ]; then
  echo "note: SPARKDROP_SKIP_RUST=1, keeping the existing Rust library"
  exit 0
fi

CORE_DIR="$SRCROOT/../../core"
if [ ! -f "$CORE_DIR/Cargo.toml" ]; then
  echo "error: Rust workspace not found at $CORE_DIR" >&2
  exit 1
fi

# Xcode exports ARCHS as a space separated list. Flutter builds one arch on
# most machines, but a universal release passes both.
read -r -a REQUESTED <<<"${ARCHS:-$(uname -m)}"
TARGETS=()
for arch in "${REQUESTED[@]}"; do
  case "$arch" in
    arm64) TARGETS+=(aarch64-apple-darwin) ;;
    x86_64) TARGETS+=(x86_64-apple-darwin) ;;
    *) echo "error: unsupported macOS arch '$arch'" >&2; exit 1 ;;
  esac
done

for target in "${TARGETS[@]}"; do
  if ! rustup target list --installed | grep -qx "$target"; then
    echo "error: Rust target $target is not installed." >&2
    echo "       rustup target add $target" >&2
    exit 1
  fi
done

ARCHIVES=()
for target in "${TARGETS[@]}"; do
  echo "Building sparkdrop-bridge for $target"
  cargo build \
    --manifest-path "$CORE_DIR/Cargo.toml" \
    --package sparkdrop-bridge \
    --release \
    --target "$target"
  ARCHIVES+=("$CORE_DIR/target/$target/release/libsparkdrop_bridge.dylib")
done

DEST_DIR="${TARGET_BUILD_DIR:?TARGET_BUILD_DIR is not set}/${EXECUTABLE_FOLDER_PATH:?EXECUTABLE_FOLDER_PATH is not set}"
mkdir -p "$DEST_DIR"
DEST="$DEST_DIR/sparkdrop_bridge.dylib"

if [ "${#ARCHIVES[@]}" -eq 1 ]; then
  cp "${ARCHIVES[0]}" "$DEST"
else
  lipo -create "${ARCHIVES[@]}" -output "$DEST"
fi

# ld64 ad-hoc signs arm64 binaries, but re-sign explicitly so the copy stays
# loadable and the outer bundle can seal it.
codesign --force --sign - "$DEST" >/dev/null 2>&1 || true

echo "Wrote $DEST"
