#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

REAL_REPO="$(realpath "$SCRIPT_DIR/../..")"

TEST_ROOT=$(mktemp -d)

trap 'rm -rf -- "$TEST_ROOT"' EXIT

HOME="$TEST_ROOT/home"

REPO_DIR="$TEST_ROOT/repository"

CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_DIR="$HOME/.local/state/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"

MANAGED_CONFIGS=(
    hypr waybar kitty rofi swaync swayosd themes
)

DRY_RUN=0

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

source "$REAL_REPO/installer/backup.sh"
source "$REAL_REPO/installer/rollback.sh"
source "$REAL_REPO/installer/deploy.sh"

printf '\n=== Prepare simulated repository ===\n'

for name in "${MANAGED_CONFIGS[@]}"; do
    mkdir -p "$REPO_DIR/configs/$name"

    printf 'repository %s\n' "$name" \
        > "$REPO_DIR/configs/$name/config"
done

mkdir -p \
    "$REPO_DIR/configs/hypr/scripts" \
    "$REPO_DIR/configs/kitty/Wallpapers"

printf '#!/bin/sh\nexit 0\n' \
    > "$REPO_DIR/configs/hypr/scripts/example.sh"

chmod 755 "$REPO_DIR/configs/hypr/scripts/example.sh"

printf 'repository wallpaper\n' \
    > "$REPO_DIR/configs/kitty/Wallpapers/dune.png"

mkdir -p \
    "$CONFIG_HOME/hypr" \
    "$CONFIG_HOME/kitty/Wallpapers" \
    "$CONFIG_HOME/i3" \
    "$CONFIG_HOME/sway"

printf 'original hyprland\n' \
    > "$CONFIG_HOME/hypr/config"

printf 'original kitty\n' \
    > "$CONFIG_HOME/kitty/config"

printf 'local wallpaper\n' \
    > "$CONFIG_HOME/kitty/Wallpapers/local.png"

printf 'untouched i3\n' > "$CONFIG_HOME/i3/config"
printf 'untouched sway\n' > "$CONFIG_HOME/sway/config"

printf '\n=== TEST 1: Dry-run ===\n'

DRY_RUN=1

deploy_configs

grep -qx 'original hyprland' "$CONFIG_HOME/hypr/config"

[[ ! -e "$CONFIG_HOME/waybar" ]]
[[ ! -e "$STATE_DIR" ]]

echo "PASS: Dry-run made no changes"

printf '\n=== TEST 2: Backup requirement ===\n'

DRY_RUN=0

if (deploy_configs); then
    die "Deployment permitted without backup."
fi

grep -qx 'original hyprland' "$CONFIG_HOME/hypr/config"

echo "PASS: Deployment without backup rejected"

printf '\n=== TEST 3: Backup and deployment ===\n'

backup_create installation

SNAPSHOT="$CURRENT_BACKUP"

deploy_configs

[[ "$DEPLOY_CHANGED" -eq 7 ]]
[[ "$DEPLOY_SKIPPED" -eq 0 ]]

for name in "${MANAGED_CONFIGS[@]}"; do
    grep -qx "repository $name" \
        "$CONFIG_HOME/$name/config"
done

echo "PASS: All seven configurations deployed"

printf '\n=== TEST 4: Executable permissions ===\n'

[[ -x "$CONFIG_HOME/hypr/scripts/example.sh" ]]

[[ "$(stat -c '%a' \
    "$CONFIG_HOME/hypr/scripts/example.sh")" == 755 ]]

echo "PASS: Executable permissions preserved"

printf '\n=== TEST 5: Wallpaper exclusion ===\n'

[[ ! -e "$CONFIG_HOME/kitty/Wallpapers/dune.png" ]]

grep -qx 'local wallpaper' \
    "$CONFIG_HOME/kitty/Wallpapers/local.png"

[[ -f "$REPO_DIR/configs/kitty/Wallpapers/dune.png" ]]

echo "PASS: Repository wallpapers excluded; local wallpaper preserved"

printf '\n=== TEST 6: Idempotency ===\n'

deploy_configs

[[ "$DEPLOY_CHANGED" -eq 0 ]]
[[ "$DEPLOY_SKIPPED" -eq 7 ]]

echo "PASS: Identical configurations skipped"

printf '\n=== TEST 7: Selective update ===\n'

printf 'updated waybar\n' \
    > "$REPO_DIR/configs/waybar/config"

deploy_configs

[[ "$DEPLOY_CHANGED" -eq 1 ]]
[[ "$DEPLOY_SKIPPED" -eq 6 ]]

grep -qx 'updated waybar' \
    "$CONFIG_HOME/waybar/config"

echo "PASS: Only changed configuration redeployed"

printf '\n=== TEST 8: Symlink destination protection ===\n'

mkdir -p "$HOME/external-config"

printf 'external data\n' \
    > "$HOME/external-config/config"

mv "$CONFIG_HOME/rofi" "$CONFIG_HOME/rofi.saved"

ln -s "$HOME/external-config" "$CONFIG_HOME/rofi"

if (deploy_configs); then
    die "Symlink destination was accepted."
fi

[[ -L "$CONFIG_HOME/rofi" ]]

grep -qx 'external data' \
    "$HOME/external-config/config"

rm -- "$CONFIG_HOME/rofi"

mv "$CONFIG_HOME/rofi.saved" "$CONFIG_HOME/rofi"

echo "PASS: Symlink destination rejected"

printf '\n=== TEST 9: Missing source protection ===\n'

mv "$REPO_DIR/configs/swaync" \
    "$REPO_DIR/configs/swaync.saved"

if (deploy_configs); then
    die "Missing source was accepted."
fi

mv "$REPO_DIR/configs/swaync.saved" \
    "$REPO_DIR/configs/swaync"

echo "PASS: Missing configuration source rejected"

printf '\n=== TEST 10: Rollback integration ===\n'

rollback_restore "$SNAPSHOT"

grep -qx 'original hyprland' \
    "$CONFIG_HOME/hypr/config"

grep -qx 'original kitty' \
    "$CONFIG_HOME/kitty/config"

grep -qx 'local wallpaper' \
    "$CONFIG_HOME/kitty/Wallpapers/local.png"

[[ ! -e "$CONFIG_HOME/waybar" ]]

echo "PASS: Original configuration restored"

printf '\n=== TEST 11: Unrelated configurations ===\n'

grep -qx 'untouched i3' "$CONFIG_HOME/i3/config"
grep -qx 'untouched sway' "$CONFIG_HOME/sway/config"

echo "PASS: Unrelated configurations untouched"

printf '\nALL DEPLOYMENT TESTS PASSED\n'
