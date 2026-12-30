#!/usr/bin/env bash
# Real snapshot creation/verification/deletion, isolated home. GitHub and
# Stow verification gates are simulated; no network or user files touched.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST=$(mktemp -d)
trap 'rm -rf -- "$TEST"' EXIT
export HOME="$TEST/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
REPO_DIR="$TEST/repository"
CONFIG_HOME="$XDG_CONFIG_HOME"
DATA_HOME="$XDG_DATA_HOME"
STATE_DIR="$XDG_STATE_HOME/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
MANAGED_CONFIGS=(hypr waybar kitty rofi swaync swayosd themes)
DRY_RUN=0
log(){ printf '[INFO] %s\n' "$*"; }
die(){ printf '[ERROR] %s\n' "$*" >&2; exit 1; }
source "$ROOT/installer/backup.sh"
source "$ROOT/installer/rollback.sh"

mkdir -p "$REPO_DIR/installer" "$CONFIG_HOME/hypr-local" "$HOME/.config-backups/manual" "$TEST/bin"
printf 'scale=1\n' > "$CONFIG_HOME/hypr-local/hardware.conf"
printf 'manual local history\n' > "$HOME/.config-backups/manual/old.conf"
touch "$HOME/.config-backups/do-not-delete"
ln -s "$HOME/.config-backups/manual" "$HOME/.config-backups/link"
cp -a "$ROOT/installer/"{backup.sh,rollback.sh,path-safety.sh,backup-integrity.py,prune-backups.sh} "$REPO_DIR/installer/"
cat > "$REPO_DIR/installer/stow-migrate.sh" <<'STOW'
#!/bin/bash
[[ "$1" == --verify ]]
STOW
cat > "$TEST/bin/git" <<'GIT'
#!/usr/bin/env bash
case "$*" in
    *"branch --show-current") echo main ;;
    *"status --porcelain"*) [[ "${DIRTY:-0}" == 0 ]] || echo ' M README.md' ;;
    *"remote get-url origin") echo https://github.com/AthulT/DebianConfigs.git ;;
    *"ls-remote --exit-code origin refs/heads/main") printf '%s\trefs/heads/main\n' "${REMOTE_HEAD:-1111111111111111111111111111111111111111}" ;;
    *"rev-parse HEAD") echo 1111111111111111111111111111111111111111 ;;
    *) exit 99 ;;
esac
GIT
chmod 755 "$TEST/bin/git"
export PATH="$TEST/bin:$PATH"

backup_create installation
FIRST="$CURRENT_BACKUP"
backup_create installation
SECOND="$CURRENT_BACKUP"
printf 'scale=2\n' > "$CONFIG_HOME/hypr-local/hardware.conf"
backup_create installation
THIRD="$CURRENT_BACKUP"
backup_create pre-rollback
PRE="$CURRENT_BACKUP"
mkdir "$BACKUP_DIR/legacy"
printf 'legacy\n' > "$BACKUP_DIR/legacy/file"
ln -s "$THIRD" "$BACKUP_DIR/unsafe-link"

TOOL="$REPO_DIR/installer/prune-backups.sh"
bash "$TOOL" --dry-run > "$TEST/preview"
grep -q 'Verified duplicate snapshots: 1' "$TEST/preview"
grep -q 'Distinct/manual folders available for explicit review: 2' "$TEST/preview"
[[ -d "$FIRST" && -d "$SECOND" && -d "$THIRD" && -d "$PRE" ]]
echo "PASS: Read-only preview differentiates duplicates, distinct and unverified backups"

if bash "$TOOL" --apply </dev/null >/dev/null 2>&1; then die "Noninteractive deletion accepted"; fi
[[ -d "$FIRST" ]]
echo "PASS: Noninteractive deletion refused"

# script provides a private PTY; user confirmation is simulated by test input.
run_interactive() {
    local input="$1"
    shift
    printf '%s\n' "$input" | script -qefc "bash '$TOOL' $*" /dev/null
}
if DIRTY=1 run_interactive DELETE --apply > "$TEST/dirty" 2>&1; then die "Dirty repository accepted"; fi
if REMOTE_HEAD=2222222222222222222222222222222222222222 run_interactive DELETE --apply > "$TEST/remote" 2>&1; then die "Unpushed revision accepted"; fi
[[ -d "$FIRST" ]]
echo "PASS: Dirty/unpushed repositories rejected"

run_interactive CANCEL --apply > "$TEST/cancel"
[[ -d "$FIRST" ]]
echo "PASS: Cancellation leaves all snapshots intact"

run_interactive DELETE --apply > "$TEST/applied"
[[ ! -e "$FIRST" && -d "$SECOND" && -d "$THIRD" && -d "$PRE" ]]
rollback_validate "$SECOND"
rollback_validate "$THIRD"
rollback_validate "$PRE"
echo "PASS: Exact duplicate removed; distinct and newest recovery points verified"

# After the duplicate is gone, optional choices are SECOND and manual.
run_interactive $'2\nDELETE' --apply --review > "$TEST/manual"
[[ ! -e "$HOME/.config-backups/manual" && -L "$HOME/.config-backups/link" ]]
[[ -d "$SECOND" && -d "$THIRD" && -d "$PRE" && -d "$BACKUP_DIR/legacy" && -L "$BACKUP_DIR/unsafe-link" ]]
[[ -f "$HOME/.config-backups/do-not-delete" ]]
grep -qx 'scale=2' "$CONFIG_HOME/hypr-local/hardware.conf"
echo "PASS: Only explicitly selected manual directory deleted; live settings and unknown files preserved"

echo "ALL BACKUP CLEANUP TESTS PASSED (6/6)"
