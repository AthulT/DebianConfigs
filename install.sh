#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# DebianConfigs Installer
# Target: Debian Forky/Sid
# Tested desktop: Hyprland 0.57.2
# ============================================================

INSTALLER_VERSION="1.1.0"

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
THEME_REQUEST=""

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
  --configs-only    Stow configurations and install assets
  --update          Update an existing installation
  --rollback        Restore latest verified installation snapshot

General options:
  --dry-run         Preview operations without making changes
  --yes             Skip installation confirmation and APT prompts
  --theme NAME      mocha, dune or hyprland (default: ask on first interactive install)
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

Desktop files are linked to configs/ using GNU Stow.
Rollback restores managed filesystem objects, not Git history.
Full/update installations provision greetd + tuigreet only when no graphical login exists.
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
            --theme)
                (( $# >= 2 )) || die "Missing theme name."
                [[ "$2" == mocha || "$2" == dune || "$2" == hyprland ]] || die "Unknown theme: $2"
                [[ -z "$THEME_REQUEST" ]] || die "Theme specified more than once."
                THEME_REQUEST="$2"
                shift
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
    if [[ -n "$THEME_REQUEST" && ( "$MODE" == packages || "$MODE" == rollback ) ]]; then
        die "--theme requires a configuration installation mode."
    fi
}

# ============================================================
# Repository discovery
# ============================================================

discover_repository()
{
    if [[ -z "${DEBIANCONFIGS_REPO_DIR:-}" &&
          -d "$SCRIPT_DIR/configs/hypr" &&
          -f "$SCRIPT_DIR/installer/packages.txt" ]]; then

        REPO_DIR="$SCRIPT_DIR"
    fi

    MODULE_DIR="$REPO_DIR/installer"
    PACKAGE_MANIFEST="$MODULE_DIR/packages.txt"
}

# ============================================================
# Installer state
# ============================================================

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
            printf '  - GNU Stow configuration deployment\n'
            printf '  - Font and wallpaper installation\n'
            printf '  - Systemd user manager reload\n'
            printf '  - Service configuration\n'
            printf '  - Installation validation\n'
            printf '  - System-wide lid and Bluetooth boot policy\n'
            printf '  - Conditional greetd + tuigreet provisioning\n'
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
            printf '  - GNU Stow configuration deployment\n'
            printf '  - Font and wallpaper installation\n'
            printf '  - Systemd user manager reload\n'
            printf '  - Installation validation\n'
            ;;
        update)
            printf '  - Preflight checks\n'
            printf '  - Repository update\n'
            printf '  - Package reconciliation\n'
            printf '  - Configuration backup\n'
            printf '  - Configuration and asset update\n'
            printf '  - Installation validation\n'
            printf '  - System-wide lid and Bluetooth boot policy\n'
            printf '  - Conditional greetd + tuigreet provisioning\n'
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
# Standalone bootstrap (no installer modules required)
# ============================================================

bootstrap_os()
{
    local ID="" VERSION_CODENAME=""
    [[ -r /etc/os-release ]] || die "Cannot identify operating system."
    source /etc/os-release
    [[ "$ID" == debian && ( "$VERSION_CODENAME" == forky || "$VERSION_CODENAME" == sid ) ]] ||
        die "This installer targets Debian Forky/Sid."
}

# Minimal self-contained path checks before loading repository modules.
bootstrap_path()
{
    local path="$1"
    [[ "$path" == /* && "$path" != / &&
       "$path" != *$'\t'* && "$path" != *$'\n'* && "$path" != *$'\r'* ]] ||
        die "Unsafe bootstrap path: $path"
    [[ "$(realpath -ms -- "$path")" == "$path" &&
       "$(realpath -m -- "$path")" == "$path" ]] ||
        die "Noncanonical or symlinked bootstrap path: $path"
    # realpath alone cannot detect a dangling link with a loop reliably.
    local current="" part
    local -a parts
    IFS=/ read -r -a parts <<< "${path#/}"
    for part in "${parts[@]}"; do
        current="$current/$part"
        [[ ! -L "$current" ]] || die "Symlinked bootstrap path: $current"
        if [[ "$current" != "$path" && -e "$current" && ! -d "$current" ]]; then
            die "Invalid ancestor: $current"
        fi
    done
}

bootstrap_paths()
{
    local path name protected
    local -a managed=()
    for path in "$HOME" "$REPO_DIR" "$CONFIG_HOME" "$DATA_HOME" "$STATE_HOME" \
                "$STATE_DIR" "$BACKUP_DIR" "$LOG_DIR"; do
        bootstrap_path "$path"
        [[ ! -e "$path" || -d "$path" ]] || die "Expected directory: $path"
    done
    [[ -d "$HOME" && -w "$HOME" ]] || die "Home directory is not writable."
    bootstrap_path "$STATE_DIR/install.lock"
    [[ ! -e "$STATE_DIR/install.lock" || -f "$STATE_DIR/install.lock" ]] ||
        die "Invalid installer lock file."
    for name in "${MANAGED_CONFIGS[@]}"; do
        managed+=("$CONFIG_HOME/$name")
    done
    managed+=("$CONFIG_HOME/hypr-local/hardware.conf"
              "$DATA_HOME/fonts/DebianConfigs" "$DATA_HOME/hyprlock/avatar"
              "$HOME/Pictures/Wallpapers/dune.jpeg"
              "$HOME/Pictures/Wallpapers/debian_dune.png"
              "$CONFIG_HOME/systemd/user/swaync.service.d/90-hyprland-session.conf"
              "$CONFIG_HOME/systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf")
    case "$REPO_DIR/" in "$STATE_DIR/"*) die "Repository overlaps installer state.";; esac
    case "$STATE_DIR/" in "$REPO_DIR/"*) die "Installer state overlaps repository.";; esac
    for path in "${managed[@]}"; do
        for protected in "$STATE_DIR" "$REPO_DIR"; do
            case "$path/" in "$protected/"*) die "Unsafe repository/state overlap: $path";; esac
            case "$protected/" in "$path/"*) die "Unsafe repository/state overlap: $path";; esac
        done
    done
}

bootstrap_require()
{
    local command
    for command in realpath mkdir mktemp flock tee bash; do
        command -v "$command" >/dev/null 2>&1 || die "Missing bootstrap command: $command"
    done
}

bootstrap_state()
{
    # Before repository modules are available, use equivalent bootstrap checks.
    # After loading them, normal managed-path validation runs as well.
    if (( DRY_RUN )); then
        log "Dry-run: no state directories or logs created."
        return 0
    fi
    umask 077
    mkdir -p -- "$STATE_DIR" "$BACKUP_DIR" "$LOG_DIR"
    exec 9>>"$STATE_DIR/install.lock"
    flock -n 9 || die "Another installer instance is running."
    LOG_FILE="$(mktemp "$LOG_DIR/install-XXXXXXXX.log")"
    exec > >(tee -a "$LOG_FILE" 9>&-) 2>&1
    log "Installation log: $LOG_FILE"
}

confirm_operation()
{
    if (( DRY_RUN || ASSUME_YES )); then return 0; fi
    local answer
    [[ -t 0 ]] || die "Confirmation requires a terminal. Use --yes to run non-interactively."
    read -r -p "Continue with this installation plan? [y/N] " answer
    [[ "$answer" == y || "$answer" == Y || "$answer" == yes || "$answer" == YES ]] ||
        die "Installation cancelled."
}

bootstrap_repository()
{
    if [[ -d "$REPO_DIR" ]]; then
        return 0
    fi
    case "$MODE" in
        update|rollback) die "This mode requires the local repository and installer modules." ;;
    esac
    if ! command -v git >/dev/null 2>&1; then
        case "$MODE" in
            full|packages)
                command -v sudo >/dev/null 2>&1 ||
                    die "Install sudo, git and ca-certificates using the Debian administrator account first."
                local -a opts=(--no-remove --no-install-recommends)
                if (( ASSUME_YES )); then opts+=(-y); fi
                run sudo apt-get update
                run sudo apt-get "${opts[@]}" install git ca-certificates
                ;;
            *) die "Install Git before running --configs-only." ;;
        esac
    fi
    mkdir -p -- "$(dirname "$REPO_DIR")"
    git clone --branch "$REPO_BRANCH" "$REPO_URL" "$REPO_DIR" ||
        die "Repository clone failed."
}

load_modules()
{
    local name
    # Keep module loading restricted to the known installer files.
    bootstrap_path "$MODULE_DIR"
    for name in path-safety preflight repository packages backup rollback hardware stow-layout deploy assets services display-manager power-policy validation themes; do
        [[ -f "$MODULE_DIR/$name.sh" && ! -L "$MODULE_DIR/$name.sh" ]] ||
            die "Installer module missing or invalid: $name.sh"
        source "$MODULE_DIR/$name.sh"
    done
    for name in backup-integrity.py validate-jsonc.py; do
        [[ -f "$MODULE_DIR/$name" && ! -L "$MODULE_DIR/$name" ]] ||
            die "Installer helper missing or invalid: $name"
    done
}

# ============================================================
# Installation transaction and automatic recovery
# ============================================================

RECOVERY_SNAPSHOT=""
RECOVERY_ARMED=0

on_exit()
{
    local status="$1" recovery_status=0
    trap - EXIT ERR
    trap '' INT TERM HUP

    if (( status != 0 && RECOVERY_ARMED )); then
        warn "Installation failed. Restoring pre-install filesystem snapshot: $RECOVERY_SNAPSHOT"
        # Run separately so die/errexit cannot recursively invoke this handler.
        set +e
        (
            trap - EXIT ERR INT TERM HUP
            set -Eeuo pipefail
            deploy_restore_layout
            rollback_apply "$RECOVERY_SNAPSHOT"
            if declare -F theme_restore >/dev/null; then theme_restore; fi
            refresh_after_restore
        )
        recovery_status=$?
        if (( recovery_status == 0 )); then
            warn "Managed files restored successfully. Package, Git and service enablement changes are not reverted."
        else
            warn "Automatic recovery failed. Snapshot retained: $RECOVERY_SNAPSHOT"
            warn "Do not repeat installation until you inspect the log and recover this snapshot."
        fi
    fi
    if declare -F deploy_finish >/dev/null; then
        if (( recovery_status == 0 )); then
            deploy_finish || warn "Could not remove temporary deployment staging."
        else
            warn "Retained deployment staging: $DEPLOY_STAGE $DEPLOY_LAYOUT_OLD"
        fi
    fi
    if (( status != 0 )) && [[ -n "${LOG_FILE:-}" ]]; then
        warn "See installation log: $LOG_FILE"
    fi
    exit "$status"
}

install_configuration()
{
    if ! validation_commands; then
        if (( DRY_RUN )) && [[ "$MODE" != configs ]]; then
            warn "Configuration checks deferred until required packages are installed."
            return 0
        fi
        die "Install the required deployment and validation tools first."
    fi

    validation_sources
    theme_choose
    if (( ! RECOVERY_ARMED )); then
        backup_create installation
        if (( ! DRY_RUN )); then
            rollback_validate "$CURRENT_BACKUP"
            RECOVERY_SNAPSHOT="$CURRENT_BACKUP"
            RECOVERY_ARMED=1
        fi
    else
        CURRENT_BACKUP="$RECOVERY_SNAPSHOT"
    fi

    theme_prepare
    hardware_detect
    hardware_write_config
    deploy_configs
    assets_install
    refresh_user_systemd

    if [[ "$MODE" == full || "$MODE" == update ]]; then
        services_configure
    fi

    if (( DRY_RUN )); then
        log "Dry-run: post-installation comparison deferred."
    else
        validation_installed
        theme_tool validate
        THEME_ARMED=0
        RECOVERY_ARMED=0
        log "Verified configuration backup: $RECOVERY_SNAPSHOT"
        log "Log out and back in to apply desktop/session changes."
    fi
}

main()
{
    parse_args "$@"
    (( EUID != 0 )) || die "Run as a normal user, not as root or with sudo."
    discover_repository
    show_plan
    bootstrap_require
    bootstrap_os
    bootstrap_paths
    confirm_operation

    # Avoid optional Git index writes in dry-run.
    if (( DRY_RUN )); then export GIT_OPTIONAL_LOCKS=0; fi
    # Acquire the lock before cloning, updating or mutating managed files.
    bootstrap_state
    trap 'on_exit "$?"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    # For a fresh standalone dry-run avoid cloning or creating any files.
    if (( DRY_RUN )) && [[ ! -d "$REPO_DIR" && "$MODE" != update && "$MODE" != rollback ]]; then
        log "Would clone $REPO_URL into $REPO_DIR."
        log "Remaining checks deferred until the repository exists."
        return 0
    fi

    bootstrap_repository
    if [[ "$MODE" != rollback ]]; then
        command -v git >/dev/null 2>&1 || die "Git is required."
        [[ "$(git -C "$REPO_DIR" rev-parse --show-toplevel)" == "$REPO_DIR" ]] ||
            die "Repository path is not a Git root."
        case "$(git -C "$REPO_DIR" remote get-url origin)" in
            https://github.com/AthulT/DebianConfigs.git|https://github.com/AthulT/DebianConfigs|git@github.com:AthulT/DebianConfigs.git|ssh://git@github.com/AthulT/DebianConfigs.git) ;;
            *) die "Unexpected repository origin." ;;
        esac
    fi
    load_modules
    preflight

    if [[ "$MODE" == rollback ]]; then
        require_command python3
        rollback
        warn "Stow snapshots restore links, not the contents of Git-tracked files. Git history is unchanged."
        refresh_after_restore
        return 0
    fi

    # Repository changes are live for Stowed files. Capture the old filesystem
    # topology before pulling; never automatically reset Git history.
    if [[ "$MODE" == update ]]; then
        repository_update_validate
        if (( ! DRY_RUN )); then
            require_command python3
            backup_create installation
            rollback_validate "$CURRENT_BACKUP"
            RECOVERY_SNAPSHOT="$CURRENT_BACKUP"
            RECOVERY_ARMED=1
            log "Pre-update Git revision: $(git -C "$REPO_DIR" rev-parse HEAD)"
            warn "Updates are live through Stow links; recovery does not reset Git."
        fi
    fi
    repository_prepare
    # Pull may have updated implementation files. Re-load them before deployment.
    if [[ "$MODE" == update ]] && (( ! DRY_RUN )); then
        load_modules
    fi

    display_manager_plan
    if [[ "$MODE" == full || "$MODE" == packages || "$MODE" == update ]]; then
        packages_install
    fi
    if [[ "$MODE" != packages ]]; then
        install_configuration
        # The user desktop is already verified and its transaction committed.
        # System-wide package/config changes have their own recovery boundary.
        power_policy_install
        display_manager_install
    fi

    if (( DRY_RUN )); then
        log "Dry-run completed. No configuration or package modifications made."
    else
        log "Installation completed successfully."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
