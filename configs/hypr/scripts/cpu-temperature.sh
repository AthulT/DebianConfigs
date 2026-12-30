#!/bin/sh

set -eu

# ==================================================
# PORTABLE WAYBAR CPU TEMPERATURE
# ==================================================

. "$HOME/.config/hypr/scripts/hardware.sh"

CRITICAL=85

# Alternative critical thresholds:
# CRITICAL=80
# CRITICAL=90

hide_module() {
    printf '%s\n' '{"text":"","tooltip":"","class":"unavailable"}'
    exit 0
}

SENSOR=$(hardware_cpu_sensor) || hide_module

RAW=$(cat "$SENSOR" 2>/dev/null) || hide_module

case "$RAW" in
    ""|*[!0-9-]*)
        hide_module
        ;;
esac

TEMPERATURE=$(LC_ALL=C awk -v raw="$RAW" '
    BEGIN {
        if (raw !~ /^-?[0-9]+$/ ||
            raw < -40000 || raw > 150000)
            exit 1

        printf "%.0f", raw / 1000
    }
') || hide_module

CLASS=normal

if [ "$RAW" -ge "$((CRITICAL * 1000))" ]; then
    CLASS=critical
fi

DIRECTORY=$(dirname "$SENSOR")

if [ -r "$DIRECTORY/name" ]; then
    DRIVER=$(cat "$DIRECTORY/name")
elif [ -r "$DIRECTORY/type" ]; then
    DRIVER=$(cat "$DIRECTORY/type")
else
    DRIVER=custom
fi

LABEL="CPU temperature"

if [ -r "${SENSOR%_input}_label" ]; then
    LABEL=$(cat "${SENSOR%_input}_label")
fi

TOOLTIP=$(printf '%s: %s°C\nDriver: %s\nSensor: %s\nCritical threshold: %s°C' \
    "$LABEL" "$TEMPERATURE" "$DRIVER" "$SENSOR" "$CRITICAL")

jq -cn \
    --arg text " ${TEMPERATURE}°C" \
    --arg tooltip "$TOOLTIP" \
    --arg class "$CLASS" \
    '{text: $text, tooltip: $tooltip, class: $class}'
