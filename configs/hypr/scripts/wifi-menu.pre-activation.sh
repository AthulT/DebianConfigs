#!/usr/bin/env bash

set -euo pipefail

# ==================================================
# CONFIGURATION
# ==================================================

THEME="$HOME/.config/rofi/themes/mocha-wifi.rasi"
LOCK_FILE="${XDG_RUNTIME_DIR}/hypr-wifi-menu.lock"

export LC_ALL=C

# ==================================================
# SINGLE INSTANCE
# ==================================================

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# Dismiss notification centre before opening Wi-Fi.
swaync-client -cp >/dev/null 2>&1 || true

# ==================================================
# ICONS
# ==================================================

ICON_EXCELLENT="󰤨"
ICON_GOOD="󰤥"
ICON_FAIR="󰤢"
ICON_WEAK="󰤟"
ICON_VERY_WEAK="󰤯"

ICON_DISABLED="󰤭"
ICON_ENABLED="󰤨"
ICON_LOCK="󰌾"
ICON_CONNECTED="󰄬"
ICON_REFRESH="󰑐"
ICON_SETTINGS="󰒓"
ICON_CLOSE="󰅖"

# ==================================================
# SIGNAL STRENGTH
# ==================================================

signal_icon() {
    local strength="$1"

    if (( strength >= 80 )); then
        printf '%s' "$ICON_EXCELLENT"
    elif (( strength >= 60 )); then
        printf '%s' "$ICON_GOOD"
    elif (( strength >= 40 )); then
        printf '%s' "$ICON_FAIR"
    elif (( strength >= 20 )); then
        printf '%s' "$ICON_WEAK"
    else
        printf '%s' "$ICON_VERY_WEAK"
    fi
}

# ==================================================
# NOTIFICATIONS
# ==================================================

notify() {
    notify-send -a "Wi-Fi Manager" "$@" \
        9>&- 2>/dev/null || true
}

# ==================================================
# MENU
# ==================================================

show_menu() {
    rofi -dmenu \
        -i \
        -no-custom \
        -click-to-exit \
        -theme "$THEME" \
        -p "Wi-Fi" \
        -mesg "$1"
}

# ==================================================
# DISCOVER WIRELESS INTERFACE
# ==================================================

INTERFACE=$(
    nmcli -t -f DEVICE,TYPE device status |
        awk -F: '$2 == "wifi" && !found {
            print $1
            found=1
        }'
)

if [[ -z "$INTERFACE" ]]; then
    notify "Wi-Fi unavailable" \
        "No wireless interface detected."
    exit 1
fi

# Alternative: explicitly select the interface.
# INTERFACE="wlp0s20f3"

# ==================================================
# SAVED NETWORK PROFILE LOOKUP
# ==================================================

find_saved_profile() {
    local target_ssid="$1"
    local uuid type saved_ssid

    while IFS=: read -r uuid type; do

        [[ "$type" == "802-11-wireless" ||
           "$type" == "wifi" ]] || continue

        saved_ssid=$(
            nmcli -g 802-11-wireless.ssid \
                connection show uuid "$uuid" 2>/dev/null
        ) || continue

        if [[ "$saved_ssid" == "$target_ssid" ]]; then
            printf '%s\n' "$uuid"
            return 0
        fi

    done < <(
        nmcli -t -f UUID,TYPE connection show
    )

    return 1
}

# ==================================================
# NETWORK DISCOVERY
# ==================================================

list_networks() {
    nmcli --terse \
        --escape yes \
        --fields IN-USE,SIGNAL,SECURITY,SSID \
        device wifi list \
        ifname "$INTERFACE" \
        --rescan no |
    while IFS= read -r line; do

        active="${line%%:*}"
        line="${line#*:}"

        strength="${line%%:*}"
        line="${line#*:}"

        security="${line%%:*}"
        ssid="${line#*:}"

        # Decode escaped SSID characters.
        ssid="${ssid//\\:/:}"
        ssid="${ssid//\\\\/\\}"

        # Skip hidden or invalid entries.
        [[ -n "$ssid" && "$ssid" != "--" ]] || continue
        [[ "$strength" =~ ^[0-9]+$ ]] || continue

        icon=$(signal_icon "$strength")

        label="$icon  $ssid  ($strength%)"

        if [[ -n "$security" && "$security" != "--" ]]; then
            label+="  $ICON_LOCK"
        fi

        if [[ "$active" == "*" ]]; then
            label+="  $ICON_CONNECTED"
        fi

        printf '%s\n' "$label"
    done
}

# ==================================================
# MAIN MENU LOOP
# ==================================================

while true; do

    WIFI_STATE=$(nmcli radio wifi)

    if [[ "$WIFI_STATE" == "enabled" ]]; then

        CHOICE=$(
            {
                list_networks

                printf '%s\n' \
                    "$ICON_REFRESH  Refresh networks" \
                    "$ICON_DISABLED  Disable Wi-Fi" \
                    "$ICON_SETTINGS  Network settings" \
                    "$ICON_CLOSE  Close"
            } | show_menu "Wi-Fi enabled | $INTERFACE"
        ) || exit 0

    else

        CHOICE=$(
            printf '%s\n' \
                "$ICON_ENABLED  Enable Wi-Fi" \
                "$ICON_SETTINGS  Network settings" \
                "$ICON_CLOSE  Close" |
            show_menu "Wi-Fi disabled"
        ) || exit 0

    fi

    case "$CHOICE" in

        "$ICON_REFRESH  Refresh networks")

            # Request a background scan.
            (
                if nmcli device wifi rescan \
                    ifname "$INTERFACE"; then

                    notify "Wi-Fi" "Network scan requested."

                else
                    notify "Wi-Fi" "Network scan failed."
                fi
            ) 9>&- </dev/null >/dev/null 2>&1 &

    # Alternative: synchronous refresh
    # nmcli device wifi list \
    #     ifname "$INTERFACE" \
    #     --rescan yes >/dev/null

            ;;
        "$ICON_DISABLED  Disable Wi-Fi")
            nmcli radio wifi off ||
                notify "Unable to disable Wi-Fi"
            ;;

        "$ICON_ENABLED  Enable Wi-Fi")
            nmcli radio wifi on ||
                notify "Unable to enable Wi-Fi"

            sleep 2
            ;;

        "$ICON_SETTINGS  Network settings")
            nm-connection-editor 9>&- &
            exit 0
            ;;

        "$ICON_CLOSE  Close"|"")
            exit 0
            ;;

        *)
            # Temporary: connection logic added next.
            notify "Network selected" "$CHOICE"
            exit 0
            ;;

    esac
done
