SERVICE_LOG := $(HOME)/Library/Logs/proofd-service.log
SERVICE_LOG_PREDICATE := process == "proofd-service-host" AND (messageType == error OR messageType == fault OR (sender == "AppKit" AND NOT category IN {"Appearance", "AutomaticTermination", "StateRestoration"}))

APP_PATH := $(HOME)/Applications/proofd.app
CLI_LINK := $(HOME)/.local/bin/proofd
LOGIN_AGENT := $(HOME)/Library/LaunchAgents/io.github.pisetski.proofd.plist
CACHE_DIR := $(HOME)/Library/Caches/proofd
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: build install uninstall logs clear-logs test-service test-apps-setup test-apps

build:
	cargo build --release

install:
	@bash contrib/install.sh --from-source

# Config and logs stay; remove ~/.config/proofd and $(SERVICE_LOG) by hand if wanted.
uninstall:
	launchctl bootout "gui/$$(id -u)/io.github.pisetski.proofd" 2>/dev/null || true
	rm -f "$(LOGIN_AGENT)"
	pkill -f "$(APP_PATH)/Contents/MacOS/proofd-service-host" || true
	"$(LSREGISTER)" -u "$(APP_PATH)" || true
	rm -rf "$(APP_PATH)" "$(CACHE_DIR)"
	[ ! -L "$(CLI_LINK)" ] || rm "$(CLI_LINK)"
	/System/Library/CoreServices/pbs -update

clear-logs:
	: > $(SERVICE_LOG)
	rm -f $(SERVICE_LOG).old

# Services host log, plus AppKit's own messages for the host
# (e.g. "Cannot find service provider"), which only reach the system log.
logs:
	@touch $(SERVICE_LOG)
	@/usr/bin/log stream --style compact --predicate '$(SERVICE_LOG_PREDICATE)' & \
	LOG_PID=$$!; trap 'kill $$LOG_PID 2>/dev/null' EXIT; \
	tail -F $(SERVICE_LOG)

# End-to-end check of the installed Services menu item; needs a GUI session and a working provider.
test-service:
	bash macos/test-service.sh

# Downloads what test-apps needs.
test-apps-setup:
	bash macos/test-apps.sh setup

# End-to-end check in the apps of a throwaway macOS VM.
test-apps:
	bash macos/test-apps.sh
