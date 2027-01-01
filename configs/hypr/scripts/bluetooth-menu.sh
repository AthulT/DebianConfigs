#!/usr/bin/env bash

set -euo pipefail

# ============================================================
# Bluetooth Manager
# Backend: BlueZ / bluetoothctl
# Frontend: Rofi / Catppuccin Mocha
# Authentication: Blueman
# ============================================================

export LC_ALL=C

THEME="$HOME/.config/rofi/themes/mocha-bluetooth.rasi"
LOCK_FILE="${XDG_RUNTIME_DIR}/hypr-bluetooth-menu.lock"

CONNECTION_TIMEOUT=30
SCAN_TIMEOUT=15

# Prevent multiple Bluetooth menus.
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# ============================================================
# Icons
# ============================================================

ICON_BT="󰂯"
ICON_OFF="󰂲"
ICON_CONNECTED="󰂱"
ICON_HEADPHONE="󰋋"
ICON_PHONE="󰄜"
ICON_MOUSE="󰍽"
ICON_KEYBOARD="󰌌"
ICON_SCAN="󰍉"
ICON_SETTINGS="󰒓"
ICON_CHECK="󰄬"
ICON_CLOSE="󰅖"
ICON_REFRESH="󰑐"
ICON_REMOVE="󰆴"
ICON_INFO="󰋽"
ICON_BACK="󰁍"
ICON_SAVED="󰆓"

# ============================================================
# Helpers
# ============================================================

notify() {
    notify-send -a "Bluetooth Manager" "$@" \
        9>&- 2>/dev/null || true
}

show_menu() {
    rofi -dmenu -i -no-custom -click-to-exit \
        -me-select-entry "" \
        -me-accept-entry "MousePrimary" \
        -theme "$THEME" \
        -p "Bluetooth" \
        -mesg "$1"
}

is_powered() {
    bluetoothctl show 2>/dev/null |
        grep -q 'Powered: yes'
}

get_property() {
    local info="$1"
    local property="$2"

    printf '%s\n' "$info" |
        awk -v key="$property" '
            $1 == key ":" {
                sub(/^[[:space:]]*[^:]+:[[:space:]]*/, "")
                print
                exit
            }
        '
}

device_icon() {
    case "$1" in
        audio-headphones|audio-headset|audio-card)
            printf '%s' "$ICON_HEADPHONE"
            ;;
        phone)
            printf '%s' "$ICON_PHONE"
            ;;
        input-mouse)
            printf '%s' "$ICON_MOUSE"
            ;;
        input-keyboard)
            printf '%s' "$ICON_KEYBOARD"
            ;;
        *)
            printf '%s' "$ICON_BT"
            ;;
    esac
}

open_settings() {
    blueman-manager 9>&- </dev/null >/dev/null 2>&1 &
}

# ============================================================
# Power management
# ============================================================

set_power() {
    local state="$1"
    local expected message
    local transition_pid
    local success=false

    case "$state" in
        on)
            expected="yes"
            message="Turning on Bluetooth..."
            ;;
        off)
            expected="no"
            message="Turning off Bluetooth..."
            ;;
        *)
            return 1
            ;;
    esac

    # Display temporary transition window.
    rofi -e "$message" \
        -theme "$THEME" \
        -theme-str 'window { width: 380px; }
                    textbox { horizontal-align: 0.5; }' \
        9>&- </dev/null >/dev/null 2>&1 &

    transition_pid=$!

    # A remembered rfkill soft block is different from BlueZ Powered=no.
    # Lift only Bluetooth soft blocks on an explicit ON request. Never
    # touch WLAN, hard blocks, paired devices, or block the radio on OFF.
    if [[ "$state" == on ]]; then
        rfkill unblock bluetooth >/dev/null 2>&1 || true
    fi

    # Request the hardware power transition.
    bluetoothctl --timeout 10 power "$state" \
        >/dev/null 2>&1 || true

    # Verify the actual controller state.
    for ((i=0; i<20; i++)); do

        if bluetoothctl show 2>/dev/null |
            grep -q "Powered: $expected"; then

            success=true
            break
        fi

        sleep 0.25
    done

    # Close only our temporary transition window.
    kill "$transition_pid" 2>/dev/null || true
    wait "$transition_pid" 2>/dev/null || true

    if [[ "$success" == "true" ]]; then
        return 0
    fi

    notify "Bluetooth error" \
        "Power transition failed. Check the Bluetooth hardware switch or rfkill status."

    return 1
}

# ============================================================
# Device discovery
# ============================================================

scan_devices() {
    (
        notify "Bluetooth discovery" \
            "Scanning for ${SCAN_TIMEOUT} seconds."

        if bluetoothctl --timeout "$SCAN_TIMEOUT" scan on \
            >/dev/null 2>&1; then

            notify "Bluetooth discovery" \
                "Scan finished. Reopen or refresh the menu."
        else
            notify "Bluetooth discovery" \
                "Scan ended. Refresh to check available devices."
        fi
    ) 9>&- </dev/null >/dev/null 2>&1 &
}

# ============================================================
# Device connection management
# ============================================================

connect_device() {
    local mac="$1"
    local name="$2"

    (
        notify "Bluetooth" "Connecting to $name..."

        bluetoothctl --timeout "$CONNECTION_TIMEOUT" \
            connect "$mac" >/dev/null 2>&1 || true

        if bluetoothctl info "$mac" |
            grep -q 'Connected: yes'; then

            notify "Bluetooth connected" "$name"
        else
            notify "Bluetooth connection failed" "$name"
        fi
    ) 9>&- </dev/null >/dev/null 2>&1 &
}

disconnect_device() {
    local mac="$1"
    local name="$2"

    (
        bluetoothctl --timeout "$CONNECTION_TIMEOUT" \
            disconnect "$mac" >/dev/null 2>&1 || true

        if bluetoothctl info "$mac" |
            grep -q 'Connected: no'; then

            notify "Bluetooth disconnected" "$name"
        else
            notify "Bluetooth disconnection failed" "$name"
        fi
    ) 9>&- </dev/null >/dev/null 2>&1 &
}

remove_device() {
    local mac="$1"
    local name="$2"
    local answer

    answer=$(
        printf '%s\n' "Cancel" "Remove device" |
            show_menu "Remove $name?"
    ) || return 1

    if [[ "$answer" == "Remove device" ]]; then
        if bluetoothctl --timeout 10 remove "$mac" \
            >/dev/null 2>&1; then

            notify "Bluetooth device removed" "$name"
        else
            notify "Bluetooth removal failed" "$name"
        fi
    fi
}

# ============================================================
# Device enumeration
# ============================================================

list_devices() {
    local line mac name info
    local paired connected icon label rank

    while IFS= read -r line; do

        [[ "$line" == Device\ * ]] || continue

        line="${line#Device }"
        mac="${line%% *}"
        name="${line#* }"

        # Validate device address.
        [[ "$mac" =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]] \
            || continue

        info=$(bluetoothctl info "$mac" 2>/dev/null) \
            || continue

        paired=$(get_property "$info" "Paired")
        connected=$(get_property "$info" "Connected")
        icon=$(device_icon "$(get_property "$info" "Icon")")

        # Protect tab-separated internal records.
        name="${name//$'\t'/ }"

        label="$icon  $name"
        rank=2

        if [[ "$connected" == "yes" ]]; then
            label+="  $ICON_CHECK Connected"
            rank=0
        elif [[ "$paired" == "yes" ]]; then
            label+="  $ICON_SAVED Saved"
            rank=1
        else
            label+="  Available"
        fi

        printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$rank" "$label" "$mac" "$name" \
            "$paired" "$connected"

    done < <(bluetoothctl devices 2>/dev/null)

}

# ============================================================
# Device details
# ============================================================

show_details() {
    local mac="$1"
    local name="$2"

    bluetoothctl info "$mac" |
        rofi -dmenu -i -no-custom \
            -theme "$THEME" \
            -p "Device details" \
            -mesg "$name" \
            >/dev/null || true
}

# ============================================================
# Main menu
# ============================================================

while true; do

    if ! is_powered; then

        CHOICE=$(
            printf '%s\n' \
                "$ICON_BT  Enable Bluetooth" \
                "$ICON_SETTINGS  Bluetooth settings" \
                "$ICON_CLOSE  Close" |
                show_menu "Bluetooth disabled"
        ) || exit 0

        case "$CHOICE" in
            *"Enable Bluetooth")
                set_power on || true
               ;;
            *"Bluetooth settings")
                open_settings
                exit 0
                ;;
            *)
                exit 0
                ;;
        esac

        continue
    fi

    DEVICES=$(list_devices | sort -t $'\t' -k1,1n -k2,2)

    CHOICE=$(
        {
            if [[ -n "$DEVICES" ]]; then
                printf '%s\n' "$DEVICES" | cut -f2
            fi

            printf '%s\n' \
                "$ICON_SCAN  Scan for devices" \
                "$ICON_REFRESH  Refresh" \
                "$ICON_OFF  Disable Bluetooth" \
                "$ICON_SETTINGS  Bluetooth settings" \
                "$ICON_CLOSE  Close"
        } | show_menu "Bluetooth enabled"
    ) || exit 0

    case "$CHOICE" in
        "$ICON_SCAN  Scan for devices")
            scan_devices
            continue
            ;;
        "$ICON_REFRESH  Refresh")
            continue
            ;;
        "$ICON_OFF  Disable Bluetooth")
            set_power off || true
            continue
            ;;
        "$ICON_SETTINGS  Bluetooth settings")
            open_settings
            exit 0
            ;;
        "$ICON_CLOSE  Close")
            exit 0
            ;;
    esac

    while IFS=$'\t' read -r rank label mac name paired connected; do

        [[ "$CHOICE" == "$label" ]] || continue

        if [[ "$connected" == "yes" ]]; then

            ACTION=$(
                printf '%s\n' \
                    "$ICON_INFO  Device details" \
                    "$ICON_OFF  Disconnect" \
                    "$ICON_REMOVE  Remove device" \
                    "$ICON_BACK  Back" |
                    show_menu "$name"
            ) || exit 0

            case "$ACTION" in
                *"Device details")
                    show_details "$mac" "$name"
                    ;;
                *"Disconnect")
                    disconnect_device "$mac" "$name"
                    exit 0
                    ;;
                *"Remove device")
                    remove_device "$mac" "$name" || exit 0
                    ;;
            esac

        elif [[ "$paired" == "yes" ]]; then

            connect_device "$mac" "$name"
            exit 0

        else

            ACTION=$(
                printf '%s\n' \
                    "$ICON_BT  Pair using Blueman" \
                    "$ICON_INFO  Device details" \
                    "$ICON_BACK  Back" |
                    show_menu "$name"
            ) || exit 0

            case "$ACTION" in
                *"Pair using Blueman")
                    open_settings
                    exit 0
                    ;;
                *"Device details")
                    show_details "$mac" "$name"
                    ;;
            esac

        fi

        break

    done <<< "$DEVICES"

done
