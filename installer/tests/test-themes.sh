#!/usr/bin/env bash
# No live desktop, system configuration, or real user theme is modified.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_STATE_HOME="$TMP/state"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$HOME"
TOOL="$ROOT/configs/hypr/scripts/debian-theme"
ACTIVE="$XDG_CONFIG_HOME/hypr-local/active-theme"
PREVIOUS="$XDG_CONFIG_HOME/hypr-local/previous-theme"
python3 "$TOOL" validate
python3 "$TOOL" dune --dry-run --provision
[[ ! -e "$XDG_CONFIG_HOME" && ! -e "$XDG_STATE_HOME" && ! -e "$HOME/.local" ]]
echo "PASS: Dry-run creates no state or links"

python3 "$TOOL" mocha --provision --no-reload
[[ "$(cat "$ACTIVE/name")" == mocha && -L "$HOME/.local/bin/debian-theme" ]]
[[ ! -L "$PREVIOUS" ]]
for theme in dune hyprland mocha; do
    "$HOME/.local/bin/debian-theme" "$theme" --no-reload
    [[ "$(cat "$ACTIVE/name")" == "$theme" ]]
    grep -Fxq 'background_image ~/Pictures/Wallpapers/debian_dune.png' "$ACTIVE/kitty-colors.conf"
    cat > "$TMP/check.lua" <<'LUA'
local expected = arg[1]
local theme = require("themes.init")
assert(theme.name == expected)
assert(theme.rounding == (expected == "dune" and 2 or 10))
assert(#theme.border.colors >= 2)
LUA
    (cd "$ROOT/configs/hypr"; lua5.4 "$TMP/check.lua" "$theme")
done
[[ "$(cat "$PREVIOUS/name")" == hyprland ]]
"$TOOL" previous --no-reload
[[ "$(cat "$ACTIVE/name")" == hyprland && "$(cat "$PREVIOUS/name")" == mocha ]]
"$TOOL" toggle --no-reload
[[ "$(cat "$ACTIVE/name")" == mocha ]]
echo "PASS: All three profiles, Lua colours, lock selection, previous and toggle"
python3 - "$ROOT" <<'PYTEST'
import pathlib
import re
import sys
root = pathlib.Path(sys.argv[1]) / "configs"
for name in ("mocha", "dune", "hyprland"):
    css = (root / "themes/catalog" / name / "palette.css").read_text()
    lua = (root / "hypr/themes" / (name + ".lua")).read_text()
    assert dict(re.findall(r"@define-color\s+(\w+)\s+#([0-9a-f]{6});", css)) == dict(re.findall(r'(\w+)\s*=\s*"([0-9a-f]{6})"', lua)), name
print("PASS: Compositor and desktop palettes use matching colour definitions")
PYTEST

# A failed synchronous reload must restore both preferences.
python3 - "$TOOL" <<'PY'
import importlib.machinery
import importlib.util
import pathlib
import sys
from unittest.mock import patch
loader = importlib.machinery.SourceFileLoader("theme", sys.argv[1])
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
before = (module.ACTIVE.readlink(), module.PREVIOUS.readlink())
with patch.object(module, "live_session", return_value=True), patch.object(module, "ensure_unlocked"), patch.object(module, "reload_apps", side_effect=[RuntimeError("test"), None]):
    try:
        module.change("dune")
    except RuntimeError:
        pass
    else:
        raise AssertionError("Reload failure was ignored")
assert (module.ACTIVE.readlink(), module.PREVIOUS.readlink()) == before
with patch.object(module, "live_session", return_value=True), patch.object(module, "ensure_unlocked", side_effect=RuntimeError("locked")):
    try:
        module.change("dune")
    except RuntimeError:
        pass
    else:
        raise AssertionError("Locked session accepted")
assert (module.ACTIVE.readlink(), module.PREVIOUS.readlink()) == before
print("PASS: Reload failure and locked session preserve previous preference")
PY

ln -s "$ROOT/configs/hypr" "$XDG_CONFIG_HOME/hypr"
mkdir "$TMP/bin"
cat > "$TMP/bin/hyprlock" <<'MOCK'
#!/bin/sh
printf '%s\n' "$@" > "$LOCK_ARGS"
case "$2" in *active-theme*) [ "${FAIL_THEME_LOCK:-0}" != 1 ] ;; esac
MOCK
chmod +x "$TMP/bin/hyprlock"
export LOCK_ARGS="$TMP/locker-args"
for theme in mocha dune hyprland; do
    "$TOOL" "$theme" --no-reload
    PATH="$TMP/bin:$PATH" "$ROOT/configs/hypr/scripts/themed-lock.sh"
    grep -Fxq "$ACTIVE/hyprlock.conf" "$LOCK_ARGS"
    grep -Fxq -- '--grace' "$LOCK_ARGS"
    grep -Fxq -- '--no-fade-in' "$LOCK_ARGS"
done
FAIL_THEME_LOCK=1 PATH="$TMP/bin:$PATH" "$ROOT/configs/hypr/scripts/themed-lock.sh"
grep -Fxq "$XDG_CONFIG_HOME/hypr/hyprlock.conf" "$LOCK_ARGS"
rm -- "$ACTIVE"
PATH="$TMP/bin:$PATH" "$ROOT/configs/hypr/scripts/themed-lock.sh"
grep -Fxq "$XDG_CONFIG_HOME/hypr/hyprlock.conf" "$LOCK_ARGS"
echo "PASS: Native lock arguments and missing-selection fallback"

printf 'user file\n' > "$ACTIVE"
if "$TOOL" dune --no-reload; then exit 1; fi
grep -qx 'user file' "$ACTIVE"
rm -- "$ACTIVE"
ln -s "$TMP" "$ACTIVE"
if "$TOOL" dune --no-reload; then exit 1; fi
[[ "$(readlink "$ACTIVE")" == "$TMP" ]]
rm -- "$ACTIVE"
printf 'unmanaged command\n' > "$TMP/user-command"
rm -- "$HOME/.local/bin/debian-theme"
ln -s "$TMP/user-command" "$HOME/.local/bin/debian-theme"
if "$TOOL" mocha --provision --no-reload; then exit 1; fi
grep -qx 'unmanaged command' "$HOME/.local/bin/debian-theme"
echo "PASS: Unmanaged links/files protected"

grep -q 'layout\s*=\s*"dwindle"' "$ROOT/configs/hypr/modules/appearance.lua"
grep -q '^background_opacity 0.85' "$ROOT/configs/kitty/kitty.conf"
grep -q '^background_image ~/Pictures/Wallpapers/debian_dune.png' "$ROOT/configs/kitty/kitty.conf"
grep -q '^mouse_map right' "$ROOT/configs/kitty/kitty.conf"
echo "PASS: Tiling and baseline terminal preferences retained"
# Dune's shared lock clock is deliberately unbranded.
clock="$ROOT/configs/themes/catalog/dune/lock-clock.conf"
[[ "$(grep -c '^label {' "$clock")" == 2 ]]
grep -Fxq '    text = $TIME' "$clock"
grep -Fq '    text = cmd[update:1000] date ' "$clock"
grep -Fxq '    position = 0, 153' "$clock"
grep -Fxq '    position = 0, 62' "$clock"
echo "PASS: Dune lock clock is unbranded; time and date have approved spacing"

echo "ALL THEME REGRESSION TESTS PASSED"
