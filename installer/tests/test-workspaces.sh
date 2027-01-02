#!/usr/bin/env bash
# Pure allocator + production Lua callbacks through a fake compositor,
# Waybar regression and exact consolidated configuration reproducibility.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
TEMP=$(mktemp -d)
trap 'rm -rf -- "$TEMP"' EXIT
mkdir -p "$TEMP/hypr/test-instance" "$TEMP/hypr/other-instance"
lua5.4 "$ROOT/installer/tests/test-workspaces.lua" "$ROOT" "$TEMP"

python3 "$ROOT/installer/tests/test-workspace-waybar.py" "$ROOT"
python3 "$ROOT/installer/tests/test-workspace-verifier.py" "$ROOT"

CONFIG="$ROOT/configs/hypr"
while IFS= read -r -d '' file; do
    luac5.4 -p "$file"
done < <(find "$CONFIG" -type f -name '*.lua' -print0)
HYPR_CONFIG_DIR="$CONFIG" bash "$CONFIG/scripts/consolidate-config.sh" "$TEMP/consolidated.lua" >/dev/null
cmp "$TEMP/consolidated.lua" "$CONFIG/hyprland.consolidated.lua"
echo "PASS: Lua syntax and exact reproducible consolidated configuration"
echo "ALL WORKSPACE REGRESSION TESTS PASSED"
