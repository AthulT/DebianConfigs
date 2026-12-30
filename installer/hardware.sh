#!/usr/bin/env bash

# ============================================================
# DebianConfigs installer hardware detection
# ============================================================

HW_INTERNAL_OUTPUT="auto"
HW_INTERNAL_MODE="preferred"
HW_INTERNAL_SCALE="1"
HW_INTERNAL_POSITION="0x0"

HW_SYS_ROOT="${HW_SYS_ROOT:-/sys}"

hardware_detect_live_display()
{
    local monitors
    local output
    local mode
    local scale

    command -v hyprctl >/dev/null 2>&1 ||
        return 1

    command -v jq >/dev/null 2>&1 ||
        return 1

    [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] ||
        return 1

    monitors=$(hyprctl -j monitors 2>/dev/null) ||
        return 1

    output=$(jq -er '
        [
            .[] |
            select(.name | test("^(eDP|LVDS|DSI)"))
        ] |
        first |
        .name
    ' <<< "$monitors") || return 1

    [[ "$output" =~ ^[a-zA-Z0-9_-]+$ ]] ||
        return 1

    mode=$(jq -er --arg output "$output" '
        .[] |
        select(.name == $output) |
        "\(.width)x\(.height)@\(.refreshRate)"
    ' <<< "$monitors") || return 1

    scale=$(jq -er --arg output "$output" '
        .[] |
        select(.name == $output) |
        .scale
    ' <<< "$monitors") || return 1

    [[ "$mode" =~ ^[0-9]+x[0-9]+@[0-9]+([.][0-9]+)?$ ]] ||
        return 1

    [[ "$scale" =~ ^[0-9]+([.][0-9]+)?$ ]] ||
        return 1

    HW_INTERNAL_OUTPUT="$output"
    HW_INTERNAL_MODE="$mode"
    HW_INTERNAL_SCALE="$scale"

    log "Internal display detected through Hyprland IPC."

    return 0
}

hardware_detect_drm_display()
{
    local connector
    local name
    local status

    for connector in "$HW_SYS_ROOT"/class/drm/card*-*; do
        [[ -d "$connector" ]] || continue

        name="${connector##*/}"
        name="${name#*-}"

        case "$name" in
            eDP-*|LVDS-*|DSI-*)
                ;;
            *)
                continue
                ;;
        esac

        [[ -r "$connector/status" ]] || continue

        status=$(cat "$connector/status")

        [[ "$status" == "connected" ]] || continue

        [[ "$name" =~ ^[a-zA-Z0-9_-]+$ ]] ||
            continue

        HW_INTERNAL_OUTPUT="$name"

        # DRM mode lists do not reliably provide refresh rates.
        # Let Hyprland select the preferred mode.
        HW_INTERNAL_MODE="preferred"
        HW_INTERNAL_SCALE="1"

        log "Internal display detected through DRM sysfs."

        return 0
    done

    return 1
}

hardware_detect_display()
{
    HW_INTERNAL_OUTPUT="auto"
    HW_INTERNAL_MODE="preferred"
    HW_INTERNAL_SCALE="1"
    HW_INTERNAL_POSITION="0x0"

    if hardware_detect_live_display; then
        return 0
    fi

    if hardware_detect_drm_display; then
        return 0
    fi

    log "No internal display detected."
    log "Generic monitor configuration will be used."
}

hardware_report_power()
{
    local supply
    local type
    local name
    local batteries=0
    local adapters=0

    for supply in "$HW_SYS_ROOT"/class/power_supply/*; do
        [[ -r "$supply/type" ]] || continue

        type=$(cat "$supply/type")
        name="${supply##*/}"

        case "$type" in
            Battery)
                batteries=$((batteries + 1))
                log "Battery detected: $name"
                ;;
            Mains|USB|USB_C|USB_PD)
                adapters=$((adapters + 1))
                log "Power supply detected: $name ($type)"
                ;;
        esac
    done

    log "Battery devices: $batteries"
    log "External power supply devices: $adapters"
}

hardware_report_backlight()
{
    local device
    local maximum
    local count=0

    for device in "$HW_SYS_ROOT"/class/backlight/*; do
        [[ -r "$device/max_brightness" ]] || continue

        maximum=$(cat "$device/max_brightness")

        count=$((count + 1))

        log "Backlight: ${device##*/}, maximum=$maximum"
    done

    if (( count == 0 )); then
        log "No backlight devices detected."
    fi

    log "Runtime backlight selection: auto"
}

hardware_report_sensors()
{
    local sensor
    local driver

    for sensor in "$HW_SYS_ROOT"/class/hwmon/hwmon*; do
        [[ -r "$sensor/name" ]] || continue

        driver=$(cat "$sensor/name")

        log "Hardware sensor: $driver"
    done

    log "Runtime CPU temperature selection: auto"
}

hardware_report_input()
{
    local devices

    if command -v hyprctl >/dev/null 2>&1 &&
       command -v jq >/dev/null 2>&1 &&
       [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then

        if devices=$(hyprctl -j devices 2>/dev/null); then
            jq -r '
                .mice[]? |
                "Pointer device: \(.name)"
            ' <<< "$devices" || true
        fi
    fi

    log "TrackPoint override: auto"
    log "Touchpad override: auto"
}

hardware_detect()
{
    log "Starting hardware detection."

    hardware_detect_display
    hardware_report_power
    hardware_report_backlight
    hardware_report_sensors
    hardware_report_input

    printf '\n=== Detected display configuration ===\n'

    printf 'Internal output:   %s\n' "$HW_INTERNAL_OUTPUT"
    printf 'Internal mode:     %s\n' "$HW_INTERNAL_MODE"
    printf 'Internal scale:    %s\n' "$HW_INTERNAL_SCALE"
    printf 'Internal position: %s\n' "$HW_INTERNAL_POSITION"

    log "Hardware detection completed."
}

hardware_write_config()
{
    local directory="$CONFIG_HOME/hypr-local"
    local destination="$directory/hardware.conf"
    local temporary

    # Preserve all existing machine-specific settings.
    if [[ -e "$destination" || -L "$destination" ]]; then
        log "Preserving existing hardware configuration."
        log "$destination"
        return 0
    fi

    if (( DRY_RUN )); then
        printf '[DRY-RUN] Generate: %s\n' "$destination"
        return 0
    fi

    mkdir -p -- "$directory"

    temporary=$(mktemp "$directory/.hardware-XXXXXXXX")

    chmod 600 "$temporary"

    cat > "$temporary" <<CONFIG
# DebianConfigs machine-specific hardware settings
# Generated by the installer.
# This file must remain outside Git.

# Internal display
INTERNAL_OUTPUT=$HW_INTERNAL_OUTPUT
INTERNAL_MODE=$HW_INTERNAL_MODE
INTERNAL_SCALE=$HW_INTERNAL_SCALE
INTERNAL_POSITION=$HW_INTERNAL_POSITION

# Alternative generic display configuration:
# INTERNAL_OUTPUT=auto
# INTERNAL_MODE=preferred
# INTERNAL_SCALE=1

# External displays
EXTERNAL_MODE=preferred
EXTERNAL_SCALE=1
EXTERNAL_POSITION=auto-right

# Alternative external scaling:
# EXTERNAL_SCALE=1.25

# Brightness
BACKLIGHT_DEVICE=auto
BRIGHTNESS_STEP=5
BRIGHTNESS_MIN=2
IDLE_DIM_PERCENT=2

# Alternative explicit backlight device:
# BACKLIGHT_DEVICE=intel_backlight
# BACKLIGHT_DEVICE=amdgpu_bl0

# CPU temperature
CPU_SENSOR=auto

# Alternative explicit CPU sensor:
# CPU_SENSOR=/sys/class/hwmon/hwmon0/temp1_input

# Input devices
TRACKPOINT_DEVICE=auto
TOUCHPAD_DEVICE=auto

# Alternative explicit input devices:
# TRACKPOINT_DEVICE=elan-trackpoint
# TOUCHPAD_DEVICE=elan-touchpad
CONFIG

    # Do not overwrite a configuration created concurrently.
    if ! ln -T -- "$temporary" "$destination"; then
        rm -f -- "$temporary"
        die "Could not safely create hardware configuration."
    fi

    rm -f -- "$temporary"

    log "Hardware configuration created: $destination"
}
