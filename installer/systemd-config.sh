#!/usr/bin/env bash

# Deploy individual systemd user-service drop-ins.
# Never replace the entire systemd configuration directory.

SYSTEMD_CONFIG_CHANGED=0
SYSTEMD_CONFIG_SKIPPED=0

SYSTEMD_DROPINS=(
    swaync.service.d/90-hyprland-session.conf
    hyprpolkitagent.service.d/90-hyprland-session.conf
)

systemd_config_validate()
{
    local relative
    local source
    local destination
    local parent

    backup_build_paths
    backup_validate_paths

    for relative in "${SYSTEMD_DROPINS[@]}"; do
        source="$REPO_DIR/configs/systemd/user/$relative"
        destination="$CONFIG_HOME/systemd/user/$relative"
        parent=$(dirname "$destination")

        [[ -f "$source" && ! -L "$source" ]] ||
            die "Invalid systemd drop-in source: $source"

        [[ "$(realpath -m "$source")" == "$(realpath -ms "$source")" ]] ||
            die "Symlinked systemd source path: $source"

        [[ "$(realpath -m "$parent")" == "$(realpath -ms "$parent")" ]] ||
            die "Symlinked systemd destination parent: $parent"

        [[ ! -L "$destination" ]] ||
            die "Symlinked systemd destination: $destination"

        if [[ -e "$destination" && ! -f "$destination" ]]; then
            die "Invalid systemd destination: $destination"
        fi
    done

    if (( ! DRY_RUN )); then
        [[ -n "${CURRENT_BACKUP:-}" ]] ||
            die "Systemd deployment requires a completed backup."

        [[ -f "$CURRENT_BACKUP/type" ]] ||
            die "Missing backup type."

        [[ "$(cat "$CURRENT_BACKUP/type")" == installation ]] ||
            die "Invalid backup type for deployment."

        rollback_validate "$CURRENT_BACKUP"
    fi
}

systemd_config_deploy_one()
{
    local relative="$1"
    local source
    local destination
    local parent
    local temporary

    source="$REPO_DIR/configs/systemd/user/$relative"
    destination="$CONFIG_HOME/systemd/user/$relative"
    parent=$(dirname "$destination")

    if [[ -f "$destination" && ! -L "$destination" ]] &&
       cmp -s "$source" "$destination" &&
       [[ "$(stat -c '%a' "$destination")" == 644 ]]; then

        log "Systemd drop-in unchanged: $relative"

        SYSTEMD_CONFIG_SKIPPED=$((SYSTEMD_CONFIG_SKIPPED + 1))
        return 0
    fi

    if (( DRY_RUN )); then
        log "[DRY-RUN] Install systemd drop-in: $destination"

        SYSTEMD_CONFIG_CHANGED=$((SYSTEMD_CONFIG_CHANGED + 1))
        return 0
    fi

    [[ "$(realpath -m "$parent")" == "$(realpath -ms "$parent")" ]] ||
        die "Systemd destination parent changed: $parent"

    [[ ! -L "$destination" ]] ||
        die "Systemd destination became a symlink."

    mkdir -p -- "$parent"

    temporary=$(mktemp "$parent/.dropin-XXXXXXXX")

    if ! install -m 644 -- "$source" "$temporary"; then
        rm -f -- "$temporary"
        die "Failed to stage systemd drop-in: $relative"
    fi

    if ! mv -Tf -- "$temporary" "$destination"; then
        rm -f -- "$temporary"
        die "Failed to deploy systemd drop-in: $relative"
    fi

    SYSTEMD_CONFIG_CHANGED=$((SYSTEMD_CONFIG_CHANGED + 1))

    log "Installed systemd drop-in: $relative"
}

systemd_config_deploy()
{
    local relative

    SYSTEMD_CONFIG_CHANGED=0
    SYSTEMD_CONFIG_SKIPPED=0

    systemd_config_validate

    for relative in "${SYSTEMD_DROPINS[@]}"; do
        systemd_config_deploy_one "$relative"
    done

    log "Systemd drop-in deployment summary:"
    log "Changed: $SYSTEMD_CONFIG_CHANGED"
    log "Unchanged: $SYSTEMD_CONFIG_SKIPPED"
    log "Total: ${#SYSTEMD_DROPINS[@]}"
}
