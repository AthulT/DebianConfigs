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
source "$PROJECT_ROOT/installer/systemd-config.sh"

PASSED=0

pass()
{
    PASSED=$((PASSED + 1))
    printf 'PASS: %s\n' "$*"
}

expect_failure()
{
    if ( "$@" ); then
        die "Operation unexpectedly succeeded: $*"
    fi
}

SOURCE="$REPO_DIR/configs/systemd/user"
TARGET="$CONFIG_HOME/systemd/user"

SWAYNC_REL="swaync.service.d/90-hyprland-session.conf"
POLKIT_REL="hyprpolkitagent.service.d/90-hyprland-session.conf"

SWAYNC="$TARGET/$SWAYNC_REL"
POLKIT="$TARGET/$POLKIT_REL"

mkdir -p "$SOURCE" "$TARGET"

cp -a \
    "$PROJECT_ROOT/configs/systemd/user/." \
    "$SOURCE/"

mkdir -p \
    "$TARGET/swaync.service.d" \
    "$TARGET/unrelated.service.d" \
    "$CONFIG_HOME/i3"

printf '[Unit]\nDescription=Original user override\n' \
    > "$SWAYNC"

chmod 600 "$SWAYNC"

cp -a "$SWAYNC" "$SANDBOX/original-swaync.conf"

printf '[Service]\nRestart=no\n' \
    > "$TARGET/swaync.service.d/50-personal.conf"

printf '[Service]\nRestart=always\n' \
    > "$TARGET/unrelated.service.d/custom.conf"

printf 'Original i3 configuration\n' \
    > "$CONFIG_HOME/i3/config"

cp -a "$TARGET" "$SANDBOX/original-systemd"

# --------------------------------------------------
# Test 1: Dry-run
# --------------------------------------------------

printf '\n=== TEST 1: Dry-run ===\n'

DRY_RUN=1

systemd_config_deploy

[[ "$SYSTEMD_CONFIG_CHANGED" -eq 2 ]]
[[ "$SYSTEMD_CONFIG_SKIPPED" -eq 0 ]]

diff -qr "$SANDBOX/original-systemd" "$TARGET"

[[ "$(stat -c '%a' "$SWAYNC")" == 600 ]]
[[ ! -e "$POLKIT" ]]
[[ ! -e "$STATE_DIR" ]]

DRY_RUN=0

pass "Dry-run made no filesystem changes"

# --------------------------------------------------
# Test 2: Backup enforcement
# --------------------------------------------------

printf '\n=== TEST 2: Backup requirement ===\n'

expect_failure systemd_config_deploy

cmp "$SWAYNC" "$SANDBOX/original-swaync.conf"

[[ ! -e "$POLKIT" ]]

pass "Deployment without backup rejected"

# --------------------------------------------------
# Test 3: Initial deployment
# --------------------------------------------------

printf '\n=== TEST 3: Initial deployment ===\n'

backup_create installation

ORIGINAL_BACKUP="$CURRENT_BACKUP"

systemd_config_deploy

[[ "$SYSTEMD_CONFIG_CHANGED" -eq 2 ]]
[[ "$SYSTEMD_CONFIG_SKIPPED" -eq 0 ]]

cmp "$SOURCE/$SWAYNC_REL" "$SWAYNC"
cmp "$SOURCE/$POLKIT_REL" "$POLKIT"

pass "Both systemd drop-ins deployed"

# --------------------------------------------------
# Test 4: Permissions
# --------------------------------------------------

printf '\n=== TEST 4: File permissions ===\n'

[[ "$(stat -c '%a' "$SWAYNC")" == 644 ]]
[[ "$(stat -c '%a' "$POLKIT")" == 644 ]]

pass "Both drop-ins have permissions 644"

# --------------------------------------------------
# Test 5: Idempotency
# --------------------------------------------------

printf '\n=== TEST 5: Idempotency ===\n'

BEFORE=$(
    stat -c '%i %y %a' "$SWAYNC" "$POLKIT"
)

systemd_config_deploy

AFTER=$(
    stat -c '%i %y %a' "$SWAYNC" "$POLKIT"
)

[[ "$BEFORE" == "$AFTER" ]]
[[ "$SYSTEMD_CONFIG_CHANGED" -eq 0 ]]
[[ "$SYSTEMD_CONFIG_SKIPPED" -eq 2 ]]

pass "Identical drop-ins not replaced"

# --------------------------------------------------
# Test 6: Content correction
# --------------------------------------------------

printf '\n=== TEST 6: Content correction ===\n'

printf '# Modified configuration\n' >> "$SWAYNC"

POLKIT_BEFORE=$(stat -c '%i %y' "$POLKIT")

systemd_config_deploy

[[ "$SYSTEMD_CONFIG_CHANGED" -eq 1 ]]
[[ "$SYSTEMD_CONFIG_SKIPPED" -eq 1 ]]

cmp "$SOURCE/$SWAYNC_REL" "$SWAYNC"

[[ "$(stat -c '%i %y' "$POLKIT")" == "$POLKIT_BEFORE" ]]

pass "Only modified drop-in replaced"

# --------------------------------------------------
# Test 7: Permission correction
# --------------------------------------------------

printf '\n=== TEST 7: Permission correction ===\n'

chmod 600 "$POLKIT"

systemd_config_deploy

[[ "$SYSTEMD_CONFIG_CHANGED" -eq 1 ]]
[[ "$SYSTEMD_CONFIG_SKIPPED" -eq 1 ]]
[[ "$(stat -c '%a' "$POLKIT")" == 644 ]]

pass "Incorrect permissions corrected"

# --------------------------------------------------
# Test 8: Destination symlink
# --------------------------------------------------

printf '\n=== TEST 8: Destination symlink ===\n'

printf 'External protected file\n' \
    > "$SANDBOX/protected.conf"

rm -- "$POLKIT"

ln -s "$SANDBOX/protected.conf" "$POLKIT"

expect_failure systemd_config_deploy

[[ -L "$POLKIT" ]]

grep -qx 'External protected file' \
    "$SANDBOX/protected.conf"

rm -- "$POLKIT"

install -m 644 "$SOURCE/$POLKIT_REL" "$POLKIT"

pass "Destination symlink rejected"

# --------------------------------------------------
# Test 9: Parent directory symlink
# --------------------------------------------------

printf '\n=== TEST 9: Parent directory symlink ===\n'

mv "$TARGET/hyprpolkitagent.service.d" \
    "$SANDBOX/external-directory"

ln -s "$SANDBOX/external-directory" \
    "$TARGET/hyprpolkitagent.service.d"

expect_failure systemd_config_deploy

cmp \
    "$SOURCE/$POLKIT_REL" \
    "$SANDBOX/external-directory/90-hyprland-session.conf"

rm -- "$TARGET/hyprpolkitagent.service.d"

mv "$SANDBOX/external-directory" \
    "$TARGET/hyprpolkitagent.service.d"

pass "Symlinked parent directory rejected"

# --------------------------------------------------
# Test 10: Missing source
# --------------------------------------------------

printf '\n=== TEST 10: Missing repository source ===\n'

mv "$SOURCE/$POLKIT_REL" \
    "$SANDBOX/temporary-source.conf"

expect_failure systemd_config_deploy

mv "$SANDBOX/temporary-source.conf" \
    "$SOURCE/$POLKIT_REL"

pass "Missing repository source rejected"

# --------------------------------------------------
# Test 11: Rollback
# --------------------------------------------------

printf '\n=== TEST 11: Rollback ===\n'

rollback_restore "$ORIGINAL_BACKUP"

cmp "$SWAYNC" "$SANDBOX/original-swaync.conf"

[[ "$(stat -c '%a' "$SWAYNC")" == 600 ]]

[[ ! -e "$POLKIT" && ! -L "$POLKIT" ]]

pass "Original content, permissions and absence restored"

# --------------------------------------------------
# Test 12: Unrelated configurations
# --------------------------------------------------

printf '\n=== TEST 12: Unrelated configurations ===\n'

cmp \
    "$SANDBOX/original-systemd/swaync.service.d/50-personal.conf" \
    "$TARGET/swaync.service.d/50-personal.conf"

cmp \
    "$SANDBOX/original-systemd/unrelated.service.d/custom.conf" \
    "$TARGET/unrelated.service.d/custom.conf"

grep -qx 'Original i3 configuration' \
    "$CONFIG_HOME/i3/config"

grep -qx 'External protected file' \
    "$SANDBOX/protected.conf"

pass "Unrelated configurations preserved"

printf '\n=== Systemd deployment test summary ===\n'
printf 'Passed: %s/12\n' "$PASSED"

[[ "$PASSED" -eq 12 ]]

echo "ALL SYSTEMD DEPLOYMENT TESTS PASSED"
