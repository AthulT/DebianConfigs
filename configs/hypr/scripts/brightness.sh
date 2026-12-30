#!/bin/sh

set -eu

# ==================================================
# PORTABLE DISPLAY BRIGHTNESS CONTROL
# ==================================================

. "$HOME/.config/hypr/scripts/hardware.sh"

STEP=$(hardware_number BRIGHTNESS_STEP 5 1 100)
MINIMUM=$(hardware_number BRIGHTNESS_MIN 2 1 100)

# Alternative fixed settings:
# STEP=2
# STEP=10
# MINIMUM=5

case "${1:-}" in
    up)
        ADJUSTMENT="+$STEP"
        ;;
    down)
        ADJUSTMENT="-$STEP"
        ;;
    *)
        printf 'Usage: %s up|down\n' "$0" >&2
        exit 2
        ;;
esac

# No backlight is normal on some desktop systems.
DEVICE=$(hardware_backlight_device) || exit 0

exec swayosd-client \
    --brightness "$ADJUSTMENT" \
    --min-brightness "$MINIMUM" \
    --device "$DEVICE"
