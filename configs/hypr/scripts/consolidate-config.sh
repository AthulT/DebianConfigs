#!/usr/bin/env bash

set -euo pipefail

##################################################
# HYPRLAND CONFIGURATION CONSOLIDATOR
# Debian Forky / Hyprland Lua
##################################################

CONFIG_DIR="${HYPR_CONFIG_DIR:-$HOME/.config/hypr}"

OUTPUT="${1:-$CONFIG_DIR/hyprland.consolidated.lua}"

ENTRYPOINT="$CONFIG_DIR/hyprland.lua"

##################################################
# ACTIVE MODULE ALLOWLIST
##################################################

MODULES=(
    modules/hardware.lua
    modules/monitors.lua
    modules/programs.lua
    modules/autostart.lua
    modules/environment.lua
    modules/permissions.lua
    modules/appearance.lua
    modules/animations.lua
    modules/layouts.lua
    modules/misc.lua
    modules/input.lua
    modules/keybindings.lua
    modules/workspace_policy.lua
    modules/workspaces.lua
    modules/windowrules.lua
    modules/applications.lua
    modules/groups.lua
    modules/resize.lua
    modules/screenshots.lua
    modules/displays.lua
    themes/init.lua
    themes/mocha.lua
    themes/dune.lua
    themes/hyprland.lua
)

# Alternative themes can be added when installed:
# MODULES+=(themes/macchiato.lua)
# MODULES+=(themes/frappe.lua)
# MODULES+=(themes/latte.lua)

##################################################
# VALIDATION
##################################################

if [[ ! -f "$ENTRYPOINT" ]]; then
    echo "ERROR: Missing entry point: $ENTRYPOINT" >&2
    exit 1
fi

if ! command -v luac5.4 >/dev/null 2>&1; then
    echo "ERROR: Install lua5.4 before consolidation." >&2
    exit 1
fi

for module in "${MODULES[@]}"; do
    if [[ ! -f "$CONFIG_DIR/$module" ]]; then
        echo "ERROR: Missing module: $module" >&2
        exit 1
    fi

    luac5.4 -p "$CONFIG_DIR/$module"
done

luac5.4 -p "$ENTRYPOINT"

# Prevent accidental overwrite of the live configuration.
if [[ "$(realpath -m "$OUTPUT")" == \
      "$(realpath -m "$ENTRYPOINT")" ]]; then
    echo "ERROR: Refusing to overwrite live configuration." >&2
    exit 1
fi

##################################################
# TEMPORARY OUTPUT
##################################################

mkdir -p "$(dirname "$OUTPUT")"

TEMP_FILE=$(mktemp "${OUTPUT}.tmp.XXXXXX")

trap 'rm -f -- "$TEMP_FILE"' EXIT

##################################################
# GENERATE CONSOLIDATED CONFIGURATION
##################################################

{
    cat <<'HEADER'
--------------------------------------------------
-- HYPRLAND CONSOLIDATED CONFIGURATION
-- Automatically generated.
--
-- Edit the modular configuration instead.
-- Regenerate using scripts/consolidate-config.sh.
--
-- External scripts, wallpapers and application
-- configurations remain separate dependencies.
--------------------------------------------------

HEADER

    for module in "${MODULES[@]}"; do

        module_name="${module%.lua}"
        module_name="${module_name//\//.}"

        printf '\n'
        printf '%s\n' \
            '--------------------------------------------------'
        printf -- '-- MODULE: %s\n' "$module"
        printf '%s\n' \
            '--------------------------------------------------'

        printf 'package.preload["%s"] = function(...)\n' \
            "$module_name"

        cat "$CONFIG_DIR/$module"

        printf '\nend\n'

    done

    printf '\n'
    printf '%s\n' \
        '--------------------------------------------------'
    printf '%s\n' '-- ORIGINAL ENTRY POINT'
    printf '%s\n' \
        '--------------------------------------------------'

    cat "$ENTRYPOINT"

    printf '\n'

} > "$TEMP_FILE"

##################################################
# FINAL VALIDATION AND PUBLICATION
##################################################

luac5.4 -p "$TEMP_FILE"

chmod 644 "$TEMP_FILE"

mv -f -- "$TEMP_FILE" "$OUTPUT"

trap - EXIT

printf '\nConsolidation successful.\n'
printf 'Modules embedded: %s\n' "${#MODULES[@]}"
printf 'Output: %s\n' "$OUTPUT"
printf 'Lines: %s\n' "$(wc -l < "$OUTPUT")"
printf 'Size: %s bytes\n' "$(wc -c < "$OUTPUT")"
printf 'Lua syntax validation: PASS\n'

