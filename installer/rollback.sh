#!/usr/bin/env bash

# Versioned snapshot selection and verified restoration.
ROLLBACK_SNAPSHOT=""

rollback_find_latest()
{
    local candidate kind created latest_created=""
    ROLLBACK_SNAPSHOT=""

    path_validate_directory "$BACKUP_DIR"
    [[ -d "$BACKUP_DIR" ]] || die "No backup directory exists."

    for candidate in "$BACKUP_DIR"/*; do
        [[ -d "$candidate" && ! -L "$candidate" &&
           -f "$candidate/COMPLETE" && ! -L "$candidate/COMPLETE" &&
           -f "$candidate/type" && ! -L "$candidate/type" &&
           -f "$candidate/created" && ! -L "$candidate/created" ]] ||
            continue
        kind=$(cat "$candidate/type")
        [[ "$kind" == installation ]] || continue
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
    local item state path extra expected allowed count=0 name entry
    local -A seen=() seen_items=()

    backup_build_paths
    backup_validate_paths
    path_validate_directory "$snapshot"

    [[ -d "$snapshot" && -d "$snapshot/items" && ! -L "$snapshot/items" ]] ||
        die "Incomplete or invalid backup."

    for name in COMPLETE format-version type created manifest.tsv integrity.json integrity.sha256; do
        [[ -f "$snapshot/$name" && ! -L "$snapshot/$name" ]] ||
            die "Missing or invalid backup metadata: $name (legacy snapshots are not automatically restored)"
    done

    [[ "$(cat "$snapshot/format-version")" == "$BACKUP_FORMAT_VERSION" ]] ||
        die "Unsupported backup format."
    case "$(cat "$snapshot/type")" in
        installation|pre-rollback) ;;
        *) die "Invalid backup type." ;;
    esac
    [[ "$(cat "$snapshot/created")" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{9}Z$ ]] ||
        die "Invalid backup timestamp."

    # Check destination scope independently of the integrity inventory.
    while IFS=$'\t' read -r item state path extra; do
        [[ -z "$extra" && "$item" =~ ^[0-9]{4}$ ]] ||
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
        (( allowed )) || die "Unexpected rollback destination: $path"
        [[ -z "${seen[$path]:-}" ]] || die "Duplicate rollback destination: $path"
        seen["$path"]=1

        case "$state" in
            present)
                [[ -e "$snapshot/items/$item" || -L "$snapshot/items/$item" ]] ||
                    die "Missing backup item: $item"
                ;;
            absent)
                [[ ! -e "$snapshot/items/$item" && ! -L "$snapshot/items/$item" ]] ||
                    die "Unexpected backup object for absent item: $item"
                ;;
            *) die "Invalid backup state: $state" ;;
        esac
        count=$((count + 1))
    done < "$snapshot/manifest.tsv"

    (( count == ${#MANAGED_PATHS[@]} )) ||
        die "Backup manifest does not match managed scope."

    # No orphan or unlisted backup objects, including dotfiles.
    while IFS= read -r -d '' entry; do
        name=${entry##*/}
        [[ -n "${seen_items[$name]:-}" ]] ||
            die "Unexpected backup object: $name"
    done < <(find "$snapshot/items" -mindepth 1 -maxdepth 1 -print0)

    backup_integrity verify "$snapshot" ||
        die "Backup integrity verification failed."
    log "Rollback manifest and SHA-256 integrity validation passed."
}

# Restore exactly this snapshot without creating another snapshot.
# Main's failure recovery uses this to avoid backing up partial changes.
rollback_apply()
{
    local snapshot="$1"
    rollback_validate "$snapshot"
    backup_integrity restore "$snapshot" ||
        die "Restoration failed; inspect the retained snapshot: $snapshot"
    log "Rollback completed."
}

rollback_restore()
{
    local snapshot="$1" item state path
    rollback_validate "$snapshot"

    if (( DRY_RUN )); then
        log "Would preserve current state before rollback."
        while IFS=$'\t' read -r item state path; do
            if [[ "$state" == present ]]; then
                printf '[DRY-RUN] Restore: %s\n' "$path"
            else
                printf '[DRY-RUN] Remove managed path: %s\n' "$path"
            fi
        done < "$snapshot/manifest.tsv"
        return 0
    fi

    backup_create pre-rollback
    log "Pre-rollback safety backup: $CURRENT_BACKUP"
    rollback_apply "$snapshot"
}

rollback()
{
    rollback_find_latest
    rollback_restore "$ROLLBACK_SNAPSHOT"
}
