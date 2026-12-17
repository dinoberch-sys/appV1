#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
AGENT_SOURCE="$PROJECT_DIR/scripts/com.radonboy.app.plist"
AGENT_DIR="$HOME/Library/LaunchAgents"
AGENT_DESTINATION="$AGENT_DIR/com.radonboy.app.plist"
LOG_DIR="$HOME/Library/Logs/RadonBoy"
GUI_DOMAIN="gui/$(id -u)"

mkdir -p "$AGENT_DIR" "$LOG_DIR"
sed \
  -e "s|__PROJECT_DIR__|$PROJECT_DIR|g" \
  -e "s|__HOME_DIR__|$HOME|g" \
  "$AGENT_SOURCE" > "$AGENT_DESTINATION"
plutil -lint "$AGENT_DESTINATION"
launchctl bootout "$GUI_DOMAIN" "$AGENT_DESTINATION" >/dev/null 2>&1 || true
launchctl bootstrap "$GUI_DOMAIN" "$AGENT_DESTINATION"
launchctl kickstart -k "$GUI_DOMAIN/com.radonboy.app"

echo "Radon Boy will start and open in your browser when you log in."
