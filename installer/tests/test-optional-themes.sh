#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_STATE_HOME="$TMP/state"
export PYTHONDONTWRITEBYTECODE=1
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY
mkdir -p "$HOME"
TOOL="$ROOT/configs/hypr/scripts/debian-theme"
ACTIVE="$XDG_CONFIG_HOME/hypr-local/active-theme"
GTK3="$XDG_CONFIG_HOME/gtk-3.0/gtk.css"
GTK4="$XDG_CONFIG_HOME/gtk-4.0/gtk.css"
"$TOOL" mocha --no-reload
[[ ! -e "$GTK3" && ! -e "$GTK4" ]]
"$TOOL" gtk-on --dry-run
[[ ! -e "$GTK3" && ! -e "$GTK4" ]]
"$TOOL" gtk-on
[[ "$(readlink "$GTK3")" == "$ACTIVE/gtk3.css" && "$(readlink "$GTK4")" == "$ACTIVE/gtk4.css" ]]
"$TOOL" gtk-on
"$TOOL" dune --no-reload
cmp "$GTK3" "$ROOT/configs/themes/catalog/dune/gtk3.css"
cmp "$GTK4" "$ROOT/configs/themes/catalog/dune/gtk4.css"
"$TOOL" gtk-status | grep -q enabled
"$TOOL" gtk-off
"$TOOL" gtk-off
[[ ! -L "$GTK3" && ! -L "$GTK4" ]]
echo "PASS: GTK3/4 opt-in, dry-run, active palette, idempotency and disable"

printf 'user GTK4 settings\n' > "$GTK4"
if "$TOOL" gtk-on; then exit 1; fi
[[ ! -e "$GTK3" ]]
grep -qx 'user GTK4 settings' "$GTK4"
if "$TOOL" gtk-off; then exit 1; fi
grep -qx 'user GTK4 settings' "$GTK4"
rm -- "$GTK4"
ln -s "$HOME" "$GTK4"
if "$TOOL" gtk-on; then exit 1; fi
[[ -L "$GTK4" && ! -L "$GTK3" ]]
echo "PASS: Existing GTK file/symlink protected; no partial enable"

PROFILE="$HOME/.mozilla/firefox/test profile.default"
mkdir -p "$PROFILE"
printf 'existing preferences\n' > "$PROFILE/prefs.js"
CHROME="$PROFILE/chrome/userChrome.css"
if "$TOOL" firefox-on; then exit 1; fi
if "$TOOL" firefox-on --profile "$HOME/missing"; then exit 1; fi
"$TOOL" firefox-on --profile "$PROFILE" --dry-run
[[ ! -e "$PROFILE/chrome" ]]
"$TOOL" firefox-on --profile "$PROFILE"
[[ "$(readlink "$CHROME")" == "$ACTIVE/firefox.css" ]]
"$TOOL" hyprland --no-reload
cmp "$CHROME" "$ROOT/configs/themes/catalog/hyprland/firefox.css"
"$TOOL" firefox-status --profile "$PROFILE" | grep -q enabled
"$TOOL" firefox-off --profile "$PROFILE"
[[ ! -L "$CHROME" ]]
grep -qx 'existing preferences' "$PROFILE/prefs.js"
[[ ! -e "$PROFILE/user.js" && ! -e "$PROFILE/chrome/userContent.css" ]]
printf 'existing user chrome\n' > "$CHROME"
if "$TOOL" firefox-on --profile "$PROFILE"; then exit 1; fi
if "$TOOL" firefox-off --profile "$PROFILE"; then exit 1; fi
grep -qx 'existing user chrome' "$CHROME"
echo "PASS: Firefox explicit profile only, no preferences/content mutation, custom chrome protected"

# Mocked privileged helper interaction. No actual sudo is ever invoked.
python3 - "$TOOL" <<'PY'
import importlib.machinery
import importlib.util
import sys
from unittest.mock import patch
loader = importlib.machinery.SourceFileLoader("theme", sys.argv[1])
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)
with patch.object(m, "greeter_check"), patch.object(m.subprocess, "run") as run:
    m.greeter_apply("dune", True)
    run.assert_not_called()
    m.greeter_apply("dune")
    run.assert_called_once_with(["/usr/bin/sudo", str(m.GREETER), "apply", "dune"], check=True)
    run.reset_mock()
    m.change("mocha", no_reload=True)
    run.assert_not_called()
print("PASS: Explicit greeter only; dry-run and ordinary switches never call sudo")
PY
echo "ALL OPTIONAL THEME TESTS PASSED"
