#!/usr/bin/env bash

set -euo pipefail

URL_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/hypr/personal/meeting-url"

# Default browser for meetings.
BROWSER="chromium"

# Alternatives:
# BROWSER="firefox-esr"
# BROWSER="google-chrome"

# Default destination when no personal meeting is configured.
DEFAULT_URL="https://meet.google.com/"

URL="$DEFAULT_URL"

if [[ -r "$URL_FILE" ]]; then
    PERSONAL_URL="$(head -n 1 "$URL_FILE")"

    if [[ "$PERSONAL_URL" =~ ^https://meet\.google\.com/[a-zA-Z0-9-]+$ ]]; then
        URL="$PERSONAL_URL"
    fi
fi

if command -v "$BROWSER" >/dev/null 2>&1; then
    exec "$BROWSER" "$URL"
else
    exec xdg-open "$URL"
fi
