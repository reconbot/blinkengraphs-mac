#!/usr/bin/env bash
# Builds the command line (docs/adr/0021) into an app: one file for every architecture named.
# Xcode runs it as a build phase, before it signs the app; it also runs by hand.
# Usage: build-cli.sh <output file> <version> <arm64|x86_64> ...
set -euo pipefail
out=$1 version=$2
shift 2
cd "$(dirname "$0")/../CLI"
command -v cargo >/dev/null || { echo "error: the command line needs Rust: https://rustup.rs"; exit 1; }
export BLINKENGRAPHS_VERSION=$version MACOSX_DEPLOYMENT_TARGET=26.0
built=()
for arch in "$@"; do
  target=${arch/arm64/aarch64}-apple-darwin
  rustup target add "$target"
  cargo build --locked --release --target "$target"
  built+=("target/$target/release/blinkengraphs")
done
mkdir -p "$(dirname "$out")"
lipo -create "${built[@]}" -output "$out"
# lipo leaves the Intel half unsigned. A release is signed again, by scripts/sign-app.sh.
codesign --force --sign - "$out"
