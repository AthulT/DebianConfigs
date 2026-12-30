#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_ROOT=$(
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
    pwd
)

SANDBOX=$(mktemp -d)

trap 'rm -rf -- "$SANDBOX"' EXIT

export HOME="$SANDBOX/home"

REPO_DIR="$SANDBOX/repository"
CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_HOME="$HOME/.local/state"
STATE_DIR="$STATE_HOME/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"

DRY_RUN=0

MANAGED_CONFIGS=(
    hypr waybar kitty rofi swaync swayosd themes
)

log()
{
    printf '[INFO] %s\n' "$*"
}

die()
{
    printf '[ERROR] %s\n' "$*" >&2
    exit 1
}

source "$PROJECT_ROOT/installer/backup.sh"
source "$PROJECT_ROOT/installer/rollback.sh"

PASSED=0

pass()
{
    PASSED=$((PASSED + 1))
    printf 'PASS: %s\n' "$*"
}

expect_failure()
{
    if ( "$@" ); then
        die "Unsafe operation unexpectedly succeeded: $*"
    fi
}

EXTERNAL="$SANDBOX/external"

mkdir -p \
    "$REPO_DIR" \
    "$CONFIG_HOME/hypr" \
    "$CONFIG_HOME/hypr-local" \
    "$DATA_HOME" \
    "$STATE_HOME" \
    "$HOME/Pictures/Wallpapers" \
    "$EXTERNAL"

printf 'Protected hardware configuration\n' \
    > "$EXTERNAL/hardware.conf"

printf 'Protected wallpaper\n' \
    > "$EXTERNAL/dune.jpeg"

printf 'Original Hyprland configuration\n' \
    > "$CONFIG_HOME/hypr/hyprland.lua"

printf 'Original hardware configuration\n' \
    > "$CONFIG_HOME/hypr-local/hardware.conf"

cp -a "$EXTERNAL" "$SANDBOX/external-original"

# ==================================================
# Test 1: Symlinked configuration root
# ==================================================

printf '\n=== TEST 1: Symlinked configuration root ===\n'

mv "$CONFIG_HOME" "$SANDBOX/config-original"

ln -s "$EXTERNAL" "$CONFIG_HOME"

expect_failure backup_create installation

[[ ! -e "$BACKUP_DIR" ]]

rm -- "$CONFIG_HOME"

mv "$SANDBOX/config-original" "$CONFIG_HOME"

pass "Symlinked configuration root rejected"

# ==================================================
# Test 2: Symlinked hardware configuration parent
# ==================================================

printf '\n=== TEST 2: Symlinked hardware parent ===\n'

mv "$CONFIG_HOME/hypr-local" \
    "$SANDBOX/hardware-original"

ln -s "$EXTERNAL" "$CONFIG_HOME/hypr-local"

expect_failure backup_create installation

rm -- "$CONFIG_HOME/hypr-local"

mv "$SANDBOX/hardware-original" \
    "$CONFIG_HOME/hypr-local"

pass "Symlinked hardware parent rejected"

# ==================================================
# Test 3: Symlinked wallpaper directory
# ==================================================

printf '\n=== TEST 3: Symlinked wallpaper directory ===\n'

mv "$HOME/Pictures/Wallpapers" \
    "$SANDBOX/wallpapers-original"

ln -s "$EXTERNAL" "$HOME/Pictures/Wallpapers"

expect_failure backup_create installation

rm -- "$HOME/Pictures/Wallpapers"

mv "$SANDBOX/wallpapers-original" \
    "$HOME/Pictures/Wallpapers"

pass "Symlinked wallpaper directory rejected"

# ==================================================
# Test 4: Symlinked data directory
# ==================================================

printf '\n=== TEST 4: Symlinked data directory ===\n'

mv "$DATA_HOME" "$SANDBOX/data-original"

ln -s "$EXTERNAL" "$DATA_HOME"

expect_failure backup_create installation

rm -- "$DATA_HOME"

mv "$SANDBOX/data-original" "$DATA_HOME"

pass "Symlinked data directory rejected"

# ==================================================
# Test 5: Symlinked installer state
# ==================================================

printf '\n=== TEST 5: Symlinked installer state ===\n'

ln -s "$EXTERNAL" "$STATE_DIR"

expect_failure backup_create installation

rm -- "$STATE_DIR"

pass "Symlinked installer state rejected"

# ==================================================
# Test 6: Symlinked backup storage
# ==================================================

printf '\n=== TEST 6: Symlinked backup storage ===\n'

mkdir -p "$STATE_DIR"

ln -s "$EXTERNAL" "$BACKUP_DIR"

expect_failure backup_create installation

rm -- "$BACKUP_DIR"

pass "Symlinked backup storage rejected"

# ==================================================
# Test 7: Symlinked repository
# ==================================================

printf '\n=== TEST 7: Symlinked repository ===\n'

mv "$REPO_DIR" "$SANDBOX/repository-original"

ln -s "$EXTERNAL" "$REPO_DIR"

expect_failure backup_create installation

rm -- "$REPO_DIR"

mv "$SANDBOX/repository-original" "$REPO_DIR"

pass "Symlinked repository rejected"

# ==================================================
# Test 8: Noncanonical configuration path
# ==================================================

printf '\n=== TEST 8: Noncanonical configuration path ===\n'

ORIGINAL_CONFIG_HOME="$CONFIG_HOME"

CONFIG_HOME="$HOME/.config/../.config"

expect_failure backup_create installation

CONFIG_HOME="$ORIGINAL_CONFIG_HOME"

pass "Noncanonical configuration path rejected"

# ==================================================
# Test 9: Parent redirected after backup
# ==================================================

printf '\n=== TEST 9: Parent redirected after backup ===\n'

backup_create installation

ORIGINAL_BACKUP="$CURRENT_BACKUP"

printf 'Modified Hyprland configuration\n' \
    > "$CONFIG_HOME/hypr/hyprland.lua"

mv "$CONFIG_HOME/hypr-local" \
    "$SANDBOX/hardware-original"

ln -s "$EXTERNAL" "$CONFIG_HOME/hypr-local"

expect_failure rollback_restore "$ORIGINAL_BACKUP"

grep -qx 'Modified Hyprland configuration' \
    "$CONFIG_HOME/hypr/hyprland.lua"

grep -qx 'Protected hardware configuration' \
    "$EXTERNAL/hardware.conf"

[[ -L "$CONFIG_HOME/hypr-local" ]]

rm -- "$CONFIG_HOME/hypr-local"

mv "$SANDBOX/hardware-original" \
    "$CONFIG_HOME/hypr-local"

pass "Rollback rejected redirected parent before modification"

# ==================================================
# Test 10: Valid final-object symlink
# ==================================================

printf '\n=== TEST 10: Valid final-object symlink ===\n'

mkdir -p "$DATA_HOME/hyprlock"

ln -s "$EXTERNAL/hardware.conf" \
    "$DATA_HOME/hyprlock/avatar"

backup_create installation

ITEM=$(
    awk -F '\t' \
        -v path="$DATA_HOME/hyprlock/avatar" \
        '$3 == path {print $1}' \
        "$CURRENT_BACKUP/manifest.tsv"
)

[[ -n "$ITEM" ]]
[[ -L "$CURRENT_BACKUP/items/$ITEM" ]]

[[ "$(readlink "$CURRENT_BACKUP/items/$ITEM")" \
    == "$EXTERNAL/hardware.conf" ]]

pass "Final-object symlink preserved"

# ==================================================
# Test 11: Dangling final-object symlink
# ==================================================

printf '\n=== TEST 11: Dangling final-object symlink ===\n'

rm -- "$DATA_HOME/hyprlock/avatar"

ln -s "$SANDBOX/nonexistent-avatar" \
    "$DATA_HOME/hyprlock/avatar"

backup_create installation

ITEM=$(
    awk -F '\t' \
        -v path="$DATA_HOME/hyprlock/avatar" \
        '$3 == path {print $1}' \
        "$CURRENT_BACKUP/manifest.tsv"
)

[[ -n "$ITEM" ]]
[[ -L "$CURRENT_BACKUP/items/$ITEM" ]]
[[ ! -e "$CURRENT_BACKUP/items/$ITEM" ]]

[[ "$(readlink "$CURRENT_BACKUP/items/$ITEM")" \
    == "$SANDBOX/nonexistent-avatar" ]]

pass "Dangling final-object symlink preserved"

# ==================================================
# Test 12: External content protection
# ==================================================

printf '\n=== TEST 12: External content protection ===\n'

diff -qr "$SANDBOX/external-original" "$EXTERNAL"

pass "All external protected files remain unchanged"

printf '\n=== Integrated path safety summary ===\n'
printf 'Passed: %s/12\n' "$PASSED"

[[ "$PASSED" -eq 12 ]]

echo "ALL INTEGRATED PATH SAFETY TESTS PASSED"
