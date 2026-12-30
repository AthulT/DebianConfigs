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
# Single-click activation:
# -me-select-entry "" -me-accept-entry "MousePrimary"

# Alternative: default double-click activation.
# Omit both mouse-binding arguments.
show_menu() {
    rofi -dmenu \
        -i \
        -no-custom \
        -click-to-exit \
        -me-select-entry "" \
        -me-accept-entry "MousePrimary" \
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
# NETWORK CONNECTION MANAGEMENT
# ==================================================

CONNECTION_TIMEOUT=45

# Alternative connection timeouts:
# CONNECTION_TIMEOUT=30
# CONNECTION_TIMEOUT=60

connect_network() {
    local ssid="$1"
    local security="$2"
    local uuid

    # Activate an existing saved profile.
    if uuid=$(find_saved_profile "$ssid"); then

        notify "Wi-Fi" "Connecting to $ssid..."

        if nmcli --wait "$CONNECTION_TIMEOUT" \
            connection up uuid "$uuid" \
            ifname "$INTERFACE"; then

            notify "Wi-Fi connected" "$ssid"
        else
            notify "Wi-Fi connection failed" "$ssid"
        fi

        return
    fi

    # Connect to an open network.
    if [[ -z "$security" || "$security" == "--" ]]; then

        if nmcli --wait "$CONNECTION_TIMEOUT" \
            device wifi connect "$ssid" \
            ifname "$INTERFACE"; then

            notify "Wi-Fi connected" "$ssid"
        else
            notify "Wi-Fi connection failed" "$ssid"
        fi

        return
    fi

    # New enterprise networks require advanced configuration.
    if [[ "$security" == *802.1X* ||
          "$security" == *EAP* ]]; then

        notify "Enterprise Wi-Fi" \
            "Configure authentication in Network Settings."

        nm-connection-editor 9>&- &
        return
    fi

    # New secured network: interactive authentication.
    # Passwords are handled directly by nmcli.
    # Preferred: native NetworkManager authentication.
    (
        if nmcli --wait "$CONNECTION_TIMEOUT" \
            device wifi connect "$ssid" \
            ifname "$INTERFACE"; then

            notify "Wi-Fi connected" "$ssid"
        else
            notify "Wi-Fi connection failed" \
                "Authentication or activation failed for $ssid."
        fi
    ) 9>&- </dev/null >/dev/null 2>&1 &

# Alternative: terminal-based authentication.
# kitty --title "Wi-Fi Authentication" \
#     nmcli --ask --wait "$CONNECTION_TIMEOUT" \
#     device wifi connect "$ssid" \
#     ifname "$INTERFACE" 9>&- &
}

disconnect_network() {
    if nmcli device disconnect "$INTERFACE"; then
        notify "Wi-Fi disconnected"
    else
        notify "Wi-Fi disconnection failed"
    fi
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
    sort -t: -k1,1r -k2,2nr |
    (
        declare -A seen=()

        while IFS= read -r line; do

            active="${line%%:*}"
            line="${line#*:}"

            strength="${line%%:*}"
            line="${line#*:}"

            security="${line%%:*}"
            ssid="${line#*:}"

            ssid="${ssid//\\:/:}"
            ssid="${ssid//\\\\/\\}"

            [[ -n "$ssid" && "$ssid" != "--" ]] || continue
            [[ "$strength" =~ ^[0-9]+$ ]] || continue

            # Keep one entry per SSID.
            [[ -z "${seen[$ssid]+x}" ]] || continue
            seen["$ssid"]=1

            icon=$(signal_icon "$strength")

            label="$icon  $ssid  ($strength%)"

            if [[ -n "$security" &&
                  "$security" != "--" ]]; then
                label+="  $ICON_LOCK"
            fi

            if [[ "$active" == "*" ]]; then
                label+="  $ICON_CONNECTED"
            fi

            printf '%s\t%s\t%s\t%s\n' \
                "$label" "$ssid" "$security" "$active"

        done
    )
}

# ==================================================
# MAIN MENU LOOP
# ==================================================

# ==================================================
# MAIN MENU LOOP
# ==================================================

while true; do

    WIFI_STATE=$(nmcli radio wifi)
    NETWORKS=""

    if [[ "$WIFI_STATE" == "enabled" ]]; then

        NETWORKS=$(list_networks)

        CHOICE=$(
            {
                if [[ -n "$NETWORKS" ]]; then
                    printf '%s\n' "$NETWORKS" | cut -f1
                fi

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
            (
                if nmcli device wifi rescan \
                    ifname "$INTERFACE"; then
                    notify "Wi-Fi" "Network scan requested."
                else
                    notify "Wi-Fi" "Network scan failed."
                fi
            ) 9>&- </dev/null >/dev/null 2>&1 &
            ;;

        "$ICON_DISABLED  Disable Wi-Fi")
            nmcli radio wifi off ||
                notify "Unable to disable Wi-Fi"
            ;;

        "$ICON_ENABLED  Enable Wi-Fi")
            nmcli radio wifi on ||
                notify "Unable to enable Wi-Fi"
            ;;

        "$ICON_SETTINGS  Network settings")
            nm-connection-editor 9>&- &
            exit 0
            ;;

        "$ICON_CLOSE  Close"|"")
            exit 0
            ;;

        *)
            while IFS= read -r record; do

                label="${record%%$'\t'*}"
                [[ "$label" == "$CHOICE" ]] || continue

                record="${record#*$'\t'}"

                ssid="${record%%$'\t'*}"
                record="${record#*$'\t'}"

                security="${record%%$'\t'*}"
                active="${record#*$'\t'}"

                if [[ "$active" == "*" ]]; then

                    ACTION=$(
                        printf '%s\n' \
                            "Connection details" \
                            "Disconnect" \
                            "Back" |
                        show_menu "$ssid"
                    ) || break

                    case "$ACTION" in

                        "Connection details")
                            kitty --title "Wi-Fi Details" \
                                --hold nmcli device show \
                                "$INTERFACE" 9>&- &
                            exit 0
                            ;;

                        "Disconnect")
                            disconnect_network
                            ;;

                        "Back")
                            ;;
                    esac

                else
                    connect_network "$ssid" \
                        "$security"
                    exit 0
                fi

                break

            done <<< "$NETWORKS"
            ;;

    esac
done
