#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
PYTHONDONTWRITEBYTECODE=1 python3 "$ROOT/installer/tests/test-lid-session.py"
grep -q 'inhibit_sleep = 3' "$ROOT/configs/hypr/hypridle.conf"
grep -Fq 'pidof hyprlock || ~/.config/hypr/scripts/themed-lock.sh' "$ROOT/configs/hypr/hypridle.conf"
grep -Fq -- '--grace 0 --no-fade-in' "$ROOT/configs/hypr/scripts/themed-lock.sh"
grep -q 'lid-session.py watch' "$ROOT/configs/hypr/modules/autostart.lua"
echo "ALL LID AND SECURE DISPLAY REGRESSION TESTS PASSED"
