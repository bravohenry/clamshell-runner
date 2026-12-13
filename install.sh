#!/bin/sh
# Install clamshell-runner.
#   ./install.sh          both parts
#   ./install.sh agent    virtual display only (no sudo)
#   ./install.sh daemon   keep-awake-on-ac only (sudo)
# Env: BIN_DIR (default ~/.local/bin), WIDTH/HEIGHT (default 1920x1080).
set -eu
cd "$(dirname "$0")"

BIN_DIR=${BIN_DIR:-$HOME/.local/bin}
WIDTH=${WIDTH:-1920}
HEIGHT=${HEIGHT:-1080}
AGENT=dev.clamshell-runner.virtual-display
DAEMON=dev.clamshell-runner.keep-awake-on-ac

install_agent() {
  make
  mkdir -p "$BIN_DIR" "$HOME/Library/LaunchAgents"
  cp build/virtual-display "$BIN_DIR/virtual-display"
  plist="$HOME/Library/LaunchAgents/$AGENT.plist"
  launchctl bootout "gui/$(id -u)/$AGENT" 2>/dev/null || true
  sed -e "s|@BIN@|$BIN_DIR|" -e "s|@WIDTH@|$WIDTH|" -e "s|@HEIGHT@|$HEIGHT|" \
    "launchd/$AGENT.plist" > "$plist"
  launchctl bootstrap "gui/$(id -u)" "$plist"
  echo "virtual display agent installed: $plist"
}

install_daemon() {
  echo "Installing keep-awake-on-ac as a root LaunchDaemon (sudo will ask for your password)."
  sudo install -m 755 -o root -g wheel scripts/keep-awake-on-ac /usr/local/bin/keep-awake-on-ac
  sudo install -m 644 -o root -g wheel "launchd/$DAEMON.plist" "/Library/LaunchDaemons/$DAEMON.plist"
  sudo launchctl bootout "system/$DAEMON" 2>/dev/null || true
  sudo launchctl bootstrap system "/Library/LaunchDaemons/$DAEMON.plist"
  echo "keep-awake-on-ac daemon installed."
}

case "${1:-all}" in
  agent)  install_agent ;;
  daemon) install_daemon ;;
  all)    install_agent; install_daemon ;;
  *)      echo "usage: $0 [agent|daemon]" >&2; exit 2 ;;
esac

cat <<'EOF'

Manual steps (see README, "Manual steps"):
  sudo pmset -c displaysleep 0                       # displays never sleep on AC
  sysadminctl -screenLock off -password -            # no password after display sleep
  defaults -currentHost write com.apple.screensaver idleTime -int 0
  Unlock the session once, and allow Screen Recording for the app that captures.
EOF
