#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONDONTWRITEBYTECODE=1
python3 "$ROOT/installer/tests/test-config-centre.py"
grep -Fq 'mainMod .. " + CTRL + C"' "$ROOT/configs/hypr/modules/keybindings.lua"
grep -Fq 'config-centre.py apply hyprland' "$ROOT/configs/hypr/modules/keybindings.lua"
grep -Fq 'disable_autoreload = true' "$ROOT/configs/hypr/modules/misc.lua"
grep -Fxq 'auto_reload_config -1' "$ROOT/configs/kitty/kitty.conf"
grep -Fq '"reload_style_on_change": false' "$ROOT/configs/waybar/config.jsonc"
for pkg in nano gir1.2-gtk-3.0 gir1.2-gtk-4.0 nemo rofi kitty; do
    grep -Fxq "$pkg" "$ROOT/installer/packages.txt"
done
printf 'PASS: Both shortcuts, checked reload policy and installer dependencies\n'
echo "ALL CONFIGURATION CENTRE TESTS PASSED"
