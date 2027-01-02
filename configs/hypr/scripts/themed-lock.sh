#!/bin/sh
# Use native Hyprlock, never a substitute locker. Prefer a complete themed
# config; the previous known-good modular configuration is always available.
set -eu
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
theme="$config_home/hypr-local/active-theme"
fallback="$config_home/hypr/hyprlock.conf"
config="$fallback"
if [ -r "$theme/name" ] && [ -r "$theme/hyprlock.conf" ]; then
    case "$(cat "$theme/name")" in
        mocha|hyprland|dune) config="$theme/hyprlock.conf" ;;
    esac
fi
if [ "$config" = "$fallback" ]; then
    exec hyprlock --config "$fallback" --grace 0 --no-fade-in
fi
# If a selected theme is rejected at runtime, try the known-good lock config.
if hyprlock --config "$config" --grace 0 --no-fade-in; then
    exit 0
fi
exec hyprlock --config "$fallback" --grace 0 --no-fade-in
