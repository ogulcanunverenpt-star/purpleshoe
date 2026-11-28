#!/usr/bin/env bash
# Starts the Node server (npm start) and the Godot game client.
# Godot import is skipped; run `godot --headless --import --path voip-3d` once beforehand if assets change.
# Override the Godot binary with GODOT_BIN (default: godot).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"

if ! command -v npm >/dev/null 2>&1; then
	echo "npm bulunamadı." >&2
	exit 1
fi
if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot bulunamadı: $GODOT_BIN (GODOT_BIN ile belirtin)." >&2
	exit 1
fi

SERVER_PID=""
cleanup() {
	if [[ -n "$SERVER_PID" ]]; then
		kill -- "-$SERVER_PID" 2>/dev/null || true
		wait "$SERVER_PID" 2>/dev/null || true
	fi
}
trap cleanup EXIT INT TERM

echo "==> Server başlatılıyor (npm start)"
setsid bash -c 'cd "$1" && exec npm start' _ "$ROOT/server" &
SERVER_PID=$!

echo "==> Godot başlatılıyor (import atlanıyor)"
"$GODOT_BIN" --path "$ROOT/voip-3d"
