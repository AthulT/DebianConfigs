#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# DebianConfigs Installer
# Target: Debian Forky/Sid
# Tested desktop: Hyprland 0.57.2
# ============================================================

INSTALLER_VERSION="0.1.0-dev"

REPO_URL="https://github.com/AthulT/DebianConfigs.git"
REPO_BRANCH="main"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

REPO_DIR="${DEBIANCONFIGS_REPO_DIR:-$HOME/DebianConfigs}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

STATE_DIR="$STATE_HOME/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
LOG_DIR="$STATE_DIR/logs"

MODE="full"
MODE_SELECTED=0
DRY_RUN=0
ASSUME_YES=0

MANAGED_CONFIGS=(
    hypr
    waybar
    kitty
    rofi
    swaync
    swayosd
    themes
)

# ============================================================
# Logging
# ============================================================

log()
{
    printf '[INFO] %s\n' "$*"
}

warn()
{
    printf '[WARN] %s\n' "$*" >&2
}

die()
{
    printf '[ERROR] %s\n' "$*" >&2
    exit 1
}

on_error()
{
    local status="$1"
    local line="$2"

    printf '[ERROR] Installer failed at line %s (status %s)\n' \
        "$line" "$status" >&2

    exit "$status"
}

trap 'on_error "$?" "$LINENO"' ERR

# ============================================================
# Command execution
# ============================================================

run()
{
    if (( DRY_RUN )); then
        printf '[DRY-RUN]'
        printf ' %q' "$@"
        printf '\n'
        return 0
    fi

    "$@"
}

# ============================================================
# Help
# ============================================================

usage()
{
    cat <<HELP
DebianConfigs Installer $INSTALLER_VERSION

Usage:
  bash install.sh [OPTIONS]

Installation modes:
  Default           Complete installation
  --packages-only   Install required Debian packages
  --configs-only    Deploy configurations and assets
  --update          Update an existing installation
  --rollback        Restore backed-up user configurations

General options:
  --dry-run         Preview operations without making changes
  --yes             Skip supported confirmation prompts
  --help            Show this help message
  --version         Show installer version

Environment overrides:
  DEBIANCONFIGS_REPO_DIR
  XDG_CONFIG_HOME
  XDG_DATA_HOME
  XDG_STATE_HOME

Repository:
  $REPO_URL

Managed configurations:
  hypr, waybar, kitty, rofi, swaync, swayosd, themes

Legacy i3 and Sway configurations are not managed.

All repository fonts are preserved.

HELP
}

# ============================================================
# Argument parsing
# ============================================================

select_mode()
{
    if (( MODE_SELECTED )); then
        die "Installation modes cannot be combined."
    fi

    MODE="$1"
    MODE_SELECTED=1
}

parse_args()
{
    while (( $# > 0 )); do
        case "$1" in
            --packages-only)
                select_mode packages
                ;;
            --configs-only)
                select_mode configs
                ;;
            --update)
                select_mode update
                ;;
            --rollback)
                select_mode rollback
                ;;
            --dry-run)
                DRY_RUN=1
                ;;
            --yes)
                ASSUME_YES=1
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            --version)
                printf '%s\n' "$INSTALLER_VERSION"
                exit 0
                ;;
            *)
                die "Unknown argument: $1"
                ;;
        esac

        shift
    done
}

# ============================================================
# Repository discovery
# ============================================================

discover_repository()
{
    if [[ -d "$SCRIPT_DIR/configs/hypr" &&
          -f "$SCRIPT_DIR/installer/packages.txt" ]]; then

        REPO_DIR="$SCRIPT_DIR"
    fi

    MODULE_DIR="$REPO_DIR/installer"
    PACKAGE_MANIFEST="$MODULE_DIR/packages.txt"
}

# ============================================================
# Installer state
# ============================================================

initialise_state()
{
    if (( DRY_RUN )); then
        log "Dry-run: no state directories or logs created."
        return 0
    fi

    path_validate_directory "$STATE_HOME"
    path_validate_directory "$STATE_DIR"
    path_validate_directory "$BACKUP_DIR"
    path_validate_directory "$LOG_DIR"
    path_validate_regular_file "$STATE_DIR/install.lock"

    umask 077

    mkdir -p "$STATE_DIR" "$BACKUP_DIR" "$LOG_DIR"

    exec 9>>"$STATE_DIR/install.lock"

    flock -n 9 ||
        die "Another installer instance is running."

    LOG_FILE="$(mktemp "$LOG_DIR/install-XXXXXXXX.log")"

    exec > >(tee -a "$LOG_FILE") 2>&1

    log "Installation log: $LOG_FILE"
}

# ============================================================
# Installation plan
# ============================================================

show_plan()
{
    printf '\n'
    printf '%s\n' '============================================'
    printf '%s\n' '       DebianConfigs Installation Plan'
    printf '%s\n' '============================================'

    printf 'Version:       %s\n' "$INSTALLER_VERSION"
    printf 'Mode:          %s\n' "$MODE"
    printf 'Dry-run:       %s\n' "$DRY_RUN"
    printf 'Repository:    %s\n' "$REPO_DIR"
    printf 'Branch:        %s\n' "$REPO_BRANCH"
    printf 'Configuration: %s\n' "$CONFIG_HOME"
    printf 'Data:          %s\n' "$DATA_HOME"
    printf 'State:         %s\n' "$STATE_DIR"
    printf 'Backups:       %s\n' "$BACKUP_DIR"
    printf 'Logs:          %s\n' "$LOG_DIR"

    printf '\nManaged configuration directories:\n'
    printf '  - %s\n' "${MANAGED_CONFIGS[@]}"

    printf '\nPlanned operations:\n'

    case "$MODE" in
        full)
            printf '  - Preflight checks\n'
            printf '  - Repository preparation\n'
            printf '  - Package installation\n'
            printf '  - Configuration backup\n'
            printf '  - Hardware detection\n'
            printf '  - Configuration deployment\n'
            printf '  - Font and wallpaper installation\n'
            printf '  - Service configuration\n'
            printf '  - Installation validation\n'
            ;;
        packages)
            printf '  - Preflight checks\n'
            printf '  - Repository preparation\n'
            printf '  - Package installation\n'
            ;;
        configs)
            printf '  - Preflight checks\n'
            printf '  - Configuration backup\n'
            printf '  - Hardware detection\n'
            printf '  - Configuration deployment\n'
            printf '  - Font and wallpaper installation\n'
            printf '  - Installation validation\n'
            ;;
        update)
            printf '  - Preflight checks\n'
            printf '  - Repository update\n'
            printf '  - Package reconciliation\n'
            printf '  - Configuration backup\n'
            printf '  - Configuration and asset update\n'
            printf '  - Installation validation\n'
            ;;
        rollback)
            printf '  - Locate previous installation backup\n'
            printf '  - Restore backed-up configurations\n'
            printf '  - Restore managed assets\n'
            printf '  - Validate restored configuration\n'
            ;;
    esac

    printf '\n'
}

# ============================================================
# Main entry point
# ============================================================

main()
{
    parse_args "$@"

    if (( EUID == 0 )); then
        die "Run as a normal user, not as root or with sudo."
    fi

    discover_repository
    show_plan

    # Development guard:
    # Remove only after all installer modules are implemented
    # and validated.

    if (( DRY_RUN )); then
        log "Dry-run framework completed successfully."
        warn "Installer modules are still under development."
        return 0
    fi

    die "Real installation is disabled during development."
}

main "$@"
