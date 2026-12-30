#!/usr/bin/env bash
# Deploy only the allowlisted Stow projection. Canonical files are never copied
# from the live desktop or modified by this module.

DEPLOY_STAGE=""
DEPLOY_LAYOUT_OLD=""
DEPLOY_LAYOUT_STAGE=""
DEPLOY_RC=""
DEPLOY_REPLACE=()
DEPLOY_STALE=()

# Compare the lexical link destination, not the contents of the referent.
deploy_owned_link()
{
    local rel="$1" path="$CONFIG_HOME/$1" link
    [[ -L "$path" ]] || return 1
    link=$(readlink -- "$path")
    [[ "$link" != /* ]] &&
        [[ "$(realpath -ms -- "$(dirname "$path")/$link")" == "$STOW_PACKAGE/$rel" ]]
}

# Existing generated projections may contain outdated Kitty filenames after a
# Git update. Check that every object is safe before rebuilding the projection.
deploy_projection_validate()
{
    local package="$STOW_PACKAGE" rel link expected
    path_validate_directory "$STOW_DIR"
    path_validate_directory "$package"
    [[ -d "$package" ]] || return 0
    [[ -f "$package/.stow-local-ignore" && ! -L "$package/.stow-local-ignore" ]] ||
        die "Invalid existing Stow ignore file."
    while IFS= read -r -d '' rel; do
        if [[ "$rel" == .stow-local-ignore ]]; then
            continue
        fi
        if [[ -L "$package/$rel" ]]; then
            case "$rel" in
                hypr|waybar|rofi|swaync|swayosd|themes|systemd/user/swaync.service.d/90-hyprland-session.conf|systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf) ;;
                kitty/*)
                    [[ "${rel#kitty/}" != */* && "$rel" != kitty/Wallpapers ]] ||
                        die "Unexpected Stow Kitty projection: $rel" ;;
                *) die "Unexpected Stow projection link: $rel" ;;
            esac
            link=$(readlink -- "$package/$rel")
            expected=$(realpath -ms -- "$(dirname "$package/$rel")/$link")
            [[ "$link" != /* && "$expected" == "$REPO_DIR/configs/$rel" ]] ||
                die "Foreign Stow projection link: $rel"
        elif [[ -d "$package/$rel" ]]; then
            case "$rel" in
                kitty|systemd|systemd/user|systemd/user/swaync.service.d|systemd/user/hyprpolkitagent.service.d) ;;
                *) die "Unexpected Stow projection directory: $rel" ;;
            esac
        else
            die "Unexpected Stow projection object: $rel"
        fi
    done < <(find "$package" -mindepth 1 -printf '%P\0')
}

deploy_validate()
{
    local rel path name
    local -A expected=()
    backup_build_paths
    backup_validate_paths
    path_validate_directory "$REPO_DIR/configs"
    stow_collect_layout
    deploy_projection_validate
    path_validate_directory "$CONFIG_HOME"
    path_validate_directory "$CONFIG_HOME/kitty"

    DEPLOY_REPLACE=()
    DEPLOY_STALE=()
    DEPLOY_SKIPPED=0
    for rel in "${STOW_LINKS[@]}"; do
        expected["$rel"]=1
        path="$CONFIG_HOME/$rel"
        path_validate_parent "$path"
        if [[ -L "$path" ]]; then
            deploy_owned_link "$rel" || die "Foreign managed symlink: $path"
            DEPLOY_SKIPPED=$((DEPLOY_SKIPPED + 1))
        else
            if [[ -e "$path" ]]; then
                # A backed-up copied configuration may be replaced, but never
                # unexpected special filesystem objects or a mismatched type.
                if [[ -d "$REPO_DIR/configs/$rel" ]]; then
                    [[ -d "$path" ]] || die "Expected directory: $path"
                else
                    [[ -f "$path" ]] || die "Expected regular file: $path"
                fi
                DEPLOY_REPLACE+=("$rel")
            fi
        fi
    done

    # Removed canonical Kitty entries: prune only links owned by this exact
    # package. Preserve every other local Kitty entry, including wallpapers.
    if [[ -d "$CONFIG_HOME/kitty" ]]; then
        while IFS= read -r -d '' path; do
            name="${path##*/}"
            rel="kitty/$name"
            [[ "$name" != Wallpapers && -z "${expected[$rel]:-}" ]] || continue
            if deploy_owned_link "$rel"; then
                DEPLOY_STALE+=("$rel")
            fi
        done < <(find "$CONFIG_HOME/kitty" -mindepth 1 -maxdepth 1 -type l -print0)
    fi
    if (( ! DRY_RUN )); then
        [[ -n "${CURRENT_BACKUP:-}" ]] || die "Deployment requires a completed backup."
        rollback_validate "$CURRENT_BACKUP"
        [[ "$(cat "$CURRENT_BACKUP/type")" == installation ]] ||
            die "Deployment requires an installation backup."
    fi
    log "Stow deployment validation passed."
}

deploy_prepare_projection()
{
    local stage rel link
    if [[ -d "$STOW_PACKAGE" ]] && ( stow_layout_check ) >/dev/null 2>&1; then
        log "Existing Stow projection is current."
        return 0
    fi

    mkdir -p -- "$STOW_DIR"
    stage=$(mktemp -d "$STOW_DIR/.desktop-new-XXXXXXXX")
    DEPLOY_LAYOUT_STAGE="$stage"
    printf '# Explicit allowlisted projection; no additional ignores.\n' > "$stage/.stow-local-ignore"
    for rel in "${STOW_LINKS[@]}"; do
        mkdir -p -- "$(dirname "$stage/$rel")"
        link=$(realpath -ms --relative-to="$(dirname "$stage/$rel")" "$REPO_DIR/configs/$rel")
        ln -s -- "$link" "$stage/$rel"
    done
    stow_layout_check "$stage"

    if [[ -d "$STOW_PACKAGE" ]]; then
        DEPLOY_LAYOUT_OLD=$(mktemp -d "$STOW_DIR/.desktop-old-XXXXXXXX")
        # Assign the recovery path before moving the original.
        mv -T -- "$STOW_PACKAGE" "$DEPLOY_LAYOUT_OLD/package"
    fi
    mv -T -- "$stage" "$STOW_PACKAGE"
    DEPLOY_LAYOUT_STAGE=""
    log "Generated current Stow projection: $STOW_PACKAGE"
}

deploy_restore_layout()
{
    if [[ -n "$DEPLOY_LAYOUT_OLD" && -d "$DEPLOY_LAYOUT_OLD/package" ]]; then
        # The projection was generated by this transaction; do not touch the
        # canonical configuration or follow any projection symlink.
        rm -rf -- "$STOW_PACKAGE"
        mv -T -- "$DEPLOY_LAYOUT_OLD/package" "$STOW_PACKAGE"
    fi
}

deploy_finish()
{
    local directory
    for directory in "$DEPLOY_STAGE" "$DEPLOY_LAYOUT_STAGE" "$DEPLOY_LAYOUT_OLD" "$DEPLOY_RC"; do
        [[ -z "$directory" ]] || rm -rf -- "$directory"
    done
    DEPLOY_STAGE=""
    DEPLOY_LAYOUT_STAGE=""
    DEPLOY_LAYOUT_OLD=""
    DEPLOY_RC=""
}

deploy_stow()
{
    (
        cd -- "$DEPLOY_RC"
        HOME="$DEPLOY_RC" stow --dir="$STOW_DIR" --target="$CONFIG_HOME" \
            --no-folding "$@" desktop
    )
}

deploy_configs()
{
    local rel
    deploy_validate
    DEPLOY_CHANGED=$((${#STOW_LINKS[@]} - DEPLOY_SKIPPED + ${#DEPLOY_STALE[@]}))
    if (( DRY_RUN )); then
        log "Would generate/reconcile the allowlisted Stow projection."
        for rel in "${STOW_LINKS[@]}"; do
            if deploy_owned_link "$rel"; then
                log "Already linked: $rel"
            else
                printf '[DRY-RUN] Stow: %s -> %s\n' "$CONFIG_HOME/$rel" "$REPO_DIR/configs/$rel"
            fi
        done
        for rel in "${DEPLOY_STALE[@]}"; do
            printf '[DRY-RUN] Remove obsolete owned link: %s\n' "$CONFIG_HOME/$rel"
        done
        log "Would run GNU Stow simulation then application on prepared target."
        return 0
    fi

    command -v stow >/dev/null 2>&1 || die "GNU Stow is required."
    mkdir -p -- "$CONFIG_HOME"
    deploy_prepare_projection
    if (( DEPLOY_CHANGED == 0 )); then
        stow_verify_target "$CONFIG_HOME"
        log "All managed links already verified; no deployment changes required."
        return 0
    fi
    # Move only objects covered by the verified backup; no --adopt.
    DEPLOY_STAGE=$(mktemp -d "$CONFIG_HOME/.debianconfigs-deploy-XXXXXXXX")
    for rel in "${DEPLOY_REPLACE[@]}" "${DEPLOY_STALE[@]}"; do
        mkdir -p -- "$(dirname "$DEPLOY_STAGE/$rel")"
        mv -T -- "$CONFIG_HOME/$rel" "$DEPLOY_STAGE/$rel"
    done
    # Keep shared parent directories real and allow unrelated entries to remain.
    for rel in "${STOW_LINKS[@]}"; do
        mkdir -p -- "$(dirname "$CONFIG_HOME/$rel")"
    done
    DEPLOY_RC=$(mktemp -d)
    deploy_stow --simulate --verbose=1 --stow
    deploy_stow --stow
    stow_verify_target "$CONFIG_HOME"
    log "Stow links verified: ${#STOW_LINKS[@]}"
    log "Changed: $DEPLOY_CHANGED; already linked: $DEPLOY_SKIPPED."
}
