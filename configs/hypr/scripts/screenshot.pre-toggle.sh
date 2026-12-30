#!/bin/sh

# ==================================================
# HYPRLAND SCREENSHOT UTILITY
# ==================================================

set -eu

SCREENSHOT_DIR="$HOME/Pictures/Screenshots"
MODE="${1:-region}"

# Alternative: custom screenshot directory
# SCREENSHOT_DIR="$HOME/Screenshots"

notify() {
    notify-send \
        -a "Screenshot" \
        -t 10000 \
        "$@" 2>/dev/null || true
}

mkdir -p "$SCREENSHOT_DIR"

# ==================================================
# CAPTURE MODE
# ==================================================

case "$MODE" in

    region)
        GEOMETRY=$(slurp) || exit 0
        [ -n "$GEOMETRY" ] || exit 0
        ;;

    fullscreen)
        GEOMETRY=""
        ;;

    window)
        GEOMETRY=$(
            hyprctl -j activewindow |
            jq -er '
                select(.at != null and .size != null) |
                "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"
            '
        ) || {
            notify "Screenshot failed" "No active window"
            exit 1
        }
        ;;

    *)
        echo "Usage: $0 {region|fullscreen|window}" >&2
        exit 1
        ;;
esac

# ==================================================
# FILE NAMING
# ==================================================

NOW=$(date +%d-%b-%Y_%H-%M-%S)

FILE="$SCREENSHOT_DIR/Screenshot_Hyprland_$NOW.png"

# Prevent overwriting screenshots taken in the same second
COUNTER=1

while [ -e "$FILE" ]; do
    FILE="$SCREENSHOT_DIR/Screenshot_Hyprland_${NOW}_${COUNTER}.png"
    COUNTER=$((COUNTER + 1))
done

# ==================================================
# CAPTURE SCREENSHOT
# ==================================================

if [ "$MODE" = "fullscreen" ]; then
    grim "$FILE" || {
        rm -f "$FILE"
        notify "Screenshot failed" "Screen capture failed"
        exit 1
    }
else
    grim -g "$GEOMETRY" "$FILE" || {
        rm -f "$FILE"
        notify "Screenshot failed" "Screen capture failed"
        exit 1
    }
fi

# ==================================================
# COPY TO CLIPBOARD
# ==================================================

if wl-copy --type image/png < "$FILE"; then
    notify "Screenshot captured" \
        "Saved and copied to clipboard: $(basename "$FILE")"
else
    notify "Screenshot saved" \
        "Clipboard copy failed: $(basename "$FILE")"
    exit 1
fi

# Alternative: disable notifications
# Comment out the notify calls above.
