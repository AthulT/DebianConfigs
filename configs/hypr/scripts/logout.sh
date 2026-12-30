#!/bin/sh

choice=$(
    printf '%s\n' "Cancel" "Log out" |
        LC_ALL=C.UTF-8 rofi -theme "$HOME/.config/rofi/themes/mocha-logout.rasi" -dmenu -i -p "End Hyprland session?"
)

case "$choice" in
    "Log out")
        hyprshutdown
        ;;
    *)
        exit 0
        ;;
esac
