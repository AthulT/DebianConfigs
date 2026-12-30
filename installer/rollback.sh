#!/usr/bin/env bash

# ============================================================
# DebianConfigs rollback infrastructure
# ============================================================

ROLLBACK_SNAPSHOT=""

rollback_find_latest()
{
    local candidate
    local kind
    local created
    local latest_created=""

    ROLLBACK_SNAPSHOT=""

    [[ -d "$BACKUP_DIR" ]] ||
        die "No backup directory exists."

    for candidate in "$BACKUP_DIR"/*; do
        [[ -d "$candidate" &&
           ! -L "$candidate" &&
           -f "$candidate/COMPLETE" &&
           -f "$candidate/type" &&
           -f "$candidate/created" &&
           -f "$candidate/manifest.tsv" ]] ||
            continue

        kind=$(cat "$candidate/type")

        [[ "$kind" == "installation" ]] ||
            continue

        created=$(cat "$candidate/created")

        if [[ -z "$ROLLBACK_SNAPSHOT" ||
              "$created" > "$latest_created" ||
              ( "$created" == "$latest_created" &&
                "$candidate" > "$ROLLBACK_SNAPSHOT" ) ]]; then
            ROLLBACK_SNAPSHOT="$candidate"
            latest_created="$created"
        fi
    done

    [[ -n "$ROLLBACK_SNAPSHOT" ]] ||
        die "No completed installation backup found."

    log "Selected backup: $ROLLBACK_SNAPSHOT"
}

rollback_validate()
{
    local snapshot="$1"
    local item
    local state
    local path
    local allowed
    local expected
    local count=0
    local -A seen=()
    local -A seen_items=()

    backup_build_paths
    backup_validate_paths

    [[ -d "$snapshot" &&
       ! -L "$snapshot" &&
       -f "$snapshot/COMPLETE" &&
       -f "$snapshot/manifest.tsv" &&
       -d "$snapshot/items" &&
       ! -L "$snapshot/items" ]] ||
        die "Incomplete or invalid backup."

    while IFS=$'\t' read -r item state path; do
        [[ "$item" =~ ^[0-9]{4}$ ]] ||
            die "Invalid backup item: $item"

        [[ -z "${seen_items[$item]:-}" ]] ||
            die "Duplicate backup item: $item"

        seen_items["$item"]=1

        allowed=0

        for expected in "${MANAGED_PATHS[@]}"; do
            if [[ "$path" == "$expected" ]]; then
                allowed=1
                break
            fi
        done

        (( allowed )) ||
            die "Unexpected rollback destination: $path"

        [[ -z "${seen[$path]:-}" ]] ||
            die "Duplicate rollback destination: $path"

        seen["$path"]=1

        case "$state" in
            present)
                [[ -e "$snapshot/items/$item" ||
                   -L "$snapshot/items/$item" ]] ||
                    die "Missing backup item: $item"
                ;;
            absent)
                ;;
            *)
                die "Invalid backup state: $state"
                ;;
        esac

        count=$((count + 1))

    done < "$snapshot/manifest.tsv"

    (( count == ${#MANAGED_PATHS[@]} )) ||
        die "Backup manifest does not match managed scope."

    log "Rollback manifest validation passed."
}

rollback_restore()
{
    local snapshot="$1"
    local item
    local state
    local path
    local staging

    rollback_validate "$snapshot"

    if (( DRY_RUN )); then
        log "Would preserve current state before rollback."

        while IFS=$'\t' read -r item state path; do
            if [[ "$state" == "present" ]]; then
                printf '[DRY-RUN] Restore: %s\n' "$path"
            else
                printf '[DRY-RUN] Remove managed path: %s\n' \
                    "$path"
            fi
        done < "$snapshot/manifest.tsv"

        return 0
    fi

    # Preserve the current desktop before changing anything.
    backup_create pre-rollback

    log "Pre-rollback safety backup: $CURRENT_BACKUP"

    while IFS=$'\t' read -r item state path; do
        path_validate_parent "$path"

        case "$state" in
            present)
                mkdir -p -- "$(dirname "$path")"

                staging=$(mktemp -d \
                    "$(dirname "$path")/.restore-XXXXXXXX")

                cp -a -- "$snapshot/items/$item" \
                    "$staging/item" ||
                    die "Could not stage restoration: $path"

                rm -rf -- "$path"

                mv -T -- "$staging/item" "$path" ||
                    die "Could not restore: $path"

                rmdir -- "$staging"

                log "Restored: $path"
                ;;
            absent)
                rm -rf -- "$path"

                log "Restored original absence: $path"
                ;;
        esac
    done < "$snapshot/manifest.tsv"

    log "Rollback completed."
}

rollback()
{
    rollback_find_latest
    rollback_restore "$ROLLBACK_SNAPSHOT"
}
