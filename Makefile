# qmk-now-playing: build, install as a login item, uninstall.
#   make             build ./build/qmk-now-playing
#   make install     build, copy to ~/.local/bin, start now and at every login
#   make uninstall   stop it and remove everything install added
#   make status      is it running?
#   make logs        follow its log

NAME    := qmk-now-playing
LABEL   := local.qmk-now-playing
BIN_DIR := $(HOME)/.local/bin
AGENT   := $(HOME)/Library/LaunchAgents/$(LABEL).plist
LOG     := $(HOME)/Library/Logs/$(NAME).log
DOMAIN  := gui/$(shell id -u)

build/$(NAME): $(wildcard Sources/*.swift)
	@mkdir -p build
	swiftc -O Sources/*.swift -o $@

.PHONY: install uninstall status logs clean
# Earlier name (2026-12-02): install removes it so the two don't both talk to the keyboard.
OLD_LABEL := local.now-playing-helper
OLD_BIN   := $(BIN_DIR)/now-playing-helper
OLD_AGENT := $(HOME)/Library/LaunchAgents/$(OLD_LABEL).plist

install: build/$(NAME)
	@launchctl bootout $(DOMAIN)/$(OLD_LABEL) 2>/dev/null || true
	@rm -f $(OLD_AGENT) $(OLD_BIN)
	@pkill -f "now-playing-helper run" 2>/dev/null || true
	@pkill -f "$(NAME) run" 2>/dev/null || true
	@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	mkdir -p $(BIN_DIR) $(dir $(AGENT)) $(dir $(LOG))
	cp build/$(NAME) $(BIN_DIR)/$(NAME)
	sed -e 's|@BIN@|$(BIN_DIR)/$(NAME)|' -e 's|@LOG@|$(LOG)|' -e 's|@LABEL@|$(LABEL)|' launchd/$(LABEL).plist > $(AGENT)
	launchctl bootstrap $(DOMAIN) $(AGENT)
	@echo "installed: running now and at every login. Log: $(LOG)"

uninstall:
	@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	rm -f $(AGENT) $(BIN_DIR)/$(NAME)
	@echo "uninstalled (log kept at $(LOG); delete it if you like)"

status:
	@launchctl print $(DOMAIN)/$(LABEL) 2>/dev/null | grep -E "^\s+(state|pid|last exit code) =" || echo "not installed"

logs:
	tail -f $(LOG)

clean:
	rm -rf build
