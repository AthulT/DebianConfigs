#!/bin/sh

# ==================================================
# HYPRLAND SCREENSHOT UTILITY
# ==================================================

set -eu

SCREENSHOT_DIR="$HOME/Pictures/Screenshots"
MODE="${1:-region}"
# ==================================================
# SCREENSHOT TOGGLE AND CONCURRENCY CONTROL
# ==================================================

LOCK_FILE="${XDG_RUNTIME_DIR}/hypr-screenshot.lock"

# Cancel an existing region selection.
# Alternative: comment out this block to ignore repeated presses.

if pgrep -u "$(id -u)" -x slurp >/dev/null; then
    pkill -u "$(id -u)" -x slurp
    exit 0
fi

# Prevent concurrent screenshot operations.
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# Alternative: custom screenshot directory
# SCREENSHOT_DIR="$HOME/Screenshots"

notify() {
    notify-send \
        -a "Screenshot" \
        -t 5000 \
        "$@" 2>/dev/null || true
}

mkdir -p "$SCREENSHOT_DIR"

# ==================================================
# CAPTURE MODE
# ==================================================

case "$MODE" in

    region)
        GEOMETRY=$(slurp \
            -b '#11111b88' \
            -c '#cba6f7ff' \
            -s '#cba6f722' \
            -w 2) || exit 0

# Alternative: default slurp appearance
# GEOMETRY=$(slurp) || exit 0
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

if wl-copy --type image/png < "$FILE" 9>&-; then
    notify "Screenshot captured" \
        "Saved and copied to clipboard: $(basename "$FILE")"
else
    notify "Screenshot saved" \
        "Clipboard copy failed: $(basename "$FILE")"
    exit 1
fi

# Alternative: disable notifications
# Comment out the notify calls above.
