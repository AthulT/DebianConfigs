#!/bin/sh

set -eu

# ==================================================
# PORTABLE IDLE BRIGHTNESS DIMMING
# ==================================================

. "$HOME/.config/hypr/scripts/hardware.sh"

STATE="${XDG_RUNTIME_DIR:?}/hypr-idle-brightness.state"
LOCK="${XDG_RUNTIME_DIR:?}/hypr-idle-brightness.lock"

umask 077

exec 9>"$LOCK"
flock 9

DEVICE=$(hardware_backlight_device) || exit 0
DIM_PERCENT=$(hardware_number IDLE_DIM_PERCENT 2 1 100)

# Alternative fixed dimming levels:
# DIM_PERCENT=5
# DIM_PERCENT=10

# Preserve the original brightness if called repeatedly.
[ ! -e "$STATE" ] || exit 0

CURRENT=$(brightnessctl -d "$DEVICE" get)
MAXIMUM=$(brightnessctl -d "$DEVICE" max)

TARGET=$(awk -v maximum="$MAXIMUM" -v percent="$DIM_PERCENT" '
    BEGIN {
        target = int(maximum * percent / 100)
        print (target < 1 ? 1 : target)
    }
')

# Never increase brightness during idle dimming.
[ "$CURRENT" -gt "$TARGET" ] || exit 0

# Save the original device and brightness before dimming.
TEMP=$(mktemp "${STATE}.XXXXXX")
trap 'rm -f "$TEMP"' EXIT

printf '%s\n%s\n' "$DEVICE" "$CURRENT" > "$TEMP"
mv -f "$TEMP" "$STATE"

brightnessctl -d "$DEVICE" set "$TARGET" >/dev/null
