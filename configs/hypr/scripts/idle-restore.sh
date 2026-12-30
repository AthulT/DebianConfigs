#!/bin/sh

set -eu

# ==================================================
# PORTABLE IDLE BRIGHTNESS RESTORATION
# ==================================================

STATE="${XDG_RUNTIME_DIR:?}/hypr-idle-brightness.state"
LOCK="${XDG_RUNTIME_DIR:?}/hypr-idle-brightness.lock"

umask 077

exec 9>"$LOCK"
flock 9

# Nothing to restore.
[ -r "$STATE" ] || exit 0

{
    IFS= read -r DEVICE
    IFS= read -r ORIGINAL
} < "$STATE"

# Validate saved device name.
case "$DEVICE" in
    ""|*[!a-zA-Z0-9_.-]*)
        exit 1
        ;;
esac

# Validate saved brightness.
case "$ORIGINAL" in
    ""|*[!0-9]*)
        exit 1
        ;;
esac

# Ensure the original backlight is still available.
[ -r "/sys/class/backlight/$DEVICE/max_brightness" ] || exit 0

MAXIMUM=$(brightnessctl -d "$DEVICE" max)

[ "$ORIGINAL" -le "$MAXIMUM" ] || exit 1

# Remove saved state only after successful restoration.
brightnessctl -d "$DEVICE" set "$ORIGINAL" >/dev/null

rm -f "$STATE"
