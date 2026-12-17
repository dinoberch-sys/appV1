#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
APP_URL="http://127.0.0.1:8080"
FLUTTER_BIN="/Users/Shared/OctoLab/flutter/bin/flutter"

if [[ ! -x "$FLUTTER_BIN" ]]; then
  FLUTTER_BIN="$(command -v flutter || true)"
fi

if [[ -z "$FLUTTER_BIN" || ! -x "$FLUTTER_BIN" ]]; then
  echo "Flutter SDK not found. Expected /Users/Shared/OctoLab/flutter/bin/flutter." >&2
  exit 1
fi

if curl --fail --silent --max-time 2 "$APP_URL/" >/dev/null; then
  open "$APP_URL"
  exit 0
fi

cd "$PROJECT_DIR"
"$FLUTTER_BIN" run -d web-server --web-hostname 127.0.0.1 --web-port 8080 &
FLUTTER_PID=$!

cleanup() {
  kill "$FLUTTER_PID" 2>/dev/null || true
  wait "$FLUTTER_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

for _ in $(seq 1 120); do
  if curl --fail --silent --max-time 2 "$APP_URL/" >/dev/null; then
    open "$APP_URL"
    wait "$FLUTTER_PID"
    exit $?
  fi
  sleep 1
done

echo "Flutter web app did not become available at $APP_URL." >&2
exit 1
