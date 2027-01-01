#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
PYTHONDONTWRITEBYTECODE=1 python3 installer/tests/test-audio-routing.py
grep -q 'audio-routing.py watch' configs/hypr/modules/autostart.lua
grep -q 'audio-routing.py menu' configs/waybar/modules/audio.jsonc
echo "ALL AUDIO ROUTING TESTS PASSED"
