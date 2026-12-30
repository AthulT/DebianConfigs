#!/usr/bin/env bash

# ============================================================
# DebianConfigs preflight checks
# Sourced by install.sh
# ============================================================

require_command()
{
    command -v "$1" >/dev/null 2>&1 ||
        die "Required command not found: $1"
}

validate_absolute_path()
{
    local name="$1"
    local value="$2"

    [[ "$value" == /* ]] ||
        die "$name must be an absolute path: $value"

    [[ "$value" != "/" ]] ||
        die "$name must not point to the filesystem root."
}

preflight_os()
{
    [[ -r /etc/os-release ]] ||
        die "Cannot identify operating system."

    local ID=""
    local VERSION_CODENAME=""
    local PRETTY_NAME=""

    source /etc/os-release

    [[ "$ID" == "debian" ]] ||
        die "This installer currently supports Debian only."

    case "$VERSION_CODENAME" in
        forky|sid)
            log "Supported operating system: $PRETTY_NAME"
            ;;
        *)
            die "Unsupported Debian release: $VERSION_CODENAME"
            ;;
    esac
}

preflight_paths()
{
    validate_absolute_path HOME "$HOME"
    validate_absolute_path REPO_DIR "$REPO_DIR"
    validate_absolute_path CONFIG_HOME "$CONFIG_HOME"
    validate_absolute_path DATA_HOME "$DATA_HOME"
    validate_absolute_path STATE_HOME "$STATE_HOME"

    [[ -d "$HOME" && -w "$HOME" ]] ||
        die "Home directory is not writable."

    log "User directory validation passed."
}

preflight_commands()
{
    require_command diff
    local command

    for command in \
        bash \
        awk \
        sed \
        grep \
        sort \
        find \
        mkdir \
        mktemp \
        realpath \
        flock \
        tee
    do
        require_command "$command"
    done

    if [[ "$MODE" != "rollback" ]]; then
        require_command git
    fi

    case "$MODE" in
        full|packages|update)
            require_command apt-get
            require_command apt-cache
            require_command dpkg-query
            require_command sudo
            ;;
    esac

    log "Bootstrap command validation passed."
}

preflight_disk()
{
    local available

    available=$(df -Pk "$HOME" |
        awk 'NR == 2 {print $4}')

    [[ "$available" =~ ^[0-9]+$ ]] ||
        die "Unable to determine available disk space."

    log "Available home storage: $((available / 1024)) MiB"

    if (( available < 2097152 )); then
        warn "Less than 2 GiB available in the home filesystem."
    fi

    # APT performs its own package storage checks.
    # This is an advisory check, not a package size estimate.
}

preflight_session()
{
    log "Architecture: $(uname -m)"
    log "Desktop: ${XDG_CURRENT_DESKTOP:-not detected}"
    log "Session: ${XDG_SESSION_TYPE:-not detected}"

    if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
        log "No active Wayland session detected."
        log "Offline hardware detection will be used where possible."
    fi
}

preflight()
{
    log "Starting preflight checks."

    (( EUID != 0 )) ||
        die "Do not execute the installer as root."

    preflight_os
    preflight_paths
    preflight_commands
    preflight_disk
    preflight_session

    log "Preflight checks completed."
}
