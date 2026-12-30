#!/usr/bin/env bash

# ============================================================
# DebianConfigs configuration deployment
# ============================================================

DEPLOY_CHANGED=0
DEPLOY_SKIPPED=0

deploy_validate()
{
    local name
    local source
    local destination

    backup_build_paths
    backup_validate_paths

    for name in "${MANAGED_CONFIGS[@]}"; do
        case "$name" in
            hypr|waybar|kitty|rofi|swaync|swayosd|themes)
                ;;
            *)
                die "Unsupported configuration: $name"
                ;;
        esac

        source="$REPO_DIR/configs/$name"
        destination="$CONFIG_HOME/$name"

        [[ -d "$source" && ! -L "$source" ]] ||
            die "Invalid configuration source: $source"

        [[ ! -L "$destination" ]] ||
            die "Symlink destination requires Stow migration: $destination"

        if [[ -e "$destination" && ! -d "$destination" ]]; then
            die "Destination is not a directory: $destination"
        fi
    done

    if (( ! DRY_RUN )); then
        [[ -n "${CURRENT_BACKUP:-}" ]] ||
            die "Deployment requires a completed backup."

        [[ "$(cat "$CURRENT_BACKUP/type")" == installation ]] ||
            die "Deployment requires an installation backup."

        rollback_validate "$CURRENT_BACKUP"
    fi

    log "Deployment validation passed."
}

deploy_compare()
{
    local source="$1"
    local destination="$2"
    local name="$3"
    local status

    [[ -d "$destination" ]] || return 1

    local options=(-qr --no-dereference)

    if [[ "$name" == kitty ]]; then
        options+=(--exclude=Wallpapers)
    fi

    if diff "${options[@]}" -- \
        "$source" "$destination" >/dev/null; then
        return 0
    else
        status=$?

        if [[ "$status" -eq 1 ]]; then
            return 1
        fi

        die "Configuration comparison failed: $name"
    fi
}

deploy_one()
{
    local name="$1"
    local source="$REPO_DIR/configs/$name"
    local destination="$CONFIG_HOME/$name"
    local staging

    if deploy_compare "$source" "$destination" "$name"; then
        DEPLOY_SKIPPED=$((DEPLOY_SKIPPED + 1))

        log "Unchanged: $name"

        return 0
    fi

    if (( DRY_RUN )); then
        printf '[DRY-RUN] Deploy: %s -> %s\n' \
            "$source" "$destination"

        DEPLOY_CHANGED=$((DEPLOY_CHANGED + 1))

        return 0
    fi

    [[ ! -L "$destination" ]] ||
        die "Destination became a symlink: $destination"

    staging=$(mktemp -d "$CONFIG_HOME/.deploy-XXXXXXXX")

    if ! cp -a -- "$source" "$staging/new"; then
        rm -rf -- "$staging"
        die "Could not stage configuration: $name"
    fi

    if [[ "$name" == kitty ]]; then
        rm -rf -- "$staging/new/Wallpapers"

        # Preserve any existing local Kitty wallpaper directory.
        if [[ -e "$destination/Wallpapers" ||
              -L "$destination/Wallpapers" ]]; then

            if ! cp -a -- "$destination/Wallpapers" \
                "$staging/new/Wallpapers"; then

                rm -rf -- "$staging"

                die "Could not preserve local Kitty wallpapers."
            fi
        fi
    fi

    # Retain the previous directory until replacement succeeds.
    if [[ -e "$destination" ]]; then
        mv -T -- "$destination" "$staging/previous" ||
            die "Could not stage previous configuration: $name"
    fi

    if ! mv -T -- "$staging/new" "$destination"; then
        if [[ -e "$staging/previous" ]]; then
            mv -T -- "$staging/previous" "$destination" ||
                die "Recovery failed. Previous data: $staging/previous"
        fi

        die "Deployment failed: $name"
    fi

    rm -rf -- "$staging"

    DEPLOY_CHANGED=$((DEPLOY_CHANGED + 1))

    log "Deployed: $name"
}

deploy_configs()
{
    local name

    DEPLOY_CHANGED=0
    DEPLOY_SKIPPED=0

    deploy_validate

    if (( ! DRY_RUN )); then
        mkdir -p -- "$CONFIG_HOME"
    fi

    for name in "${MANAGED_CONFIGS[@]}"; do
        deploy_one "$name"
    done

    printf '\n=== Configuration deployment summary ===\n'

    printf 'Changed:   %d\n' "$DEPLOY_CHANGED"
    printf 'Unchanged: %d\n' "$DEPLOY_SKIPPED"
    printf 'Total:     %d\n' \
        "$((DEPLOY_CHANGED + DEPLOY_SKIPPED))"

    log "Configuration deployment stage completed."
}
