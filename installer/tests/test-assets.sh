#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

REPO_DIR="$(realpath "$SCRIPT_DIR/../..")"

TEST_ROOT=$(mktemp -d)

trap 'rm -rf -- "$TEST_ROOT"' EXIT

HOME="$TEST_ROOT/home"

CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_DIR="$HOME/.local/state/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"

export HOME
export XDG_CONFIG_HOME="$CONFIG_HOME"
export XDG_DATA_HOME="$DATA_HOME"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_CACHE_HOME="$HOME/.cache"

ASSET_ACCOUNTS_DIR="$TEST_ROOT/accounts"

MANAGED_CONFIGS=(
    hypr waybar kitty rofi swaync swayosd themes
)

DRY_RUN=1

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

source "$REPO_DIR/installer/backup.sh"
source "$REPO_DIR/installer/rollback.sh"
source "$REPO_DIR/installer/assets.sh"

mkdir -p \
    "$HOME" \
    "$DATA_HOME/fonts" \
    "$ASSET_ACCOUNTS_DIR" \
    "$XDG_CACHE_HOME"

printf 'unrelated font placeholder\n' \
    > "$DATA_HOME/fonts/unrelated.txt"

# Restrict Fontconfig to the sandbox.
cat > "$TEST_ROOT/fonts.conf" <<CONFIG
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
    <dir>$DATA_HOME/fonts/DebianConfigs</dir>
    <cachedir>$XDG_CACHE_HOME/fontconfig</cachedir>
</fontconfig>
CONFIG

export FONTCONFIG_FILE="$TEST_ROOT/fonts.conf"

printf '\n=== TEST 1: Dry-run ===\n'

assets_install

[[ ! -e "$ASSET_FONT_DIR" ]]
[[ ! -e "$ASSET_WALLPAPER_DIR" ]]
[[ ! -e "$ASSET_AVATAR" ]]
[[ ! -e "$STATE_DIR" ]]

echo "PASS: Dry-run created no managed assets"

printf '\n=== TEST 2: Backup requirement ===\n'

DRY_RUN=0

if (assets_install); then
    die "Asset installation permitted without backup."
fi

echo "PASS: Installation without backup rejected"

printf '\n=== TEST 3: Backup and asset installation ===\n'

backup_create installation

SNAPSHOT="$CURRENT_BACKUP"

assets_install

[[ -d "$ASSET_FONT_DIR" ]]
[[ -f "$ASSET_WALLPAPER_DIR/dune.jpeg" ]]
[[ -f "$ASSET_WALLPAPER_DIR/debian_dune.png" ]]
[[ -f "$ASSET_AVATAR" ]]

echo "PASS: Asset installation completed"

printf '\n=== TEST 4: Font inventory ===\n'

[[ "${#ASSET_FONTS[@]}" -eq 41 ]]

for font in "${ASSET_FONTS[@]}"; do
    installed="$ASSET_FONT_DIR/${font##*/}"

    cmp -s -- "$font" "$installed"

    [[ "$(stat -c '%a' "$installed")" == 644 ]]
done

echo "PASS: All 41 fonts installed correctly"

printf '\n=== TEST 5: Fontconfig resolution ===\n'

for family in \
    "SFNS Display" \
    "FiraCode Nerd Font" \
    "Symbols Nerd Font" \
    "Courier Prime" \
    "Font Awesome 6 Free"
do
    resolved=$(fc-match -f '%{family}\n' "$family")

    [[ "$resolved" == *"$family"* ]] ||
        die "Font family not resolved: $family"

    printf 'PASS: %s -> %s\n' "$family" "$resolved"
done

printf '\n=== TEST 6: Wallpaper integrity ===\n'

cmp -s -- \
    "$ASSET_JPEG_SOURCE" \
    "$ASSET_WALLPAPER_DIR/dune.jpeg"

cmp -s -- \
    "$ASSET_PNG_SOURCE" \
    "$ASSET_WALLPAPER_DIR/debian_dune.png"

echo "PASS: Both wallpapers match repository sources"

printf '\n=== TEST 7: Generic avatar ===\n'

[[ ! -L "$ASSET_AVATAR" ]]

[[ "$(assets_image_type "$ASSET_AVATAR")" == image/png ]]

file "$ASSET_AVATAR"

echo "PASS: Generic PNG avatar generated"

printf '\n=== TEST 8: Idempotency ===\n'

BEFORE=$(stat -c '%i %Y' \
    "$ASSET_FONT_DIR" \
    "$ASSET_WALLPAPER_DIR/dune.jpeg" \
    "$ASSET_WALLPAPER_DIR/debian_dune.png" \
    "$ASSET_AVATAR")

assets_install

AFTER=$(stat -c '%i %Y' \
    "$ASSET_FONT_DIR" \
    "$ASSET_WALLPAPER_DIR/dune.jpeg" \
    "$ASSET_WALLPAPER_DIR/debian_dune.png" \
    "$ASSET_AVATAR")

[[ "$BEFORE" == "$AFTER" ]]

echo "PASS: Existing identical assets not replaced"

printf '\n=== TEST 9: Personal avatar priority ===\n'

cp -- "$ASSET_AVATAR" "$ASSET_ACCOUNTS_DIR/$(id -un)"

rm -- "$ASSET_AVATAR"

assets_install_avatar

[[ -L "$ASSET_AVATAR" ]]

[[ "$(readlink "$ASSET_AVATAR")" == \
    "$ASSET_ACCOUNTS_DIR/$(id -un)" ]]

echo "PASS: AccountsService avatar selected"

printf '\n=== TEST 10: Existing avatar preservation ===\n'

BEFORE=$(readlink "$ASSET_AVATAR")

assets_install_avatar

[[ "$(readlink "$ASSET_AVATAR")" == "$BEFORE" ]]

echo "PASS: Existing avatar preserved"

printf '\n=== TEST 11: Broken avatar and SVG rejection ===\n'

rm -- "$ASSET_AVATAR"

ln -s "$HOME/missing-avatar" "$ASSET_AVATAR"

rm -- "$ASSET_ACCOUNTS_DIR/$(id -un)"

printf '<svg xmlns="http://www.w3.org/2000/svg"/>\n' \
    > "$HOME/.face"

assets_install_avatar

[[ -f "$ASSET_AVATAR" && ! -L "$ASSET_AVATAR" ]]

[[ "$(assets_image_type "$ASSET_AVATAR")" == image/png ]]

echo "PASS: Broken avatar replaced; SVG candidate skipped"

printf '\n=== TEST 12: Unrelated fonts preserved ===\n'

grep -qx 'unrelated font placeholder' \
    "$DATA_HOME/fonts/unrelated.txt"

echo "PASS: Unrelated user fonts preserved"

printf '\n=== TEST 13: Rollback integration ===\n'

rollback_restore "$SNAPSHOT"

[[ ! -e "$ASSET_FONT_DIR" ]]
[[ ! -e "$ASSET_WALLPAPER_DIR/dune.jpeg" ]]
[[ ! -e "$ASSET_WALLPAPER_DIR/debian_dune.png" ]]
[[ ! -e "$ASSET_AVATAR" ]]

grep -qx 'unrelated font placeholder' \
    "$DATA_HOME/fonts/unrelated.txt"

echo "PASS: Installed assets rolled back"

printf '\nALL ASSET INSTALLATION TESTS PASSED\n'
