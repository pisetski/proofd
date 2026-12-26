#!/usr/bin/env bash
# Installs proofd.app to ~/Applications, links its proofd CLI into ~/.local/bin and
# turns on the "Proofread Selection" service. Asks which model to use unless there is
# a config already. Safe to re-run to update.
# Downloads the latest release, or builds this checkout when given --from-source.
set -euo pipefail

APP_PATH="$HOME/Applications/proofd.app"
CLI_LINK="$HOME/.local/bin/proofd"
RELEASE_URL="https://github.com/pisetski/proofd/releases/latest/download/proofd-$(uname -m).tar.gz"
SERVICE="io.github.pisetski.proofd - Proofread Selection - proofreadService"
CONFIG_PATH="$HOME/.config/proofd/config.toml"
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

# Leaves out XDG_CONFIG_HOME: the Services menu doesn't see variables set in a shell.
existing_config() {
    local config
    for config in "$CONFIG_PATH" "$HOME/Library/Application Support/proofd/config.toml"; do
        if [[ -e "$config" || -L "$config" ]]; then echo "$config" && return; fi
    done
    return 1
}

has_terminal() {
    { : </dev/tty; } 2>/dev/null
}

ask_for_provider() {
    local choice local_server="in LM Studio"
    if [[ "$(uname -m)" == x86_64 ]]; then local_server="in a server you set up"; fi
    cat >&2 <<MENU

Which model should proofd use?
  1) Local, $local_server (default)
  2) Claude Code
  3) OpenCode
MENU
    while read -rp "Choice [1]: " choice; do
        case "$choice" in
            "" | 1) echo openai-compat && return ;;
            2) echo claude && return ;;
            3) echo opencode && return ;;
        esac
    done
    return 1
}

config_for() {
    case "$1" in
        openai-compat) cat <<'CONFIG' ;;
provider = "openai-compat"
base_url = "http://localhost:1234/v1"

# Models that reason first can be too slow.
model = "qwen/qwen3-4b-2507"
CONFIG
        claude) cat <<'CONFIG' ;;
provider = "claude"
model = "sonnet"
CONFIG
        opencode) cat <<'CONFIG' ;;
provider = "opencode"
model = "opencode/glm-5.3-flash#low"
CONFIG
    esac
}

save_config_for() {
    if mkdir -p "$(dirname "$CONFIG_PATH")" && config_for "$1" >"$CONFIG_PATH"; then
        echo "Saved your choice in $CONFIG_PATH"
    else
        echo "Couldn't save your choice. Put this in $CONFIG_PATH:"
        config_for "$1" | sed 's/^/  /'
    fi
    case "$1" in
        openai-compat) echo "Qwen3 4B is recommended. To use any other local model, change it in that file." ;;
        claude) echo "Claude Sonnet is recommended. To use any other Claude model, change it in that file." ;;
        opencode) echo "GLM-5.3 Flash is recommended. To use any other OpenCode model, change it in that file." ;;
    esac
}

set_up_model() {
    local config provider
    if config="$(existing_config)"; then
        echo "Kept your settings in $config. Edit it to change the model."
        return
    fi

    if ! has_terminal || ! provider="$(ask_for_provider </dev/tty 2>/dev/tty)"; then
        echo "No model chosen, so proofd will use a local server. To change it, edit $CONFIG_PATH."
        return
    fi
    save_config_for "$provider"
    if [[ "$provider" != openai-compat ]] && ! command -v "$provider" >/dev/null; then
        echo "$provider isn't on your PATH. Install it before you use proofd."
    fi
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

    set_up_model
}

main "$@"
