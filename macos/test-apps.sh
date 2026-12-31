#!/usr/bin/env bash
set -euo pipefail

# Proofreads in the real Notes, TextEdit and Safari of a throwaway macOS VM. A script stands in
# for the model. This Mac's clipboard, apps and installed proofd are never touched.
# "more" downloads Excel, VS Code and Chrome into the VM and tests those instead. Apart from it,
# only "setup" downloads anything.

DEFAULT_IMAGE="ghcr.io/cirruslabs/macos-tahoe-base@sha256:f747a1980f560701c3f91ea5559371df4d12d2ff78a4b0bf34ba2d48135bb51a"
MACOS_IMAGE="${MACOS_IMAGE:-$DEFAULT_IMAGE}"
CLEAN_VM="$(basename "$MACOS_IMAGE" | tr '@:' '--' | cut -c1-38)"
TART_URL="https://github.com/openai/tart/releases/download/2.43.0/tart.tar.gz"
TART_SHA256="5816bc7d7c292bea1255a0f6a394d3765b07fe776ed899cf8e8de4459a2c1411"
TART_DIR="$HOME/.local/share/tart"
TART="$TART_DIR/tart.app/Contents/MacOS/tart"
SECONDS_TO_BOOT=180
GB_FOR_SETUP=40

# Otherwise Tart deletes other cached images when the disk is nearly full.
export TART_NO_AUTO_PRUNE=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fail() {
    echo "FAIL $*" >&2
    exit 1
}

make_command() {
    local image=""
    [[ "$MACOS_IMAGE" == "$DEFAULT_IMAGE" ]] || image=" MACOS_IMAGE=$MACOS_IMAGE"
    echo "make $1$image"
}

has_clean_vm() {
    [[ -x "$TART" ]] && "$TART" get "$CLEAN_VM" >/dev/null 2>&1
}

set_up() {
    [[ "$(uname -m)" == arm64 ]] || fail "macOS runs in a VM only on Apple silicon"
    (($(sw_vers -productVersion | cut -d. -f1) >= 14)) || fail "Tart runs commands in a VM only on macOS 14 or later"
    local free_gb
    free_gb=$(($(df -Pk "${TART_HOME:-$HOME}" | awk 'NR == 2 { print $4 }') * 1024 / 1000000000))
    has_clean_vm || ((free_gb >= GB_FOR_SETUP)) || fail "setup needs $GB_FOR_SETUP GB of free disk space, and there is $free_gb GB"
    if [[ ! -x "$TART" ]]; then
        echo "Downloading Tart (24 MB) to $TART_DIR"
        TMPDIR="$(mktemp -d /tmp/proofd-tart.XXXXXX)"
        trap 'rm -rf "$TMPDIR"' EXIT
        curl -fsSL "$TART_URL" -o "$TMPDIR/tart.tar.gz"
        echo "$TART_SHA256  $TMPDIR/tart.tar.gz" | shasum -a 256 -c --quiet || fail "Tart's checksum is wrong"
        mkdir -p "$TART_DIR"
        tar -xzf "$TMPDIR/tart.tar.gz" -C "$TART_DIR" tart.app
    fi
    if ! has_clean_vm; then
        echo "Downloading macOS (about 27 GB, 33 GB on disk) to ${TART_HOME:-$HOME/.tart}, unless it's there already"
        "$TART" clone "$MACOS_IMAGE" "$CLEAN_VM"
    fi
    echo "Ready. Run: $(make_command test-apps)"
}

in_vm() {
    "$TART" exec "$VM" "$@"
}

clean_up() {
    trap '' INT TERM HUP
    kill -KILL $(jobs -p) 2>/dev/null || true
    wait 2>/dev/null || true
    "$TART" delete "$VM" 2>/dev/null || true
    rm -rf "$TMPDIR"
    rmdir "$SCREENSHOTS" 2>/dev/null || true
}

wait_for_desktop() {
    local deadline=$((SECONDS + SECONDS_TO_BOOT))
    until in_vm pgrep -qx Dock 2>"$TMPDIR/exec.log"; do
        kill -0 "$VM_PID" 2>/dev/null || fail "the VM stopped: $(cat "$TMPDIR/tart.log")"
        ((SECONDS < deadline)) || fail "the VM wasn't ready in $SECONDS_TO_BOOT seconds: $(cat "$TMPDIR/exec.log")"
        sleep 1
    done
}

install_more_apps() {
    echo "Downloading Excel, VS Code and Chrome (1.9 GB) into the VM"
    in_vm bash -euo pipefail -c '
        cd "$(mktemp -d)"
        curl -fsSL "https://go.microsoft.com/fwlink/?linkid=525135" -o excel.pkg
        curl -fsSL "https://update.code.visualstudio.com/latest/darwin-arm64/stable" -o code.zip
        curl -fsSL "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg" -o chrome.dmg

        sudo installer -pkg excel.pkg -target / >/dev/null
        ditto -xk code.zip /Applications
        hdiutil attach -quiet -nobrowse -mountpoint chrome chrome.dmg
        ditto "chrome/Google Chrome.app" "/Applications/Google Chrome.app"
        hdiutil detach -quiet chrome
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister /Applications/*.app

        # Otherwise its window comes up in front of Excel.
        sudo rm -rf "/Library/Application Support/Microsoft/MAU2.0"
        pkill -x "Microsoft AutoUpdate" || true

        # Otherwise VS Code starts with a welcome.
        mkdir -p "$HOME/Library/Application Support/Code/User"
        echo "{\"chat.disableAIFeatures\": true}" >"$HOME/Library/Application Support/Code/User/settings.json"
    '
}

run_tests() {
    local suite="$1"
    has_clean_vm || fail "Tart or its clean macOS VM is missing. It takes about 27 GB to download; to do that, run: $(make_command test-apps-setup)"

    VM="proofd-test-apps-$$"
    TMPDIR="$(mktemp -d /tmp/proofd-test.XXXXXX)"
    SCREENSHOTS="$(mktemp -d /tmp/proofd-screenshots.XXXXXX)"
    trap clean_up EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP

    mkdir "$TMPDIR/files"
    PROOFD_BIN="$SCRIPT_DIR/tests/apps/proofd" bash "$SCRIPT_DIR/build.sh" "$TMPDIR/files" >/dev/null
    clang -fobjc-arc -framework AppKit "$SCRIPT_DIR/tests/apps/proofread_in_apps.m" -o "$TMPDIR/files/proofread_in_apps"
    cp "$SCRIPT_DIR/tests/apps/"{page.html,workbook.xml} "$TMPDIR/files"

    "$TART" clone "$CLEAN_VM" "$VM"
    "$TART" run "$VM" --no-graphics --no-clipboard --no-audio >"$TMPDIR/tart.log" 2>&1 &
    VM_PID=$!
    wait_for_desktop
    echo "ok   started macOS $(in_vm sw_vers -productVersion) in a VM"

    # Otherwise macOS fixes the typos as they are typed.
    for setting in SpellingCorrection Capitalization InlinePrediction; do
        in_vm defaults write -g "NSAutomatic${setting}Enabled" -bool false
    done
    in_vm mkdir /tmp/proofd "$SCREENSHOTS"
    tar -c -C "$TMPDIR/files" . | "$TART" exec -i "$VM" tar -x -C /tmp/proofd
    in_vm open /tmp/proofd/proofd.app
    [[ "$suite" != more ]] || install_more_apps

    # Waiting for a background command, unlike running it, ends as soon as a signal comes.
    local status=0
    in_vm /tmp/proofd/proofread_in_apps "$SCREENSHOTS" /tmp/proofd "$suite" &
    wait $! || status=$?
    in_vm tar -c -C "$SCREENSHOTS" . | tar -x -C "$SCREENSHOTS"
    exit "$status"
}

case "${1:-}" in
    setup) set_up ;;
    *) run_tests "${1:-}" ;;
esac
