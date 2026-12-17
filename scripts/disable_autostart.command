#!/bin/bash
set -euo pipefail

AGENT_PATH="$HOME/Library/LaunchAgents/com.radonboy.app.plist"
launchctl bootout "gui/$(id -u)" "$AGENT_PATH" >/dev/null 2>&1 || true
rm -f "$AGENT_PATH"

echo "Radon Boy will no longer start automatically when you log in."
