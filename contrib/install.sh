#!/usr/bin/env bash
# Installs proofd.app to ~/Applications, links its proofd CLI into ~/.local/bin and
# turns on the "Proofread Selection" service. Safe to re-run to update.
# Downloads the latest release, or builds this checkout when given --from-source.
set -euo pipefail

APP_PATH="$HOME/Applications/proofd.app"
CLI_LINK="$HOME/.local/bin/proofd"
RELEASE_URL="https://github.com/pisetski/proofd/releases/latest/download/proofd-$(uname -m).tar.gz"
SERVICE="io.github.pisetski.proofd - Proofread Selection - proofreadService"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

build_app() {
    local repo_root
    repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    bash "$repo_root/macos/build.sh" "$(dirname "$APP_PATH")"
}

# curl doesn't quarantine what it downloads, so macOS runs the locally signed app.
download_app() {
    local download_dir
    download_dir="$(mktemp -d /tmp/proofd-download.XXXXXX)"
    trap "rm -rf '$download_dir'" EXIT
    echo "Downloading $RELEASE_URL"
    curl -fsSL "$RELEASE_URL" -o "$download_dir/proofd.tar.gz"
    tar -xzf "$download_dir/proofd.tar.gz" -C "$download_dir"
    mkdir -p "$(dirname "$APP_PATH")"
    rm -rf "$APP_PATH"
    mv "$download_dir/proofd.app" "$APP_PATH"
    echo "Installed $APP_PATH"
}

service_has_settings() {
    [[ "$(defaults read pbs NSServicesStatus 2>/dev/null)" == *"\"$SERVICE\""* ]]
}

# System Settings keeps the same entry. macOS ignores it unless the switches are booleans or numbers.
turn_on_service() {
    defaults write pbs NSServicesStatus -dict-add "$SERVICE" '<dict>
        <key>enabled_context_menu</key><true/>
        <key>enabled_services_menu</key><true/>
        <key>key_equivalent</key><string>^$,</string>
        <key>presentation_modes</key><dict>
            <key>ContextMenu</key><true/>
            <key>ServicesMenu</key><true/>
        </dict>
    </dict>'
}

main() {
    if [[ "${1:-}" == --from-source ]]; then
        build_app
    else
        download_app
    fi

    # A running host keeps serving the old build until it exits.
    pkill -f "$APP_PATH/Contents/MacOS/proofd-service-host" || true

    mkdir -p "$(dirname "$CLI_LINK")"
    ln -sf "$APP_PATH/Contents/MacOS/proofd" "$CLI_LINK"
    echo "Linked $CLI_LINK"

    "$LSREGISTER" -f "$APP_PATH"
    /System/Library/CoreServices/pbs -update

    [[ ":$PATH:" == *":$HOME/.local/bin:"* ]] ||
        echo "Add ~/.local/bin to PATH to run proofd from the terminal."

    if service_has_settings; then
        echo "Kept your settings for Proofread Selection."
    else
        turn_on_service
        echo "Turned on Proofread Selection with the shortcut Control-Shift-Comma."
        echo "Restart open apps to use it there."
    fi
    echo "To turn it on or off or change its shortcut, go to System Settings > Keyboard >"
    echo "Keyboard Shortcuts > Services > Text."
}

main "$@"
