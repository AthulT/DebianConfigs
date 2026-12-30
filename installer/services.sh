#!/usr/bin/env bash

# ============================================================
# DebianConfigs service configuration
# ============================================================

SERVICES_CHANGED=0
SERVICES_SKIPPED=0
SERVICES_DEFERRED=0

services_ctl()
{
    local scope="$1"
    shift

    case "$scope" in
        system)
            systemctl "$@"
            ;;
        user)
            systemctl --user "$@"
            ;;
        *)
            die "Invalid service scope: $scope"
            ;;
    esac
}

services_run()
{
    local scope="$1"
    shift

    case "$scope" in
        system)
            run sudo systemctl "$@"
            ;;
        user)
            run systemctl --user "$@"
            ;;
        *)
            die "Invalid service scope: $scope"
            ;;
    esac
}

services_available()
{
    local scope="$1"
    local unit="$2"
    local state

    state=$(services_ctl "$scope" show "$unit" \
        -p LoadState --value 2>/dev/null) ||
        return 1

    [[ "$state" == loaded ]]
}

services_enable()
{
    local scope="$1"
    local unit="$2"
    local state

    if ! services_available "$scope" "$unit"; then
        warn "Service unavailable: $scope/$unit"
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
        return 0
    fi

    state=$(services_ctl "$scope" is-enabled "$unit" \
        2>/dev/null) || true

    case "$state" in
        enabled)
            log "Already enabled: $scope/$unit"
            SERVICES_SKIPPED=$((SERVICES_SKIPPED + 1))
            ;;
        disabled|enabled-runtime)
            services_run "$scope" enable "$unit" ||
                die "Could not enable $scope/$unit"

            SERVICES_CHANGED=$((SERVICES_CHANGED + 1))
            ;;
        static|indirect|alias|generated)
            log "Preserving activation: $scope/$unit ($state)"
            SERVICES_SKIPPED=$((SERVICES_SKIPPED + 1))
            ;;
        masked|masked-runtime)
            warn "Preserving masked service: $scope/$unit"
            SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
            ;;
        *)
            warn "Unexpected enablement state: $scope/$unit ($state)"
            SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
            ;;
    esac
}

services_start()
{
    local scope="$1"
    local unit="$2"
    local state

    if ! services_available "$scope" "$unit"; then
        warn "Cannot start unavailable service: $scope/$unit"
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
        return 0
    fi

    state=$(services_ctl "$scope" is-enabled "$unit" \
        2>/dev/null) || true

    case "$state" in
        masked|masked-runtime)
            warn "Not starting masked service: $scope/$unit"
            SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
            return 0
            ;;
    esac

    if services_ctl "$scope" is-active --quiet "$unit"; then
        log "Already active: $scope/$unit"
        SERVICES_SKIPPED=$((SERVICES_SKIPPED + 1))
        return 0
    fi

    services_run "$scope" start "$unit" ||
        die "Could not start $scope/$unit"

    SERVICES_CHANGED=$((SERVICES_CHANGED + 1))
}

services_user_manager_available()
{
    systemctl --user show-environment \
        >/dev/null 2>&1
}

services_hyprland_session()
{
    [[ "${XDG_SESSION_TYPE:-}" == wayland ]] &&
    [[ -n "${WAYLAND_DISPLAY:-}" ]] &&
    [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] &&
    command -v hyprctl >/dev/null 2>&1 &&
    hyprctl monitors >/dev/null 2>&1
}

services_bluetooth_present()
{
    local controller

    for controller in /sys/class/bluetooth/hci*; do
        [[ -e "$controller" ]] && return 0
    done

    return 1
}

services_network_safe()
{
    local file

    if systemctl is-active --quiet systemd-networkd.service; then
        warn "systemd-networkd is active."
        return 1
    fi

    if [[ -r /etc/network/interfaces ]]; then
        if grep -Eq \
            '^[[:space:]]*iface[[:space:]]+[^[:space:]]+' \
            /etc/network/interfaces; then

            if grep -E \
                '^[[:space:]]*iface[[:space:]]+' \
                /etc/network/interfaces |
                grep -qvE \
                '^[[:space:]]*iface[[:space:]]+lo[[:space:]]'; then

                warn "Legacy network interfaces are configured."
                return 1
            fi
        fi
    fi

    for file in /etc/network/interfaces.d/*; do
        [[ -f "$file" ]] || continue

        warn "Additional network configuration exists: $file"
        return 1
    done

    return 0
}

services_system()
{
    log "Configuring system services."

    if systemctl is-active --quiet NetworkManager.service; then
        services_enable system NetworkManager.service

        log "Preserving running NetworkManager."
        SERVICES_SKIPPED=$((SERVICES_SKIPPED + 1))

    elif services_network_safe; then
        services_enable system NetworkManager.service
        services_start system NetworkManager.service

    else
        warn "NetworkManager activation deferred."
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
    fi

    services_enable system bluetooth.service

    if services_bluetooth_present; then
        services_start system bluetooth.service
    else
        log "No Bluetooth controller detected; startup deferred."
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
    fi

    log "Preserving AccountsService and Polkit activation."
    log "Preserving existing display manager."
}

services_user()
{
    local unit

    if ! services_user_manager_available; then
        warn "Systemd user manager unavailable."
        warn "User service configuration deferred."
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
        return 0
    fi

    log "Configuring user audio services."

    # Avoid starting a competing audio server.
    if systemctl --user is-active --quiet pulseaudio.service; then
        warn "Standalone PulseAudio is active."
        warn "PipeWire audio activation deferred."
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
    else
        for unit in \
            pipewire.socket \
            pipewire-pulse.socket \
            wireplumber.service
        do
            services_enable user "$unit"
            services_start user "$unit"
        done
    fi

    services_enable user swaync.service
    services_enable user hyprpolkitagent.service

    if services_hyprland_session; then
        services_start user swaync.service

        # Hyprpolkitagent is also started by Hyprland autostart.
        # Avoid introducing another agent during installation.
        if services_ctl user is-active --quiet \
            hyprpolkitagent.service; then

            log "Hyprpolkitagent already active."
            SERVICES_SKIPPED=$((SERVICES_SKIPPED + 1))
        else
            log "Hyprpolkitagent startup deferred to next Hyprland login."
            SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
        fi
    else
        log "No active Hyprland session."
        log "Graphical service startup deferred."
        SERVICES_DEFERRED=$((SERVICES_DEFERRED + 1))
    fi

    log "Preserving desktop portal activation."
    log "Preserving GNOME Keyring activation."
}

services_configure()
{
    SERVICES_CHANGED=0
    SERVICES_SKIPPED=0
    SERVICES_DEFERRED=0

    command -v systemctl >/dev/null 2>&1 ||
        die "systemctl is unavailable."

    services_system
    services_user

    printf '\n=== Service configuration summary ===\n'
    printf 'Changes:  %d\n' "$SERVICES_CHANGED"
    printf 'Skipped:  %d\n' "$SERVICES_SKIPPED"
    printf 'Deferred: %d\n' "$SERVICES_DEFERRED"

    log "Service configuration completed."
}
