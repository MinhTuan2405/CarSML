#!/usr/bin/env bash
# Chụp 4 góc mẫu và in FPS. Dùng: tools/shoot.sh
set -euo pipefail; cd "$(dirname "$0")/.."; G=${GODOT:-$HOME/opt/godot/Godot_v4.8-stable_linux.x86_64}; mkdir -p .scratch/shots
timeout 90 "$G" --headless --path game --import 2>&1 | grep -E 'SCRIPT ERROR|Parse' || true
timeout 55 xvfb-run -a -s '-screen 0 1920x1080x24' "$G" --path game --resolution 1920x1080 -- --shot "$PWD/.scratch/shots" 2>&1 | grep -E '@@FPS|SCRIPT|gd:' || true
