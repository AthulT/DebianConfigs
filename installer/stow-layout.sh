#!/usr/bin/env bash
# Projection of the allowlisted desktop configuration into one Stow package.
# Canonical data remains in configs/. The projection contains only relative links.

STOW_WHOLE=(hypr waybar rofi swaync swayosd themes)
STOW_DROPINS=(
    systemd/user/swaync.service.d/90-hyprland-session.conf
    systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf
)
STOW_DIR="$REPO_DIR/stow"
STOW_PACKAGE="$STOW_DIR/desktop"
STOW_LINKS=()
STOW_KITTY=()

stow_collect_layout()
{
    local name path
    STOW_KITTY=()
    STOW_LINKS=("${STOW_WHOLE[@]}")

    for name in "${STOW_WHOLE[@]}" kitty; do
        [[ -d "$REPO_DIR/configs/$name" && ! -L "$REPO_DIR/configs/$name" ]] ||
            die "Invalid canonical configuration directory: $name"
    done

    # Only the existing Kitty configuration entries, not the asset library.
    while IFS= read -r -d '' path; do
        name="${path##*/}"
        [[ "$name" != Wallpapers ]] || continue
        [[ ! -L "$path" && ( -f "$path" || -d "$path" ) ]] ||
            die "Unsupported Kitty source object: $path"
        STOW_KITTY+=("kitty/$name")
    done < <(find "$REPO_DIR/configs/kitty" -mindepth 1 -maxdepth 1 -print0 | sort -z)

    [[ -f "$REPO_DIR/configs/kitty/kitty.conf" ]] ||
        die "Canonical Kitty configuration missing."

    STOW_LINKS+=("${STOW_KITTY[@]}" "${STOW_DROPINS[@]}")

    for path in "${STOW_DROPINS[@]}"; do
        path_validate_regular_file "$REPO_DIR/configs/$path"
        [[ -f "$REPO_DIR/configs/$path" ]] ||
            die "Missing systemd drop-in: $path"
    done
}

stow_layout_check()
{
    local package="${1:-$STOW_PACKAGE}"
    local rel actual expected count=0
    local -A allowed=()

    [[ -d "$package" && ! -L "$package" ]] ||
        die "Missing or invalid Stow package: $package"
    [[ -f "$package/.stow-local-ignore" && ! -L "$package/.stow-local-ignore" ]] ||
        die "Stow package ignore file missing."

    for rel in "${STOW_LINKS[@]}"; do
        allowed["$rel"]=1
        [[ -L "$package/$rel" ]] || die "Projection link missing: $rel"
        actual=$(readlink -- "$package/$rel")
        [[ "$actual" != /* ]] || die "Projection contains an absolute link: $rel"
        expected=$(realpath -ms -- "$(dirname "$package/$rel")/$actual")
        [[ "$expected" == "$REPO_DIR/configs/$rel" &&
           -e "$package/$rel" ]] ||
            die "Incorrect projection link: $rel"
    done

    # Refuse extra files or directory trees; the package is a strict allowlist.
    while IFS= read -r -d '' rel; do
        if [[ "$rel" == .stow-local-ignore ]]; then
            continue
        fi
        if [[ -L "$package/$rel" ]]; then
            [[ -n "${allowed[$rel]:-}" ]] ||
                die "Unexpected projection link: $rel"
            count=$((count + 1))
        elif [[ -d "$package/$rel" ]]; then
            case "$rel" in
                kitty|systemd|systemd/user|systemd/user/swaync.service.d|systemd/user/hyprpolkitagent.service.d) ;;
                *) die "Unexpected projection directory: $rel" ;;
            esac
        else
            die "Unexpected projection object: $rel"
        fi
    done < <(find "$package" -mindepth 1 -printf '%P\0')

    (( count == ${#STOW_LINKS[@]} )) ||
        die "Projection link count does not match managed scope."
}

stow_prepare_layout()
{
    local stage rel link

    path_validate_directory "$STOW_DIR"
    path_validate_directory "$STOW_PACKAGE"
    stow_collect_layout

    if [[ -d "$STOW_PACKAGE" ]]; then
        stow_layout_check
        log "Existing Stow package verified."
        return 0
    fi

    mkdir -p -- "$STOW_DIR"
    stage=$(mktemp -d "$STOW_DIR/.desktop-XXXXXXXX")
    # Override builtin/global ignores explicitly; only the allowlisted projection
    # is present, and Stow always ignores its own local ignore file.
    printf '# Explicit allowlisted projection; no additional ignores.\n' > "$stage/.stow-local-ignore"

    for rel in "${STOW_LINKS[@]}"; do
        mkdir -p -- "$(dirname "$stage/$rel")"
        link=$(realpath -ms --relative-to="$(dirname "$stage/$rel")" "$REPO_DIR/configs/$rel")
        ln -s -- "$link" "$stage/$rel"
    done

    stow_layout_check "$stage"
    mv -T -- "$stage" "$STOW_PACKAGE"
    log "Created relocatable Stow package: $STOW_PACKAGE"
}

stow_verify_target()
{
    local target="$1"
    local rel actual lexical

    # Kitty and systemd parents must remain real directories, so they can
    # contain local assets and unrelated systemd configuration.
    for rel in kitty systemd systemd/user systemd/user/swaync.service.d systemd/user/hyprpolkitagent.service.d; do
        [[ -d "$target/$rel" && ! -L "$target/$rel" ]] ||
            die "Expected real target directory: $target/$rel"
    done

    for rel in "${STOW_LINKS[@]}"; do
        [[ -L "$target/$rel" && -e "$target/$rel" ]] || die "Missing or dangling managed symlink: $target/$rel"
        actual=$(readlink -- "$target/$rel")
        [[ "$actual" != /* ]] || die "Non-relocatable live symlink: $target/$rel"
        lexical=$(realpath -ms -- "$(dirname "$target/$rel")/$actual")
        [[ "$lexical" == "$STOW_PACKAGE/$rel" ]] ||
            die "Link is not owned by the desktop Stow package: $target/$rel"
        [[ "$(realpath -e -- "$target/$rel")" == "$(realpath -e -- "$REPO_DIR/configs/$rel")" ]] ||
            die "Link resolves to incorrect canonical file: $target/$rel"
    done
}
