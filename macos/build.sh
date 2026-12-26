#!/usr/bin/env bash
set -euo pipefail

# Builds proofd.app (into $1, default .): the Objective-C Services host and the
# Rust proofd it runs, both in Contents/MacOS.

APP_NAME="proofd.app"
OUT_DIR="${1:-.}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

# tests/service_bundle.rs passes the proofd it already has.
if [[ -z "${PROOFD_BIN:-}" ]]; then
    (cd "$REPO_ROOT" && cargo build --release --bin proofd)
    PROOFD_BIN="$REPO_ROOT/target/release/proofd"
fi

BUILD_DIR="$(mktemp -d /tmp/proofd-build.XXXXXX)"
trap 'rm -rf "$BUILD_DIR"' EXIT

APP="$BUILD_DIR/$APP_NAME"
BIN_DIR="$APP/Contents/MacOS"
mkdir -p "$BIN_DIR"

clang "$SCRIPT_DIR"/*.m \
    -o "$BIN_DIR/proofd-service-host" \
    -framework AppKit \
    -framework Foundation \
    -framework Symbols \
    -fobjc-arc \
    -Wall \
    -mmacosx-version-min=14.0
cp "$PROOFD_BIN" "$BIN_DIR/proofd"
cp "$SCRIPT_DIR/Info.plist" "$APP/Contents/Info.plist"

codesign --sign - --force "$BIN_DIR/proofd"
codesign --sign - --force "$APP"

mkdir -p "$OUT_DIR"
DEST="$OUT_DIR/$APP_NAME"
rm -rf "$DEST"
mv "$APP" "$DEST"

echo "Built $DEST"
