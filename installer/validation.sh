#!/usr/bin/env bash

validation_commands()
{
    local command
    for command in python3 stow luac5.4 jq fc-scan fc-cache fc-list file cmp install systemctl; do
        if ! command -v "$command" >/dev/null 2>&1; then
            warn "Missing validation/deployment command: $command"
            return 1
        fi
    done
}

validation_config_tree()
{
    local root="$1" path name
    for path in hypr/hyprland.lua hypr/hyprland.consolidated.lua \
                waybar/config.jsonc waybar/style.css kitty/kitty.conf \
                swaync/config.json swaync/style.css \
                hypr/scripts/config-centre.py hypr/scripts/check-hyprland.lua \
                hypr/scripts/check-rasi.py rofi/themes/config-centre.rasi; do
        [[ -f "$root/$path" && -r "$root/$path" ]] ||
            die "Required configuration missing: $root/$path"
    done

    [[ -x "$root/hypr/scripts/config-centre.py" ]] ||
        die "Configuration centre is not executable."

    while IFS= read -r -d '' path; do
        luac5.4 -p "$path" || die "Invalid Lua: $path"
    done < <(find -H "$root/hypr" -type f -name '*.lua' -print0)

    while IFS= read -r -d '' path; do
        bash -n "$path" || die "Invalid shell script: $path"
        if [[ "$(head -n 1 "$path")" == '#!/bin/sh' ]]; then
            dash -n "$path" || die "Invalid POSIX shell script: $path"
        fi
        if [[ "${path##*/}" != hardware.sh ]]; then
            [[ -x "$path" ]] || die "Script is not executable: $path"
        fi
    done < <(find "$root/hypr/scripts" -type f -name '*.sh' -print0)

    python3 - "$root/hypr/scripts" <<'PYCODE' || die "Invalid Hyprland Python script."
from pathlib import Path
import sys
for p in Path(sys.argv[1]).glob("*.py"):
    compile(p.read_text(encoding="utf-8"), str(p), "exec")
PYCODE

    jq empty "$root/swaync/config.json" || die "Invalid SwayNC JSON."
    while IFS= read -r -d '' path; do
        python3 "$MODULE_DIR/validate-jsonc.py" "$path" ||
            die "Invalid Waybar JSONC: $path"
    done < <(find -H "$root/waybar" -type f -name '*.jsonc' -print0)

    log "Static configuration validation passed: $root"
}

# Git tracks the executable bit, not exact read/write permissions. Respect
# restrictive umasks without accepting executable or group/world-writable units.
validation_dropin_permissions()
{
    local path="$1" mode
    [[ -f "$path" && -r "$path" ]] || die "Unreadable systemd drop-in: $path"
    mode=$(stat -Lc '%a' "$path") || die "Cannot inspect systemd drop-in: $path"
    [[ "$mode" =~ ^[46][04][04]$ ]] ||
        die "Unsafe systemd drop-in permissions ($mode): $path"
}

validation_sources()
{
    local relative
    validation_config_tree "$REPO_DIR/configs"
    for relative in "${STOW_DROPINS[@]}"; do
        validation_dropin_permissions "$REPO_DIR/configs/$relative"
    done
    # Check all managed source trees and destination safety before taking a backup.
    # These validation routines normally enforce a backup on real deployments.
    (
        DRY_RUN=1
        deploy_validate
        assets_validate
    ) || die "Configuration or asset pre-validation failed."
}

validation_installed()
{
    local name relative

    validation_config_tree "$CONFIG_HOME"

    stow_collect_layout
    stow_layout_check
    stow_verify_target "$CONFIG_HOME"

    assets_paths
    assets_collect_fonts
    assets_fonts_identical || die "Installed fonts differ from repository."
    cmp -s -- "$ASSET_JPEG_SOURCE" "$ASSET_WALLPAPER_DIR/dune.jpeg" ||
        die "Desktop wallpaper differs from repository."
    cmp -s -- "$ASSET_PNG_SOURCE" "$ASSET_WALLPAPER_DIR/debian_dune.png" ||
        die "Kitty wallpaper differs from repository."
    assets_image_valid "$ASSET_AVATAR" || die "Hyprlock avatar is invalid."

    [[ -f "$CONFIG_HOME/hypr-local/hardware.conf" &&
       -r "$CONFIG_HOME/hypr-local/hardware.conf" ]] ||
        die "Local hardware configuration missing or unreadable."

    for relative in "${STOW_DROPINS[@]}"; do
        cmp -s -- "$REPO_DIR/configs/$relative" "$CONFIG_HOME/$relative" ||
            die "Installed systemd drop-in differs: $relative"
        validation_dropin_permissions "$CONFIG_HOME/$relative"
    done
    log "All installed configuration, font, wallpaper and systemd file checks passed."
}

# Don't start or restart a running desktop during deployment or rollback.
# Re-load unit definitions when a manager is available, defer otherwise.
refresh_user_systemd()
{
    if command -v systemctl >/dev/null 2>&1 &&
       systemctl --user show-environment >/dev/null 2>&1; then
        run systemctl --user daemon-reload || die "User systemd daemon-reload failed."
    else
        log "User systemd manager unavailable; reload deferred until login."
    fi
}

refresh_after_restore()
{
    if (( DRY_RUN )); then
        log "Would refresh font cache and user systemd after restoration."
        return 0
    fi
    if command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f || warn "Font cache refresh failed; run fc-cache -f manually."
    fi
    if command -v systemctl >/dev/null 2>&1 &&
       systemctl --user show-environment >/dev/null 2>&1; then
        systemctl --user daemon-reload ||
            warn "User daemon-reload failed; run systemctl --user daemon-reload manually."
    fi
}
