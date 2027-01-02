#!/usr/bin/env bash
# The active/previous selection is a local preference, not part of the shared
# Stow layout or the fixed snapshot scope. Journal its changes for this run.
THEME_ARMED=0
THEME_PATHS=()
THEME_TARGETS=()
THEME_CHOSEN=""

theme_tool()
{
    env XDG_CONFIG_HOME="$CONFIG_HOME" XDG_STATE_HOME="$STATE_HOME" \
        python3 "$REPO_DIR/configs/hypr/scripts/debian-theme" "$@"
}

theme_choose()
{
    local current answer
    theme_tool validate || die "Theme catalog or selection is invalid."
    current=$(theme_tool status) || die "Cannot read theme preference."
    THEME_CHOSEN="${THEME_REQUEST:-$current}"
    if [[ -z "$THEME_REQUEST" && "$current" == "mocha (not initialized)" ]]; then
        THEME_CHOSEN=mocha
        if (( ! DRY_RUN && ! ASSUME_YES )) && [[ -t 0 ]]; then
            printf '\nChoose a desktop theme:\n  1) Catppuccin Mocha (existing appearance)\n  2) Dune Sandstorm\n  3) Hyprland default-inspired\n'
            while true; do
                read -r -p "Theme [1]: " answer || die "Theme selection cancelled."
                case "$answer" in
                    ""|1) THEME_CHOSEN=mocha; break ;;
                    2) THEME_CHOSEN=dune; break ;;
                    3) THEME_CHOSEN=hyprland; break ;;
                    *) printf 'Enter 1, 2 or 3.\n' ;;
                esac
            done
        fi
    fi
    log "Selected desktop theme: $THEME_CHOSEN"
}

theme_prepare()
{
    local path
    if (( DRY_RUN )); then
        theme_tool "$THEME_CHOSEN" --dry-run --no-reload --provision --installer
        return
    fi
    THEME_PATHS=("$CONFIG_HOME/hypr-local/active-theme" "$CONFIG_HOME/hypr-local/previous-theme" "$HOME/.local/bin/debian-theme")
    THEME_TARGETS=()
    for path in "${THEME_PATHS[@]}"; do
        if [[ -L "$path" ]]; then
            THEME_TARGETS+=("$(readlink -- "$path")")
        else
            [[ ! -e "$path" ]] || die "Unmanaged theme object: $path"
            THEME_TARGETS+=("")
        fi
    done
    THEME_ARMED=1
    theme_tool "$THEME_CHOSEN" --no-reload --provision --installer
}

theme_restore()
{
    (( THEME_ARMED )) || return 0
    local i path target stage
    for i in "${!THEME_PATHS[@]}"; do
        path="${THEME_PATHS[$i]}"
        target="${THEME_TARGETS[$i]}"
        path_validate_parent "$path"
        [[ ! -e "$path" || -L "$path" ]] || die "Refusing to overwrite unmanaged object: $path"
        if [[ -n "$target" ]]; then
            stage=$(mktemp -d -- "$(dirname -- "$path")/.theme-XXXXXXXX")
            ln -s -- "$target" "$stage/link"
            mv -Tf -- "$stage/link" "$path"
            rmdir -- "$stage"
        elif [[ -L "$path" ]]; then
            rm -- "$path"
        fi
    done
    THEME_ARMED=0
    log "Original theme preference restored."
}
