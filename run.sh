#!/usr/bin/env bash
# Starts the Node server (npm start), the RL trainer (rl/live.py) and the Godot game client.
# The trainer learns during live matches; Godot connects to it through RL_TRAINER_PORT.
# Godot import is skipped; run `godot --headless --import --path voip-3d` once beforehand if assets change.
# Override the Godot binary with GODOT_BIN (default: godot).
# Override the trainer interpreter with RL_PYTHON (default: ~/.venvs/purpleshoe-rl/bin/python).
# Set RL_TRAINER_PORT to change the trainer port (default: 7777). Set RL_DISABLE=1 to skip the trainer.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
RL_PYTHON="${RL_PYTHON:-$HOME/.venvs/purpleshoe-rl/bin/python}"
RL_TRAINER_PORT="${RL_TRAINER_PORT:-7777}"
export RL_TRAINER_PORT

if ! command -v npm >/dev/null 2>&1; then
	echo "npm bulunamadı." >&2
	exit 1
fi
if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot bulunamadı: $GODOT_BIN (GODOT_BIN ile belirtin)." >&2
	exit 1
fi

SERVER_PID=""
TRAINER_PID=""
cleanup() {
	if [[ -n "$SERVER_PID" ]]; then
		kill -- "-$SERVER_PID" 2>/dev/null || true
		wait "$SERVER_PID" 2>/dev/null || true
	fi
	if [[ -n "$TRAINER_PID" ]]; then
		kill -- "-$TRAINER_PID" 2>/dev/null || true
		wait "$TRAINER_PID" 2>/dev/null || true
	fi
}
trap cleanup EXIT INT TERM

if [[ "${RL_DISABLE:-0}" != "1" ]]; then
	if [[ -x "$RL_PYTHON" ]]; then
		echo "==> RL trainer başlatılıyor (port $RL_TRAINER_PORT, öğrenme canlı maçta)"
		setsid "$RL_PYTHON" "$ROOT/rl/live.py" --port "$RL_TRAINER_PORT" --checkpoints "$ROOT/rl/checkpoints" --deterministic &
		TRAINER_PID=$!
	else
		echo "UYARI: RL Python bulunamadı ($RL_PYTHON); trainer atlanıyor, oyun scripted AI ile çalışır." >&2
	fi
fi

echo "==> Server başlatılıyor (npm start)"
setsid bash -c 'cd "$1" && exec npm start' _ "$ROOT/server" &
SERVER_PID=$!

echo "==> Godot başlatılıyor (import atlanıyor)"
"$GODOT_BIN" --path "$ROOT/voip-3d"
