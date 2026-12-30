#!/usr/bin/env bash

# ============================================================
# DebianConfigs repository management
# ============================================================

repository_validate()
{
    local actual_root
    local expected_root
    local origin

    actual_root=$(git -C "$REPO_DIR" rev-parse \
        --show-toplevel 2>/dev/null) ||
        die "Not a valid Git repository: $REPO_DIR"

    expected_root=$(realpath "$REPO_DIR")

    [[ "$actual_root" == "$expected_root" ]] ||
        die "Repository directory is not the Git root."

    origin=$(git -C "$REPO_DIR" remote get-url origin) ||
        die "Repository has no origin remote."

    case "$origin" in
        https://github.com/AthulT/DebianConfigs.git|https://github.com/AthulT/DebianConfigs|git@github.com:AthulT/DebianConfigs.git|ssh://git@github.com/AthulT/DebianConfigs.git)
            ;;
        *)
            die "Unexpected repository origin: $origin"
            ;;
    esac

    log "Repository validated: $REPO_DIR"
}

repository_validate_content()
{
    local directory

    [[ -f "$REPO_DIR/installer/packages.txt" ]] ||
        die "Package manifest missing."

    for directory in "${MANAGED_CONFIGS[@]}"; do
        [[ -d "$REPO_DIR/configs/$directory" ]] ||
            die "Missing configuration directory: $directory"
    done

    [[ -d "$REPO_DIR/fonts" ]] ||
        die "Repository font directory missing."

    log "Required repository content is present."
}

repository_update_validate()
{
    local branch
    local changes

    branch=$(git -C "$REPO_DIR" branch --show-current)

    [[ "$branch" == "$REPO_BRANCH" ]] ||
        die "Switch to $REPO_BRANCH before updating."

    changes=$(git -C "$REPO_DIR" status \
        --porcelain --untracked-files=normal)

    if [[ -n "$changes" ]]; then
        die "Repository contains local changes. Update refused."
    fi

}

repository_update()
{
    repository_update_validate
    run git -C "$REPO_DIR" pull \
        --ff-only origin "$REPO_BRANCH"

    log "Repository update operation completed."
}

repository_prepare()
{
    if [[ -e "$REPO_DIR" || -L "$REPO_DIR" ]]; then
        repository_validate
        repository_validate_content

        if [[ "$MODE" == "update" ]]; then
            repository_update
            repository_validate_content
        else
            log "Reusing existing repository without updating."
        fi
    else
        if [[ "$MODE" == "update" ]]; then
            die "Cannot update a repository that does not exist."
        fi

        log "Repository not found. Clone required."

        run mkdir -p "$(dirname "$REPO_DIR")"

        run git clone \
            --branch "$REPO_BRANCH" \
            "$REPO_URL" "$REPO_DIR"

        if (( DRY_RUN )); then
            log "Repository content validation deferred."
            return 0
        fi

        repository_validate
        repository_validate_content
    fi

    MODULE_DIR="$REPO_DIR/installer"
    PACKAGE_MANIFEST="$MODULE_DIR/packages.txt"
}
