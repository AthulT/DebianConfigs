#!/usr/bin/env bash
# Real GNU Stow tests, scoped entirely to a disposable home and repository.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
export HOME="$TEST_ROOT/home"
REPO_DIR="$TEST_ROOT/repository"
CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_DIR="$HOME/.local/state/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
MANAGED_CONFIGS=(hypr waybar kitty rofi swaync swayosd themes)
DRY_RUN=1
PASSED=0

log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
pass() { PASSED=$((PASSED+1)); printf 'PASS: %s\n' "$*"; }
expect_failure() {
    if ( "$@" ); then die "Unexpected success: $*"; fi
}

source "$ROOT/installer/backup.sh"
source "$ROOT/installer/rollback.sh"
source "$ROOT/installer/stow-layout.sh"
source "$ROOT/installer/deploy.sh"
command -v stow >/dev/null || die "GNU Stow is required for these tests."

for name in "${MANAGED_CONFIGS[@]}"; do
    mkdir -p "$REPO_DIR/configs/$name"
    printf 'canonical %s\n' "$name" > "$REPO_DIR/configs/$name/config"
done
printf 'canonical kitty\n' > "$REPO_DIR/configs/kitty/kitty.conf"
printf 'old theme\n' > "$REPO_DIR/configs/kitty/old theme.conf"
mkdir -p "$REPO_DIR/configs/kitty/Wallpapers"
printf 'repository asset\n' > "$REPO_DIR/configs/kitty/Wallpapers/debian_dune.png"
for rel in "${STOW_DROPINS[@]}"; do
    mkdir -p "$(dirname "$REPO_DIR/configs/$rel")"
    printf '[Unit]\n' > "$REPO_DIR/configs/$rel"
done
mkdir -p "$CONFIG_HOME/hypr" "$CONFIG_HOME/kitty/Wallpapers" \
    "$CONFIG_HOME/i3" "$CONFIG_HOME/sway" "$CONFIG_HOME/systemd/user/swaync.service.d"
printf 'original hypr\n' > "$CONFIG_HOME/hypr/config"
printf 'original kitty\n' > "$CONFIG_HOME/kitty/kitty.conf"
printf 'personal wallpaper\n' > "$CONFIG_HOME/kitty/Wallpapers/local.png"
printf 'personal kitty\n' > "$CONFIG_HOME/kitty/local-only.conf"
printf 'keep i3\n' > "$CONFIG_HOME/i3/config"
printf 'keep sway\n' > "$CONFIG_HOME/sway/config"
printf 'personal service\n' > "$CONFIG_HOME/systemd/user/swaync.service.d/50-personal.conf"
cp -a "$CONFIG_HOME" "$TEST_ROOT/before"

deploy_configs
[[ ! -e "$STATE_DIR" && ! -e "$STOW_DIR" ]]
diff -qr --no-dereference "$TEST_ROOT/before" "$CONFIG_HOME"
pass "Dry-run leaves target, repository projection and state unchanged"

DRY_RUN=0
expect_failure deploy_configs
backup_create installation
SNAPSHOT="$CURRENT_BACKUP"
deploy_configs
stow_verify_target "$CONFIG_HOME"
deploy_finish
pass "Backed-up copied configurations migrated and missing configurations linked"

[[ -x "$CONFIG_HOME/hypr" && -L "$CONFIG_HOME/hypr" ]]
[[ ! -L "$CONFIG_HOME/kitty" && ! -L "$CONFIG_HOME/systemd/user" ]]
[[ ! -e "$CONFIG_HOME/kitty/Wallpapers/debian_dune.png" ]]
grep -qx 'personal wallpaper' "$CONFIG_HOME/kitty/Wallpapers/local.png"
grep -qx 'personal kitty' "$CONFIG_HOME/kitty/local-only.conf"
grep -qx 'personal service' "$CONFIG_HOME/systemd/user/swaync.service.d/50-personal.conf"
grep -qx 'keep i3' "$CONFIG_HOME/i3/config"
grep -qx 'keep sway' "$CONFIG_HOME/sway/config"
pass "Kitty local files, wallpaper assets, i3, Sway and unrelated systemd files preserved"

before=$(stat -c '%i %Y' "$CONFIG_HOME/hypr" "$CONFIG_HOME/kitty/kitty.conf")
backup_create installation
deploy_configs
deploy_finish
[[ "$DEPLOY_CHANGED" == 0 ]]
[[ "$before" == "$(stat -c '%i %Y' "$CONFIG_HOME/hypr" "$CONFIG_HOME/kitty/kitty.conf")" ]]
pass "Repeated deployment keeps existing links intact"

printf 'edited canonical\n' > "$REPO_DIR/configs/hypr/config"
grep -qx 'edited canonical' "$CONFIG_HOME/hypr/config"
pass "Repository edits are immediately visible through live links"

rm "$REPO_DIR/configs/kitty/old theme.conf"
printf 'new theme\n' > "$REPO_DIR/configs/kitty/new theme.conf"
backup_create installation
deploy_configs
stow_verify_target "$CONFIG_HOME"
[[ ! -L "$CONFIG_HOME/kitty/old theme.conf" && ! -L "$STOW_PACKAGE/kitty/old theme.conf" ]]
grep -qx 'new theme' "$CONFIG_HOME/kitty/new theme.conf"
deploy_finish
pass "New Kitty entry linked and obsolete owned link removed"

# Reset transaction globals after standalone deployment cleanup (main runs
# once per process; tests intentionally invoke it several times).
DEPLOY_LAYOUT_OLD=""
DEPLOY_LAYOUT_STAGE=""
DEPLOY_STAGE=""
DEPLOY_RC=""
mkdir -p "$TEST_ROOT/external"
printf 'protected\n' > "$TEST_ROOT/external/config"
unlink "$CONFIG_HOME/rofi"
ln -s "$TEST_ROOT/external" "$CONFIG_HOME/rofi"
expect_failure deploy_configs
grep -qx 'protected' "$TEST_ROOT/external/config"
unlink "$CONFIG_HOME/rofi"
ln -s "$(realpath -ms --relative-to="$CONFIG_HOME" "$STOW_PACKAGE/rofi")" "$CONFIG_HOME/rofi"
rel="${STOW_DROPINS[0]}"
unlink "$CONFIG_HOME/$rel"
ln -s "$TEST_ROOT/external/config" "$CONFIG_HOME/$rel"
expect_failure deploy_configs
grep -qx 'protected' "$TEST_ROOT/external/config"
unlink "$CONFIG_HOME/$rel"
ln -s "$(realpath -ms --relative-to="$(dirname "$CONFIG_HOME/$rel")" "$STOW_PACKAGE/$rel")" "$CONFIG_HOME/$rel"
pass "Foreign managed symlink is refused without modifying its referent"

ln -s "$TEST_ROOT/external" "$STOW_PACKAGE/unrelated"
expect_failure deploy_configs
unlink "$STOW_PACKAGE/unrelated"
pass "Unexpected projection content rejected"

backup_create installation
LINKED_SNAPSHOT="$CURRENT_BACKUP"
unlink "$CONFIG_HOME/hypr"
mkdir "$CONFIG_HOME/hypr"
printf 'temporary\n' > "$CONFIG_HOME/hypr/config"
rollback_apply "$LINKED_SNAPSHOT"
stow_verify_target "$CONFIG_HOME"
grep -qx 'edited canonical' "$REPO_DIR/configs/hypr/config"
pass "Rollback restores a Stow link without altering canonical Git files"

rollback_apply "$SNAPSHOT"
[[ ! -L "$CONFIG_HOME/hypr" && ! -e "$CONFIG_HOME/waybar" ]]
grep -qx 'original hypr' "$CONFIG_HOME/hypr/config"
grep -qx 'original kitty' "$CONFIG_HOME/kitty/kitty.conf"
grep -qx 'personal wallpaper' "$CONFIG_HOME/kitty/Wallpapers/local.png"
grep -qx 'edited canonical' "$REPO_DIR/configs/hypr/config"
pass "Rollback restores original copies and absence without reverting the repository"

printf 'ALL STOW DEPLOYMENT TESTS PASSED (%d/10)\n' "$PASSED"
[[ "$PASSED" == 10 ]]
