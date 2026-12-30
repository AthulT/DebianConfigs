#!/bin/bash

set -euo pipefail

INTERNAL="eDP-1"
THEME="$HOME/.config/rofi/themes/mocha-display.rasi"
LOCK="$XDG_RUNTIME_DIR/hypr-display-menu.lock"

EXTERNAL_SCALE=1
EXTERNAL_POSITION="auto-right"
CONFIRM_TIMEOUT=15

# Alternative configurations
# EXTERNAL_POSITION="auto-left"
# EXTERNAL_POSITION="auto-up"
# CONFIRM_TIMEOUT=30

# Prevent multiple display menus.
exec 9>"$LOCK"
flock -n 9 || exit 0

menu() {
    rofi -dmenu -i -show-icons\
        -theme "$THEME" \
        -p "$1" \
        -mesg "$2"
}

notify() {
    notify-send -a "Display Manager" "$@" || true
}

get_monitors() {
    hyprctl -j monitors all
}

monitor_eval() {
    local result
    result=$(hyprctl eval "$1") || return 1
    [ "$result" = "ok" ]
}

enable_internal() {
    monitor_eval '
        hl.monitor({
            output = "eDP-1",
            mode = "1920x1080@60.00100",
            position = "0x0",
            scale = 1.2,
            mirror = "",
            disabled = false
        })
    '
}

enable_external() {
    local output="$1"
    local mirror="${2:-}"

    monitor_eval "
        hl.monitor({
            output = \"$output\",
            mode = \"preferred\",
            position = \"$EXTERNAL_POSITION\",
            scale = $EXTERNAL_SCALE,
            mirror = \"$mirror\",
            disabled = false
        })
    "
}

disable_monitor() {
    monitor_eval "
        hl.monitor({
            output = \"$1\",
            disabled = true
        })
    "
}

is_enabled() {
    get_monitors | jq -e --arg output "$1" '
        any(.[]; .name == $output and .disabled == false)
    ' >/dev/null
}

while true; do

    MONITORS=$(get_monitors)

    mapfile -t EXTERNALS < <(
        jq -r --arg internal "$INTERNAL" '
            .[] | select(.name != $internal) | .name
        ' <<< "$MONITORS"
    )

    COUNT=${#EXTERNALS[@]}

    if [ "$COUNT" -eq 0 ]; then
        CHOICE=$(
            printf '%s\0icon\x1f%s\n' \
                "Detect displays" "view-refresh" \
                "Advanced display settings" "preferences-system" \
                "Cancel" "window-close" |
            menu "Display configuration" \
                 "Laptop display active. No external display detected."
        ) || exit 0
    else
        CHOICE=$(
            printf '%s\0icon\x1f%s\n' \
                "Laptop screen only" "computer-laptop" \
                "Duplicate displays" "video-display" \
                "Extend displays" "preferences-desktop-display" \
                "External screen only" "video-display" \
                "Detect displays" "view-refresh" \
                "Advanced display settings" "preferences-system" \
                "Cancel" "window-close" |
            menu "Display configuration" \
                 "$COUNT external display(s) detected."
        ) || exit 0
    fi
    case "$CHOICE" in
        "Detect displays")
            sleep 1
            continue
            ;;

        "Advanced display settings")
            wdisplays 9>&- &
            exit 0
            ;;

        "Cancel"|"")
            exit 0
            ;;
    esac

    break
done

# Reject unexpected selections.
case "$CHOICE" in
    "Laptop screen only"|"Duplicate displays"|\
    "Extend displays"|"External screen only")
        ;;
    *)
        exit 0
        ;;
esac

# Validate connector names before inserting into Lua.
for output in "${EXTERNALS[@]}"; do
    [[ "$output" =~ ^[a-zA-Z0-9_-]+$ ]] || exit 1
done

# Recovery watchdog:
# Restore the default monitor configuration unless
# the user confirms the new configuration.
TOKEN=$(mktemp "$XDG_RUNTIME_DIR/display-rollback.XXXXXX")

(
    sleep "$CONFIRM_TIMEOUT"

    if [ -e "$TOKEN" ]; then
        hyprctl reload >/dev/null
        rm -f "$TOKEN"
    fi
) 9>&- </dev/null >/dev/null 2>&1 &

apply_configuration() {

    enable_internal || return 1

    case "$CHOICE" in

        "Laptop screen only")
            is_enabled "$INTERNAL" || return 1

            for output in "${EXTERNALS[@]}"; do
                disable_monitor "$output" || return 1
            done
            ;;

        "Duplicate displays")
            for output in "${EXTERNALS[@]}"; do
                enable_external "$output" "$INTERNAL" || return 1
            done
            ;;

        "Extend displays")
            for output in "${EXTERNALS[@]}"; do
                enable_external "$output" || return 1
            done
            ;;

        "External screen only")
            [ "$COUNT" -gt 0 ] || return 1

            for output in "${EXTERNALS[@]}"; do
                enable_external "$output" || return 1
            done

            sleep 1

            # Never disable the laptop display unless
            # an external display is enabled.
            is_enabled "${EXTERNALS[0]}" || return 1

            disable_monitor "$INTERNAL" || return 1
            ;;
    esac
}

if ! apply_configuration; then
    hyprctl reload >/dev/null
    rm -f "$TOKEN"
    notify "Display configuration failed" \
           "Default configuration restored."
    exit 1
fi

CONFIRM=$(
    printf '%s\n' "Keep changes" "Revert changes" |
        timeout "$((CONFIRM_TIMEOUT - 2))" \
        rofi -dmenu -i \
            -theme "$THEME" \
            -p "Confirm display settings" \
            -mesg "Automatic rollback after $CONFIRM_TIMEOUT seconds."
) || CONFIRM="Revert changes"

if [ "$CONFIRM" = "Keep changes" ] && [ -e "$TOKEN" ]; then
    rm -f "$TOKEN"
    notify "Display configuration" "$CHOICE"
else
    hyprctl reload >/dev/null
    rm -f "$TOKEN"
fi
