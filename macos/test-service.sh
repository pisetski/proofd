#!/usr/bin/env bash
set -euo pipefail

# End-to-end smoke test for the installed "Proofread Clipboard" service, which must leave the
# focus where it was. The clipboard is put back.
# Needs a logged-in GUI session, an installed app (make install) and a
# working provider in ~/.config/proofd/config.toml, so it is not part of CI.

APP_PATH="${APP_PATH:-$HOME/Applications/proofd.app}"
SERVICE_LOG="$HOME/Library/Logs/proofd-service.log"
INPUT="${1:-this are a sentense with erors}"
PBS=/System/Library/CoreServices/pbs

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMPDIR="$(mktemp -d /tmp/proofd-test.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

pass() { echo "ok   $*"; }
fail() {
    echo "FAIL $*" >&2
    exit 1
}

[[ -d "$APP_PATH" ]] || fail "$APP_PATH not installed; run: make install"
pass "app installed at $APP_PATH"

# Registration: pbs must route the menu item to this bundle with the plist's selector.
# Entries are back to back, so take the closest NSBundlePath before the menu item
# and the NSMessage right after it.
DUMP="$("$PBS" -dump_pboard)"
grep -q 'default = "Proofread Clipboard"' <<<"$DUMP" ||
    fail "'Proofread Clipboard' not registered with pbs; run: $PBS -update"
REGISTERED_PATH="$(grep -B6 'default = "Proofread Clipboard"' <<<"$DUMP" |
    sed -n 's/.*NSBundlePath = "\(.*\)";/\1/p' | tail -1)"
ENTRY="$(grep -A3 'default = "Proofread Clipboard"' <<<"$DUMP")"
[[ "$REGISTERED_PATH" == "$APP_PATH" ]] ||
    fail "service registered for '$REGISTERED_PATH', expected '$APP_PATH' (stale copy?)"
EXPECTED_MESSAGE="$(/usr/libexec/PlistBuddy -c 'Print :NSServices:0:NSMessage' "$APP_PATH/Contents/Info.plist")"
grep -q "NSMessage = \"\{0,1\}$EXPECTED_MESSAGE\"\{0,1\};" <<<"$ENTRY" ||
    fail "pbs has a stale NSMessage (installed plist says '$EXPECTED_MESSAGE'); run: $PBS -update"
pass "registered with pbs (NSMessage=$EXPECTED_MESSAGE)"

clang -fobjc-arc -framework AppKit "$SCRIPT_DIR/tests/perform_clipboard_service.m" -o "$TMPDIR/perform_clipboard_service"

touch "$SERVICE_LOG"
LOG_OFFSET=$(($(wc -c <"$SERVICE_LOG") + 1))
START="$(date '+%Y-%m-%d %H:%M:%S')"

set +e
OUTPUT="$("$TMPDIR/perform_clipboard_service" "$INPUT")"
STATUS=$?
set -e
if [[ $STATUS -ne 0 ]]; then
    echo "AppKit messages from the service host:" >&2
    /usr/bin/log show --style compact --start "$START" \
        --predicate 'process == "proofd-service-host" AND sender == "AppKit" AND NOT category IN {"Appearance", "AutomaticTermination", "StateRestoration"}' >&2 || true
    echo "service log:" >&2
    tail -c +"$LOG_OFFSET" "$SERVICE_LOG" >&2
    [[ $STATUS -eq 3 ]] && fail "the app lost the focus during Proofread Clipboard, so ⌘V would miss it"
    fail "the clipboard was not proofread (exit $STATUS): '$OUTPUT'"
fi
pass "proofread the clipboard and kept the focus: '$INPUT' -> '$OUTPUT'"
