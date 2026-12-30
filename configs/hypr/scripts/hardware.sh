#!/bin/sh

# ==================================================
# LOCAL HARDWARE CONFIGURATION READER
# ==================================================

HARDWARE_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/hypr-local/hardware.conf"

# Retrieve a setting without executing the config file.
hardware_get() {
    local key="$1"
    local default="${2:-}"
    local value

    if [ ! -r "$HARDWARE_CONFIG" ]; then
        printf '%s\n' "$default"
        return 0
    fi

    value=$(awk -v key="$key" '
        /^[[:space:]]*#/ { next }

        {
            pos = index($0, "=")

            if (pos == 0)
                next

            name = substr($0, 1, pos - 1)
            val = substr($0, pos + 1)

            gsub(/^[[:space:]]+|[[:space:]]+$/, "", name)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)

            if (name == key && val != "")
                result = val
        }

        END {
            print result
        }
    ' "$HARDWARE_CONFIG")

    printf '%s\n' "${value:-$default}"
}

# Retrieve a numeric setting within an allowed range.
hardware_number() {
    local key="$1"
    local default="$2"
    local minimum="$3"
    local maximum="$4"
    local value

    value=$(hardware_get "$key" "$default")

    LC_ALL=C awk \
        -v value="$value" \
        -v fallback="$default" \
        -v minimum="$minimum" \
        -v maximum="$maximum" '
        BEGIN {
            if (value ~ /^[0-9]+([.][0-9]+)?$/ &&
                value >= minimum &&
                value <= maximum)
                print value
            else
                print fallback
        }
    '
}

# ==================================================
# INTERNAL DISPLAY DETECTION
# ==================================================

hardware_internal_output() {
    local monitors="$1"
    local configured

    configured=$(hardware_get INTERNAL_OUTPUT auto)

    # Prefer the explicitly configured connector,
    # provided that it is currently available.
    if [ "$configured" != "auto" ]; then
        if printf '%s\n' "$monitors" |
            jq -e --arg output "$configured" \
                'any(.[]; .name == $output)' >/dev/null; then
            printf '%s\n' "$configured"
            return 0
        fi
    fi

    # Automatically detect common internal connectors.
    printf '%s\n' "$monitors" |
        jq -r '
            [.[] |
                select(.name | test("^(eDP|LVDS|DSI)(-|$)"; "i")) |
                .name
            ][0] // empty
        '
}

# ==================================================
# BACKLIGHT DEVICE DETECTION
# ==================================================

hardware_backlight_device() {
    local configured
    local device
    local name
    local type
    local preferred_type

    configured=$(hardware_get BACKLIGHT_DEVICE auto)

    # Prefer an explicitly configured backlight.
    if [ "$configured" != "auto" ]; then
        case "$configured" in
            ""|*[!a-zA-Z0-9_.-]*)
                return 1
                ;;
        esac

        if [ -r "/sys/class/backlight/$configured/max_brightness" ]; then
            printf '%s\n' "$configured"
            return 0
        fi
    fi

    # Prefer native hardware backlight interfaces.
    # Fall back to platform and firmware interfaces.
    for preferred_type in raw platform firmware; do
        for device in /sys/class/backlight/*; do
            [ -r "$device/max_brightness" ] || continue
            [ -r "$device/type" ] || continue

            type=$(cat "$device/type")

            if [ "$type" = "$preferred_type" ]; then
                name=${device##*/}
                printf '%s\n' "$name"
                return 0
            fi
        done
    done

    # Fallback for devices with an unknown type.
    for device in /sys/class/backlight/*; do
        [ -r "$device/max_brightness" ] || continue

        printf '%s\n' "${device##*/}"
        return 0
    done

    # No controllable backlight detected.
    return 1
}

# ==================================================
# CPU TEMPERATURE SENSOR DETECTION
# ==================================================

# Validate a temperature sensor reading.
hardware_valid_temperature() {
    [ -r "$1" ] || return 1

    LC_ALL=C awk '
        NR == 1 && /^-?[0-9]+$/ {
            if ($1 >= -40000 && $1 <= 150000)
                valid = 1
        }

        END {
            exit !valid
        }
    ' "$1"
}

hardware_cpu_sensor() {
    local configured
    local driver
    local hwmon
    local sensor
    local label_file
    local label
    local preferred_label
    local zone
    local zone_type

    configured=$(hardware_get CPU_SENSOR auto)

    # Explicit sensor file override.
    if [ "$configured" != "auto" ]; then
        case "$configured" in
            /sys/*)
                if hardware_valid_temperature "$configured"; then
                    printf '%s\n' "$configured"
                    return 0
                fi
                ;;
        esac
    fi

    # Search known CPU temperature drivers.
    for driver in coretemp k10temp zenpower cpu_thermal thinkpad; do
        for hwmon in /sys/class/hwmon/hwmon*; do
            [ -r "$hwmon/name" ] || continue
            [ "$(cat "$hwmon/name")" = "$driver" ] || continue

            case "$driver" in
                coretemp)
                    preferred_label="Package"
                    ;;
                k10temp|zenpower)
                    preferred_label="Tdie Tctl"
                    ;;
                cpu_thermal|thinkpad)
                    preferred_label="CPU"
                    ;;
            esac

            for label in $preferred_label; do
                for label_file in "$hwmon"/temp*_label; do
                    [ -r "$label_file" ] || continue

                    case "$(cat "$label_file")" in
                        "$label"|"$label "*)
                            sensor="${label_file%_label}_input"

                            if hardware_valid_temperature "$sensor"; then
                                printf '%s\n' "$sensor"
                                return 0
                            fi
                            ;;
                    esac
                done
            done

            # Known CPU-only driver without labels.
            if [ "$driver" = "cpu_thermal" ]; then
                sensor="$hwmon/temp1_input"

                if hardware_valid_temperature "$sensor"; then
                    printf '%s\n' "$sensor"
                    return 0
                fi
            fi
        done
    done

    # Fallback to recognised CPU thermal zones.
    for zone in /sys/class/thermal/thermal_zone*; do
        [ -r "$zone/type" ] || continue

        zone_type=$(cat "$zone/type")

        case "$zone_type" in
            x86_pkg_temp|cpu_thermal|cpu-thermal|cpu)
                if hardware_valid_temperature "$zone/temp"; then
                    printf '%s\n' "$zone/temp"
                    return 0
                fi
                ;;
        esac
    done

    # No recognised CPU temperature sensor.
    return 1
}
