#!/usr/bin/env bash
# Installs proofd.app to ~/Applications, links its proofd CLI into ~/.local/bin,
# starts it at login and turns on its services in the Services menu. Asks which model to use unless there is
# a config already. Safe to re-run to update.
# Downloads the latest release, or builds this checkout when given --from-source.
set -euo pipefail

APP_PATH="$HOME/Applications/proofd.app"
CLI_LINK="$HOME/.local/bin/proofd"
LOGIN_AGENT="$HOME/Library/LaunchAgents/io.github.pisetski.proofd.plist"
RELEASE_URL="https://github.com/pisetski/proofd/releases/latest/download/proofd-$(uname -m).tar.gz"
SELECTION_SERVICE="io.github.pisetski.proofd - Proofread Selection - proofreadService"
CLIPBOARD_SERVICE="io.github.pisetski.proofd - Proofread Clipboard - proofreadClipboardService"
CONFIG_PATH="$HOME/.config/proofd/config.toml"
LOCAL_SERVER="http://localhost:9931/v1"
LOCAL_MODEL="unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"
LOCAL_MODEL_GUIDE="https://github.com/pisetski/proofd/blob/main/docs/guide.md#set-up-a-local-model"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

build_app() {
    local repo_root
    repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    bash "$repo_root/macos/build.sh" "$(dirname "$APP_PATH")" >/dev/null
}

# curl doesn't quarantine what it downloads, so macOS runs the locally signed app.
download_app() {
    local download_dir
    download_dir="$(mktemp -d /tmp/proofd-download.XXXXXX)"
    trap "rm -rf '$download_dir'" EXIT
    echo "Downloading proofd..."
    curl -fsSL "$RELEASE_URL" -o "$download_dir/proofd.tar.gz"
    tar -xzf "$download_dir/proofd.tar.gz" -C "$download_dir"
    mkdir -p "$(dirname "$APP_PATH")"
    rm -rf "$APP_PATH"
    mv "$download_dir/proofd.app" "$APP_PATH"
}

# The latest release can be older than this script.
app_has_service() {
    grep -qs "<string>$1</string>" "$APP_PATH/Contents/Info.plist"
}

service_has_settings() {
    [[ "$(defaults read pbs NSServicesStatus 2>/dev/null)" == *"\"$1\""* ]]
}

# System Settings keeps the same entry. macOS ignores it unless the switches are booleans or numbers.
turn_on_service() {
    defaults write pbs NSServicesStatus -dict-add "$1" '<dict>
        <key>enabled_context_menu</key><true/>
        <key>enabled_services_menu</key><true/>
        <key>key_equivalent</key><string>'"$2"'</string>
        <key>presentation_modes</key><dict>
            <key>ContextMenu</key><true/>
            <key>ServicesMenu</key><true/>
        </dict>
    </dict>'
}

# The host has to run all the time to notice a double copy.
start_at_login() {
    mkdir -p "$(dirname "$LOGIN_AGENT")" &&
        sed "s|APP_PATH|$APP_PATH|" "$1" >"$LOGIN_AGENT" &&
        { launchctl bootout "gui/$UID/$(basename "$LOGIN_AGENT" .plist)" 2>/dev/null || true; } &&
        launchctl bootstrap "gui/$UID" "$LOGIN_AGENT" 2>/dev/null
}

# Leaves out XDG_CONFIG_HOME: the Services menu doesn't see variables set in a shell.
existing_config() {
    local config
    for config in "$CONFIG_PATH" "$HOME/Library/Application Support/proofd/config.toml"; do
        if [[ -e "$config" || -L "$config" ]]; then echo "$config" && return; fi
    done
    return 1
}

with_tilde() {
    echo "~${1#"$HOME"}"
}

has_terminal() {
    { : </dev/tty; } 2>/dev/null
}

ask_for_provider() {
    local choice
    cat >&2 <<'MENU'

Which model should proofd use?
  1. Local, in llama.cpp (default)
  2. Claude Code
  3. Codex
  4. OpenCode
MENU
    while read -rp "Choice: " choice; do
        case "$choice" in
            "" | 1) echo openai-compat && return ;;
            2) echo claude && return ;;
            3) echo codex && return ;;
            4) echo opencode && return ;;
        esac
    done
    echo >&2
    return 1
}

config_for() {
    case "$1" in
        openai-compat) cat <<CONFIG ;;
provider = "openai-compat"
base_url = "$LOCAL_SERVER"

# Models that reason first can be too slow.
model = "$LOCAL_MODEL"
CONFIG
        claude) cat <<'CONFIG' ;;
provider = "claude"
model = "sonnet"
CONFIG
        opencode) cat <<'CONFIG' ;;
provider = "opencode"
model = "opencode/glm-5.3-flash#low"
CONFIG
        codex) cat <<'CONFIG' ;;
provider = "codex"
model = "gpt-6-luna"
CONFIG
    esac
}

recommended_model_for() {
    case "$1" in
        openai-compat) echo "Qwen3 4B, the recommended local model" ;;
        claude) echo "Claude Sonnet, the recommended Claude model" ;;
        opencode) echo "GLM-5.3 Flash, the recommended OpenCode model" ;;
        codex) echo "GPT-6-Luna, the recommended Codex model" ;;
    esac
}

save_config_for() {
    if mkdir -p "$(dirname "$CONFIG_PATH")" && config_for "$1" >"$CONFIG_PATH"; then
        echo "Using $(recommended_model_for "$1"). To change it, edit $(with_tilde "$CONFIG_PATH")."
    else
        echo "Couldn't save your choice. Put this in $(with_tilde "$CONFIG_PATH"):"
        config_for "$1" | sed 's/^/  /'
    fi
}

local_model_is_served() {
    [[ "$(curl -fs --noproxy '*' --max-time 2 "$LOCAL_SERVER/models")" == *"\"$LOCAL_MODEL\""* ]]
}

set_up_model() {
    local config provider
    if config="$(existing_config)"; then
        echo "Kept your settings in $(with_tilde "$config"). To change the model, edit that file."
        return
    fi

    if has_terminal && provider="$(ask_for_provider </dev/tty 2>/dev/tty)"; then
        save_config_for "$provider"
    else
        provider=openai-compat
        echo "No model chosen, so proofd will use a local one. To change it, edit $(with_tilde "$CONFIG_PATH")."
    fi

    if [[ "$provider" == openai-compat ]]; then
        local_model_is_served || printf '\n%s\n  %s\n' "Next, set up the local model:" "$LOCAL_MODEL_GUIDE"
    elif ! command -v "$provider" >/dev/null; then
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
    echo "Installed $(with_tilde "$APP_PATH") and the proofd command in $(with_tilde "$(dirname "$CLI_LINK")")."

    "$LSREGISTER" -f "$APP_PATH"
    /System/Library/CoreServices/pbs -update

    [[ ":$PATH:" == *":$HOME/.local/bin:"* ]] ||
        echo "Add ~/.local/bin to your PATH to run proofd in the terminal."

    local had_selection_settings=true turned_on_clipboard=false
    if ! service_has_settings "$SELECTION_SERVICE"; then
        had_selection_settings=false
        turn_on_service "$SELECTION_SERVICE" '^$,'
    fi
    if app_has_service "Proofread Clipboard" && ! service_has_settings "$CLIPBOARD_SERVICE"; then
        turned_on_clipboard=true
        turn_on_service "$CLIPBOARD_SERVICE" '^$.'
    fi

    local agent_in_app="$APP_PATH/Contents/Resources/login-agent.plist" is_new_at_login=false
    if [[ -e "$agent_in_app" ]]; then
        [[ -e "$LOGIN_AGENT" ]] || is_new_at_login=true
        if ! start_at_login "$agent_in_app"; then
            is_new_at_login=false
            echo "proofd couldn't start in the background. Allow it in System Settings > General > Login Items."
        fi
    fi

    set_up_model

    echo
    if "$had_selection_settings"; then
        echo "Kept your settings for the Proofread Selection service."
    else
        echo "To proofread, select text and press Control-Shift-Comma."
        echo "To change the shortcut, go to System Settings > Keyboard > Keyboard Shortcuts > Services > Text."
    fi
    if "$turned_on_clipboard"; then
        echo "To keep links and emoji in Slack or Teams, copy the message, press Control-Shift-Period, and paste."
    fi
    if "$is_new_at_login"; then
        echo "Or select the message, hold Command, and press C twice. Check the changes, then press V."
    fi
    if ! "$had_selection_settings" || "$turned_on_clipboard"; then
        echo "Restart open apps first."
    fi
}

main "$@"
