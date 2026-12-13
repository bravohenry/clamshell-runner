#!/bin/sh
# Uninstall clamshell-runner.
#   ./uninstall.sh          both parts
#   ./uninstall.sh agent    virtual display only (no sudo)
#   ./uninstall.sh daemon   keep-awake-on-ac only (sudo)
# Power and lock-screen settings you changed by hand are left as they are.
set -eu

BIN_DIR=${BIN_DIR:-$HOME/.local/bin}
AGENT=dev.clamshell-runner.virtual-display
DAEMON=dev.clamshell-runner.keep-awake-on-ac

uninstall_agent() {
  launchctl bootout "gui/$(id -u)/$AGENT" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$AGENT.plist" "$BIN_DIR/virtual-display"
  echo "virtual display agent removed."
}

uninstall_daemon() {
  echo "Removing keep-awake-on-ac (sudo will ask for your password)."
  sudo launchctl bootout "system/$DAEMON" 2>/dev/null || true
  sudo rm -f "/Library/LaunchDaemons/$DAEMON.plist" /usr/local/bin/keep-awake-on-ac
  # The daemon may have left lid-closed sleep disabled; restore the default.
  sudo pmset -a disablesleep 0
  echo "keep-awake-on-ac daemon removed."
}

case "${1:-all}" in
  agent)  uninstall_agent ;;
  daemon) uninstall_daemon ;;
  all)    uninstall_agent; uninstall_daemon ;;
  *)      echo "usage: $0 [agent|daemon]" >&2; exit 2 ;;
esac
