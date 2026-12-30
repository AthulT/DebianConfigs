#!/usr/bin/env bash

# ============================================================
# DebianConfigs filesystem path safety
# ============================================================

path_validate_absolute()
{
    local path="$1"
    local normalized

    [[ "$path" == /* && "$path" != "/" ]] ||
        die "Unsafe absolute path: $path"

    [[ "$path" != *$'\t'* &&
       "$path" != *$'\n'* &&
       "$path" != *$'\r'* ]] ||
        die "Unsupported characters in path."

    normalized=$(realpath -ms -- "$path") ||
        die "Could not normalize path: $path"

    [[ "$normalized" == "$path" ]] ||
        die "Noncanonical path: $path"
}

path_validate_no_symlinks()
{
    local path="$1"
    local component
    local current=""
    local -a components=()

    path_validate_absolute "$path"

    IFS='/' read -r -a components <<< "${path#/}"

    for component in "${components[@]}"; do
        current="$current/$component"

        [[ ! -L "$current" ]] ||
            die "Symlinked path component: $current"

        if [[ -e "$current" && "$current" != "$path" ]]; then
            [[ -d "$current" ]] ||
                die "Non-directory path component: $current"
        fi
    done
}

path_validate_parent()
{
    local path="$1"
    local parent

    path_validate_absolute "$path"

    parent=$(dirname -- "$path")

    if [[ "$parent" != "/" ]]; then
        path_validate_no_symlinks "$parent"

        if [[ -e "$parent" ]]; then
            [[ -d "$parent" ]] ||
                die "Invalid parent directory: $parent"
        fi
    fi
}

path_validate_directory()
{
    local path="$1"

    path_validate_no_symlinks "$path"

    if [[ -e "$path" ]]; then
        [[ -d "$path" ]] ||
            die "Expected directory: $path"
    fi
}

path_validate_regular_file()
{
    local path="$1"

    path_validate_no_symlinks "$path"

    if [[ -e "$path" ]]; then
        [[ -f "$path" ]] ||
            die "Expected regular file: $path"
    fi
}
