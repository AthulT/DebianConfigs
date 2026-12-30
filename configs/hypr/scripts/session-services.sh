#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# Hyprland graphical service lifecycle
# ============================================================

UNITS=(
    swaync.service
    hyprpolkitagent.service
)

session_signature="${HYPRLAND_INSTANCE_SIGNATURE:-}"

session_log()
{
    printf "%s\n" "$*" | systemd-cat -t debianconfigs-session || true
}


manager_signature()
{
    systemctl --user show-environment |
        sed -n 's/^HYPRLAND_INSTANCE_SIGNATURE=//p'
}

session_start()
{
    if [[ -z "$session_signature" ||
          -z "${WAYLAND_DISPLAY:-}" ]]; then
        echo "No Hyprland graphical environment." >&2
        return 1
    fi

    if ! hyprctl monitors >/dev/null 2>&1; then
        echo "No reachable Hyprland instance." >&2
        return 1
    fi

    local current_signature

    current_signature=$(manager_signature)

    if [[ -n "$current_signature" &&
          "$current_signature" != "$session_signature" ]]; then

        echo "Different Hyprland session identifier detected." >&2
        echo "Refusing to take over graphical services." >&2
        return 1
    fi

    export XDG_CURRENT_DESKTOP=Hyprland
    export XDG_SESSION_TYPE=wayland

    session_log "START requested: $session_signature"

    systemctl --user import-environment \
        WAYLAND_DISPLAY \
        XDG_CURRENT_DESKTOP \
        XDG_SESSION_TYPE \
        HYPRLAND_INSTANCE_SIGNATURE

    systemctl --user start "${UNITS[@]}"
    session_log "START completed: $session_signature"

}

session_stop()
{
    local current_signature

    current_signature=$(manager_signature)

    if [[ -z "$session_signature" ||
          "$current_signature" != "$session_signature" ]]; then

        echo "Session ownership mismatch; cleanup skipped."
        return 0
    fi

    session_log "STOP requested: $session_signature"

    systemctl --user stop "${UNITS[@]}"

    systemctl --user unset-environment \
        HYPRLAND_INSTANCE_SIGNATURE
    session_log "STOP completed: $session_signature"
}

session_status()
{
    printf 'Current session: %s\n' \
        "${session_signature:-unavailable}"

    printf 'Manager session: %s\n' \
        "$(manager_signature)"

    for unit in "${UNITS[@]}"; do
        printf '%s: ' "$unit"
        systemctl --user is-active "$unit" || true
    done
}

case "${1:-}" in
    start)
        session_start
        ;;
    stop)
        session_stop
        ;;
    status)
        session_status
        ;;
    *)
        echo "Usage: $0 {start|stop|status}" >&2
        exit 2
        ;;
esac
