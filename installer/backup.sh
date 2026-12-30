#!/usr/bin/env bash

# ============================================================
# DebianConfigs backup infrastructure
# ============================================================

MANAGED_PATHS=()
CURRENT_BACKUP=""
BACKUP_FORMAT_VERSION=1
BACKUP_INTEGRITY_TOOL="$(dirname -- "${BASH_SOURCE[0]}")/backup-integrity.py"

backup_integrity()
{
    python3 "$BACKUP_INTEGRITY_TOOL" "$@"
}

# Shared filesystem safety validation.
source "$(dirname -- "${BASH_SOURCE[0]}")/path-safety.sh"

backup_build_paths()
{
    local directory

    MANAGED_PATHS=()

    for directory in "${MANAGED_CONFIGS[@]}"; do
        MANAGED_PATHS+=("$CONFIG_HOME/$directory")
    done

    MANAGED_PATHS+=(
        "$CONFIG_HOME/hypr-local/hardware.conf"
        "$DATA_HOME/fonts/DebianConfigs"
        "$DATA_HOME/hyprlock/avatar"
        "$HOME/Pictures/Wallpapers/dune.jpeg"
        "$HOME/Pictures/Wallpapers/debian_dune.png"
        "$CONFIG_HOME/systemd/user/swaync.service.d/90-hyprland-session.conf"
        "$CONFIG_HOME/systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf"
    )
}

backup_validate_paths()
{
    local path
    local canonical
    local parent
    local repo_root
    local state_root
    local other
    local -a checked=()

    path_validate_directory "$REPO_DIR"
    path_validate_directory "$STATE_DIR"

    repo_root=$(realpath -m "$REPO_DIR")
    state_root=$(realpath -m "$STATE_DIR")

    for path in "${MANAGED_PATHS[@]}"; do
        [[ "$path" == /* && "$path" != "/" ]] ||
            die "Unsafe managed path: $path"

        [[ "$path" != *$'\t'* &&
           "$path" != *$'\n'* ]] ||
            die "Unsupported characters in managed path."

        path_validate_parent "$path"

        # Resolve the parent but preserve the final symlink.
        parent=$(realpath -m "$(dirname "$path")")
        canonical="$parent/$(basename "$path")"

        case "$canonical/" in
            "$repo_root/"*|"$state_root/"*)
                die "Managed path overlaps repository or state: $path"
                ;;
        esac

        case "$repo_root/" in
            "$canonical/"*)
                die "Managed path contains repository: $path"
                ;;
        esac

        case "$state_root/" in
            "$canonical/"*)
                die "Managed path contains installer state: $path"
                ;;
        esac

        for other in "${checked[@]}"; do
            case "$canonical/" in
                "$other/"*)
                    die "Overlapping managed paths: $path"
                    ;;
            esac

            case "$other/" in
                "$canonical/"*)
                    die "Overlapping managed paths: $path"
                    ;;
            esac
        done

        checked+=("$canonical")
    done
}

backup_create()
{
    local kind="${1:-installation}"
    local snapshot
    local path
    local index=0
    local item
    local state

    case "$kind" in
        installation|pre-rollback)
            ;;
        *)
            die "Invalid backup type: $kind"
            ;;
    esac

    backup_build_paths
    backup_validate_paths

    CURRENT_BACKUP=""

    if (( DRY_RUN )); then
        log "Would create $kind backup."

        for path in "${MANAGED_PATHS[@]}"; do
            if [[ -e "$path" || -L "$path" ]]; then
                printf '[DRY-RUN] Back up: %s\n' "$path"
            else
                printf '[DRY-RUN] Record absent: %s\n' "$path"
            fi
        done

        return 0
    fi

    path_validate_directory "$BACKUP_DIR"

    mkdir -p -- "$BACKUP_DIR"
    chmod 700 "$BACKUP_DIR"

    snapshot=$(mktemp -d \
        "$BACKUP_DIR/$(date -u +%Y%m%dT%H%M%S.%NZ)-XXXXXXXX")

    chmod 700 "$snapshot"

    mkdir -m 700 "$snapshot/items"

    printf '%s\n' "$BACKUP_FORMAT_VERSION" > "$snapshot/format-version"
    printf '%s\n' "$kind" > "$snapshot/type"

    printf '%s\n' "$(date -u +%FT%T.%NZ)" \
        > "$snapshot/created"

    : > "$snapshot/manifest.tsv"

    log "Creating backup: $snapshot"

    for path in "${MANAGED_PATHS[@]}"; do
        index=$((index + 1))

        printf -v item '%04d' "$index"

        if [[ -e "$path" || -L "$path" ]]; then
            backup_integrity check-tree "$path" ||
                die "Unsupported object in backup: $path"

            cp -a -- "$path" "$snapshot/items/$item" ||
                die "Backup failed: $path"

            state="present"

            log "Backed up: $path"
        else
            state="absent"

            log "Recorded absent: $path"
        fi

        printf '%s\t%s\t%s\n' \
            "$item" "$state" "$path" \
            >> "$snapshot/manifest.tsv"
    done

    backup_integrity seal "$snapshot" ||
        die "Backup integrity inventory failed: $snapshot"

    # A snapshot without this marker must never be restored.
    touch "$snapshot/COMPLETE"

    if ! backup_integrity verify "$snapshot"; then
        rm -f -- "$snapshot/COMPLETE"
        die "Backup integrity verification failed: $snapshot"
    fi

    CURRENT_BACKUP="$snapshot"

    log "Backup completed: $CURRENT_BACKUP"
}
