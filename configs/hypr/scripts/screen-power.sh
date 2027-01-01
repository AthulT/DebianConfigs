#!/usr/bin/env bash
# Native 0.57 Lua dispatcher. Keeping the Lua out of hypridle's config avoids
# a nested-brace parsing dependency.
set -Eeuo pipefail
case "${1:-}" in
    on|off) hyprctl eval "hl.dispatch(hl.dsp.dpms({action = \"$1\"}))" ;;
    *) exit 2 ;;
esac
