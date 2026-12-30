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
mkdir -p "$BIN_DIR" "$APP/Contents/Resources"

clang "$SCRIPT_DIR"/*.m \
    -o "$BIN_DIR/proofd-service-host" \
    -framework AppKit \
    -framework Foundation \
    -framework QuartzCore \
    -fobjc-arc \
    -Wall \
    -mmacosx-version-min=13.0
cp "$PROOFD_BIN" "$BIN_DIR/proofd"
cp "$SCRIPT_DIR/Info.plist" "$APP/Contents/Info.plist"
cp "$SCRIPT_DIR/login-agent.plist" "$APP/Contents/Resources/login-agent.plist"

# codesign reports every signature it replaces, even when all is well.
sign() {
    local output
    output="$(codesign --sign - --force "$1" 2>&1)" || { echo "$output" >&2; return 1; }
}
sign "$BIN_DIR/proofd"
sign "$APP"

mkdir -p "$OUT_DIR"
DEST="$OUT_DIR/$APP_NAME"
rm -rf "$DEST"
mv "$APP" "$DEST"

echo "Built $DEST"
