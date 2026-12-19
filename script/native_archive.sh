#!/bin/bash
# Build one slice per Xcode architecture, or just the local one for the CLI build.
set -euo pipefail
cd "$(dirname "$0")/../NativeArchive"
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.0}"
export CARGO_TARGET_DIR="$PWD/target"
slices=()
for arch in ${ARCHS:-$(uname -m)}; do
    case "$arch" in
        arm64) triple=aarch64-apple-darwin ;;
        x86_64) triple=x86_64-apple-darwin ;;
        *) echo "Unsupported architecture $arch" >&2; exit 1 ;;
    esac
    cargo build --release --locked --target "$triple"
    slices+=("target/$triple/release/libquickdoc_archive.a")
done
mkdir -p ../build/native
lipo -create "${slices[@]}" -output ../build/native/libquickdoc_archive.a
