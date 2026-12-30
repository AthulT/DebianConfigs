#!/usr/bin/env bash

# ============================================================
# DebianConfigs package installation
# ============================================================

REQUIRED_PACKAGES=()
MISSING_PACKAGES=()
UNAVAILABLE_PACKAGES=()

packages_load()
{
    [[ -r "$PACKAGE_MANIFEST" ]] ||
        die "Cannot read package manifest: $PACKAGE_MANIFEST"

    local package
    local -A seen=()

    REQUIRED_PACKAGES=()

    while IFS= read -r package; do
        [[ "$package" =~ ^[a-z0-9][a-z0-9+.-]*$ ]] ||
            die "Invalid package name: $package"

        if [[ -n "${seen[$package]:-}" ]]; then
            die "Duplicate package: $package"
        fi

        seen["$package"]=1
        REQUIRED_PACKAGES+=("$package")

    done < <(
        sed -E \
            -e 's/#.*$//' \
            -e 's/^[[:space:]]+//' \
            -e 's/[[:space:]]+$//' \
            -e '/^$/d' \
            "$PACKAGE_MANIFEST"
    )

    (( ${#REQUIRED_PACKAGES[@]} > 0 )) ||
        die "Package manifest is empty."

    log "Loaded ${#REQUIRED_PACKAGES[@]} required packages."
}

packages_inventory()
{
    local package
    local status
    local candidate

    MISSING_PACKAGES=()
    UNAVAILABLE_PACKAGES=()

    for package in "${REQUIRED_PACKAGES[@]}"; do
        status=$(dpkg-query -W \
            -f='${db:Status-Abbrev}' \
            "$package" 2>/dev/null || true)

        case "$status" in
            ii*)
                continue
                ;;
        esac

        candidate=$(LC_ALL=C apt-cache policy "$package" |
            awk '/Candidate:/ && !found {print $2; found=1}')

        if [[ -z "$candidate" ||
              "$candidate" == "(none)" ]]; then

            UNAVAILABLE_PACKAGES+=("$package")
        else
            MISSING_PACKAGES+=("$package")
        fi
    done

    printf '\n=== Package inventory ===\n'

    printf 'Required:    %d\n' \
        "${#REQUIRED_PACKAGES[@]}"

    printf 'Installed:   %d\n' \
        "$((
            ${#REQUIRED_PACKAGES[@]} -
            ${#MISSING_PACKAGES[@]} -
            ${#UNAVAILABLE_PACKAGES[@]}
        ))"

    printf 'Missing:     %d\n' \
        "${#MISSING_PACKAGES[@]}"

    printf 'Unavailable: %d\n' \
        "${#UNAVAILABLE_PACKAGES[@]}"

    if (( ${#MISSING_PACKAGES[@]} > 0 )); then
        printf '\nPackages to install:\n'
        printf '  - %s\n' "${MISSING_PACKAGES[@]}"
    fi

    if (( ${#UNAVAILABLE_PACKAGES[@]} > 0 )); then
        printf '\nUnavailable packages:\n'
        printf '  - %s\n' "${UNAVAILABLE_PACKAGES[@]}"

        die "Required packages are unavailable."
    fi
}

packages_simulate()
{
    if (( ${#MISSING_PACKAGES[@]} == 0 )); then
        log "All required packages are already installed."
        return 0
    fi

    log "Simulating APT dependency resolution."

    LC_ALL=C apt-get \
        --simulate \
        --no-remove \
        --no-install-recommends \
        install "${MISSING_PACKAGES[@]}"

    log "APT simulation completed."
}

packages_install()
{
    packages_load

    if (( DRY_RUN )); then
        log "Using existing APT metadata in dry-run mode."
    elif [[ "${1:-refresh}" == reuse-metadata ]]; then
        log "Reusing APT metadata refreshed by the desktop package stage."
    else
        run sudo apt-get update
    fi

    packages_inventory
    packages_simulate

    if (( ${#MISSING_PACKAGES[@]} == 0 )); then
        return 0
    fi

    local options=(
        --no-remove
        --no-install-recommends
    )

    if (( ASSUME_YES )); then
        options+=(-y)
    fi

    run sudo apt-get \
        "${options[@]}" \
        install "${MISSING_PACKAGES[@]}"

    if (( ! DRY_RUN )); then
        packages_inventory

        (( ${#MISSING_PACKAGES[@]} == 0 )) ||
            die "Some required packages remain uninstalled."
    fi

    log "Package installation stage completed."
}
