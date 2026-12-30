#!/bin/sh

set -eu

DEVICE="intel_backlight"
DIM_PERCENT=2

# Alternative idle brightness
# DIM_PERCENT=5
# DIM_PERCENT=10

CURRENT=$(brightnessctl -d "$DEVICE" get)
MAXIMUM=$(brightnessctl -d "$DEVICE" max)

TARGET=$((MAXIMUM * DIM_PERCENT / 100))

# Save current brightness for restoration.
brightnessctl -d "$DEVICE" -s get >/dev/null

# Only dim the display. Never increase brightness.
if [ "$CURRENT" -gt "$TARGET" ]; then
    brightnessctl -d "$DEVICE" set "$TARGET"
fi
