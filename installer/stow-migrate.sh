#!/usr/bin/env bash
# One-time copy-to-Stow migration, using the existing verified backup infrastructure.
set -Eeuo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
MANAGED_CONFIGS=(hypr waybar kitty rofi swaync swayosd themes)
DRY_RUN=0
STAGING=""
SNAPSHOT=""
TEST_ROOT=""
ARMED=0

log() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

source "$REPO_DIR/installer/backup.sh"
source "$REPO_DIR/installer/rollback.sh"
source "$REPO_DIR/installer/stow-layout.sh"

refresh_systemd()
{
    if command -v systemctl >/dev/null 2>&1 &&
       systemctl --user show-environment >/dev/null 2>&1; then
        systemctl --user daemon-reload || die "User systemd reload failed."
    else
        log "User systemd manager unavailable. Reload deferred until next login."
    fi
}

refresh_hyprland()
{
    local errors
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null 2>&1; then
        hyprctl reload || die "Hyprland reload failed."
        errors=$(hyprctl configerrors) || die "Could not check Hyprland configuration."
        [[ -z "${errors//[[:space:]]/}" ]] ||
            die "Hyprland configuration errors: $errors"
        log "Hyprland reload and configuration error check passed."
    else
        log "No active Hyprland session. Runtime check deferred until login."
    fi
}

cleanup()
{
    local status="$1" recovery_status=0
    trap - EXIT ERR
    trap '' INT TERM HUP

    if (( status != 0 && ARMED )); then
        warn "Migration failed. Restoring verified snapshot: $SNAPSHOT"
        set +e
        (
            trap - EXIT ERR INT TERM HUP
            set -Eeuo pipefail
            rollback_apply "$SNAPSHOT"
            if command -v systemctl >/dev/null 2>&1 &&
               systemctl --user show-environment >/dev/null 2>&1; then
                systemctl --user daemon-reload ||
                    warn "Run systemctl --user daemon-reload after recovery."
            fi
            if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null 2>&1; then
                hyprctl reload || warn "Reload Hyprland manually after recovery."
            fi
        )
        recovery_status=$?
        if (( recovery_status == 0 )); then
            warn "Original copied configuration restored."
        else
            warn "Automatic recovery failed. Retained originals: $STAGING"
            warn "Verified snapshot: $SNAPSHOT"
        fi
    fi
    if [[ -n "$STAGING" ]] && (( recovery_status == 0 )); then
        rm -rf -- "$STAGING"
    fi
    if [[ -n "$TEST_ROOT" ]]; then
        rm -rf -- "$TEST_ROOT"
    fi
    exit "$status"
}
trap 'cleanup "$?"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

stow_command()
{
    local target="$1"
    shift
    # Explicit directory and target; no personal ~/.stowrc or cwd .stowrc.
    (
        cd -- "$TEST_ROOT/rc"
        HOME="$TEST_ROOT/rc" stow --dir="$STOW_DIR" --target="$target" \
            --no-folding "$@" desktop
    )
}

make_sandbox()
{
    TEST_ROOT=$(mktemp -d)
    mkdir -p -- "$TEST_ROOT/rc" "$TEST_ROOT/target"
}

check_stow_sandbox()
{
    local sandbox="$TEST_ROOT/target" file rel
    local -a protected=(
        i3/config
        sway/config
        hypr-local/hardware.conf
        kitty/Wallpapers/local.png
        systemd/user/swaync.service.d/50-personal.conf
        systemd/user/unrelated.service.d/custom.conf
    )
    for file in "${protected[@]}"; do
        mkdir -p -- "$(dirname "$sandbox/$file")"
        printf 'protected fixture: %s\n' "$file" > "$sandbox/$file"
    done

    printf '\n=== Actual GNU Stow sandbox test ===\n'
    stow_command "$sandbox" --simulate --verbose=1 --stow
    stow_command "$sandbox" --stow
    stow_verify_target "$sandbox"

    # Verify that Stow recognises and can maintain the two-hop links itself.
    stow_command "$sandbox" --restow
    stow_verify_target "$sandbox"

    stow_command "$sandbox" --delete
    for rel in "${STOW_LINKS[@]}"; do
        [[ ! -e "$sandbox/$rel" && ! -L "$sandbox/$rel" ]] ||
            die "Stow sandbox failed to remove managed link: $rel"
    done
    for file in "${protected[@]}"; do
        grep -qxF "protected fixture: $file" "$sandbox/$file" ||
            die "Stow altered a protected sandbox path: $file"
    done
    log "PASS: actual Stow install, restow, delete and protected-entry checks."
}

check_original_configs()
{
    local rel name
    for name in "${STOW_WHOLE[@]}" kitty; do
        [[ -d "$CONFIG_HOME/$name" && ! -L "$CONFIG_HOME/$name" ]] ||
            die "Expected a copied configuration directory: $CONFIG_HOME/$name"
        if [[ "$name" == kitty ]]; then
            diff -qr --no-dereference --exclude=Wallpapers \
                "$CONFIG_HOME/$name" "$REPO_DIR/configs/$name" ||
                die "Kitty differs from repository. Reconcile manually before migration."
        else
            diff -qr --no-dereference "$CONFIG_HOME/$name" "$REPO_DIR/configs/$name" ||
                die "$name differs from repository. Reconcile manually before migration."
        fi
    done
    for rel in "${STOW_DROPINS[@]}"; do
        [[ -f "$CONFIG_HOME/$rel" && ! -L "$CONFIG_HOME/$rel" ]] ||
            die "Expected a copied systemd drop-in: $rel"
        cmp -s -- "$CONFIG_HOME/$rel" "$REPO_DIR/configs/$rel" ||
            die "Systemd drop-in differs: $rel"
    done
    log "PASS: All copied configurations match canonical sources."
}

migrate()
{
    local rel any_link=0

    # All configuration and asset parents are checked by the existing installer.
    backup_build_paths
    backup_validate_paths
    path_validate_directory "$BACKUP_DIR"
    path_validate_regular_file "$STATE_DIR/install.lock"
    mkdir -p -- "$STATE_DIR"

    exec 9>>"$STATE_DIR/install.lock"
    flock -n 9 || die "Another DebianConfigs operation is running."

    stow_prepare_layout
    make_sandbox

    # Reruns after a successful migration are safe: verify without replacing files.
    for rel in "${STOW_LINKS[@]}"; do
        if [[ -L "$CONFIG_HOME/$rel" ]]; then
            any_link=1
            break
        fi
    done
    if (( any_link )); then
        stow_verify_target "$CONFIG_HOME"
        log "PASS: Desktop is already managed by Stow. No files replaced."
        return 0
    fi

    check_original_configs
    check_stow_sandbox

    printf '\n=== Verified pre-migration snapshot ===\n'
    backup_create installation
    SNAPSHOT="$CURRENT_BACKUP"
    rollback_validate "$SNAPSHOT"
    STAGING=$(mktemp -d "$CONFIG_HOME/.debianconfigs-stow-XXXXXXXX")
    ARMED=1

    printf '\n=== Moving original managed objects aside ===\n'
    for rel in "${STOW_LINKS[@]}"; do
        path_validate_parent "$CONFIG_HOME/$rel"
        mkdir -p -- "$(dirname "$STAGING/$rel")"
        mv -T -- "$CONFIG_HOME/$rel" "$STAGING/$rel"
    done

    printf '\n=== Live Stow preview and application ===\n'
    stow_command "$CONFIG_HOME" --simulate --verbose=1 --stow
    stow_command "$CONFIG_HOME" --stow
    stow_verify_target "$CONFIG_HOME"

    refresh_systemd
    refresh_hyprland

    # No rollback needed once the links and live reload have been verified.
    ARMED=0
    log "PASS: All managed paths resolve to their canonical repository files."
    log "Pre-migration backup: $SNAPSHOT"
    log "Stow migration completed successfully."
}

main()
{
    (( EUID != 0 )) || die "Do not run this script as root."
    command -v stow >/dev/null 2>&1 || die "Install GNU Stow first."
    command -v python3 >/dev/null 2>&1 || die "Python 3 is required for verified backups."
    command -v flock >/dev/null 2>&1 || die "flock is required."

    case "${1:---help}" in
        --apply)
            [[ "$#" == 1 ]] || die "Usage: $0 --apply|--test|--verify"
            migrate
            ;;
        --test)
            [[ "$#" == 1 ]] || die "Usage: $0 --apply|--test|--verify"
            stow_prepare_layout
            make_sandbox
            check_stow_sandbox
            log "Sandbox test complete. Live configurations untouched."
            ;;
        --verify)
            [[ "$#" == 1 ]] || die "Usage: $0 --apply|--test|--verify"
            stow_collect_layout
            stow_layout_check
            stow_verify_target "$CONFIG_HOME"
            log "PASS: All desktop links verified."
            ;;
        --help|-h)
            printf 'Usage: %s --apply|--test|--verify\n' "$0"
            printf '  --apply   Verify in a sandbox, back up and migrate the live desktop.\n'
            printf '  --test    Generate the repository projection and test Stow in a sandbox.\n'
            printf '  --verify  Verify existing projection and live links.\n'
            ;;
        *) die "Unknown operation: $*" ;;
    esac
}

main "$@"
