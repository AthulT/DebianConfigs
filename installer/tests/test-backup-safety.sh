#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

REPO_DIR="$(realpath "$SCRIPT_DIR/../..")"

TEST_ROOT=$(mktemp -d)

trap 'rm -rf -- "$TEST_ROOT"' EXIT

# All managed filesystem operations are confined to the sandbox.
HOME="$TEST_ROOT/home"

CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_DIR="$HOME/.local/state/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"

MANAGED_CONFIGS=(
    hypr waybar kitty rofi swaync swayosd themes
)

DRY_RUN=0

PASSED=0
FAILED=0

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

source "$REPO_DIR/installer/backup.sh"
source "$REPO_DIR/installer/rollback.sh"

pass()
{
    PASSED=$((PASSED + 1))
    printf 'PASS: %s\n\n' "$1"
}

fail()
{
    FAILED=$((FAILED + 1))
    printf 'FAIL: %s\n\n' "$1" >&2
}

expect_rejection()
{
    local description="$1"
    shift

    if ( "$@" ); then
        fail "$description"
    else
        local status=$?

        if [[ "$status" -eq 1 ]]; then
            pass "$description"
        else
            fail "$description (unexpected status: $status)"
        fi
    fi
}

expect_success()
{
    local description="$1"
    shift

    if ( "$@" ); then
        pass "$description"
    else
        fail "$description"
    fi
}

make_variant()
{
    local name="$1"

    VARIANT="$TEST_ROOT/variants/$name"

    cp -a -- "$SNAPSHOT" "$VARIANT"
}

mkdir -p \
    "$CONFIG_HOME/hypr" \
    "$CONFIG_HOME/i3" \
    "$CONFIG_HOME/sway" \
    "$TEST_ROOT/variants"

printf 'original hyprland\n' \
    > "$CONFIG_HOME/hypr/hyprland.lua"

printf 'untouched i3\n' \
    > "$CONFIG_HOME/i3/config"

printf 'untouched sway\n' \
    > "$CONFIG_HOME/sway/config"

printf '\n=== TEST 1: Missing backups ===\n'

expect_rejection \
    "Rollback rejected without backups" \
    rollback_find_latest

printf '\n=== TEST 2: Incomplete snapshot ===\n'

mkdir -p "$BACKUP_DIR/incomplete"

printf 'installation\n' \
    > "$BACKUP_DIR/incomplete/type"

printf '2099-01-01T00:00:00Z\n' \
    > "$BACKUP_DIR/incomplete/created"

touch "$BACKUP_DIR/incomplete/manifest.tsv"

expect_rejection \
    "Incomplete snapshot ignored" \
    rollback_find_latest

printf '\n=== Create valid reference snapshot ===\n'

backup_create installation

SNAPSHOT="$CURRENT_BACKUP"

rollback_validate "$SNAPSHOT"

printf '\n=== TEST 3: Invalid backup type ===\n'

expect_rejection \
    "Invalid backup type rejected" \
    backup_create invalid-type

printf '\n=== TEST 4: Duplicate managed paths ===\n'

duplicate_paths()
{
    backup_build_paths

    MANAGED_PATHS+=("$CONFIG_HOME/hypr")

    backup_validate_paths
}

expect_rejection \
    "Duplicate managed paths rejected" \
    duplicate_paths

printf '\n=== TEST 5: Repository overlap ===\n'

repository_overlap()
{
    MANAGED_PATHS=("$REPO_DIR/configs/hypr")

    backup_validate_paths
}

expect_rejection \
    "Repository overlap rejected" \
    repository_overlap

printf '\n=== TEST 6: Installer state overlap ===\n'

state_overlap()
{
    MANAGED_PATHS=("$STATE_DIR")

    backup_validate_paths
}

expect_rejection \
    "Installer state overlap rejected" \
    state_overlap

printf '\n=== TEST 7: Unexpected destination ===\n'

make_variant unexpected-destination

sed -i \
    "1s|[^[:space:]]*$|$CONFIG_HOME/i3|" \
    "$VARIANT/manifest.tsv"

expect_rejection \
    "Unmanaged rollback destination rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 8: Duplicate destination ===\n'

make_variant duplicate-destination

sed -i \
    "2s|[^[:space:]]*$|$CONFIG_HOME/hypr|" \
    "$VARIANT/manifest.tsv"

expect_rejection \
    "Duplicate rollback destination rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 9: Duplicate item identifier ===\n'

make_variant duplicate-item

sed -i '2s/^0002/0001/' \
    "$VARIANT/manifest.tsv"

expect_rejection \
    "Duplicate item identifier rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 10: Missing backup object ===\n'

make_variant missing-object

rm -rf -- "$VARIANT/items/0001"

expect_rejection \
    "Missing backup object rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 11: Invalid manifest state ===\n'

make_variant invalid-state

sed -i '1s/present/invalid/' \
    "$VARIANT/manifest.tsv"

expect_rejection \
    "Invalid manifest state rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 12: Truncated manifest ===\n'

make_variant truncated-manifest

sed -i '$d' "$VARIANT/manifest.tsv"

expect_rejection \
    "Truncated manifest rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 13: Item path traversal ===\n'

make_variant path-traversal

sed -i '1s@^0001@../../outside@' \
    "$VARIANT/manifest.tsv"

expect_rejection \
    "Path traversal identifier rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 14: Symlinked items directory ===\n'

make_variant symlinked-items

mv -- "$VARIANT/items" "$VARIANT/real-items"

ln -s real-items "$VARIANT/items"

expect_rejection \
    "Symlinked items directory rejected" \
    rollback_validate "$VARIANT"

printf '\n=== TEST 15: Valid snapshot remains usable ===\n'

expect_success \
    "Original snapshot still validates" \
    rollback_validate "$SNAPSHOT"

printf '\n=== Verify unrelated configurations ===\n'

grep -qx 'untouched i3' "$CONFIG_HOME/i3/config"
grep -qx 'untouched sway' "$CONFIG_HOME/sway/config"
grep -qx 'original hyprland' "$CONFIG_HOME/hypr/hyprland.lua"

echo "PASS: Original sandbox configurations untouched"

printf '\n=== Backup safety test summary ===\n'

printf 'Passed: %d\n' "$PASSED"
printf 'Failed: %d\n' "$FAILED"
printf 'Total:  %d\n' "$((PASSED + FAILED))"

if (( FAILED > 0 )); then
    echo "BACKUP SAFETY TESTS FAILED"
    exit 1
fi

echo "ALL BACKUP SAFETY TESTS PASSED"
