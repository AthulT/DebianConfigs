#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
export HOME="$TEST_ROOT/home"
CONFIG_HOME="$HOME/.config"
DATA_HOME="$HOME/.local/share"
STATE_DIR="$HOME/.local/state/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
REPO_DIR="$ROOT"
MANAGED_CONFIGS=(hypr waybar kitty rofi swaync swayosd themes)
DRY_RUN=0
PASSED=0

log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
pass() { PASSED=$((PASSED+1)); printf 'PASS: %s\n' "$*"; }
reject() { if ( "$@" ); then die "Unexpected success: $*"; fi; }

source "$ROOT/installer/backup.sh"
source "$ROOT/installer/rollback.sh"

mkdir -p "$CONFIG_HOME/hypr/nested" "$CONFIG_HOME/waybar" "$DATA_HOME/hyprlock" "$TEST_ROOT/variants"
printf 'one\n' > "$CONFIG_HOME/hypr/nested/config"
printf 'two\n' > "$CONFIG_HOME/waybar/config"
chmod 640 "$CONFIG_HOME/hypr/nested/config"
printf 'external\n' > "$TEST_ROOT/outside"
ln -s "$TEST_ROOT/outside" "$CONFIG_HOME/hypr/link"
ln -s "$TEST_ROOT/missing" "$DATA_HOME/hyprlock/avatar"

backup_create installation
FIRST="$CURRENT_BACKUP"
[[ "$(cat "$FIRST/format-version")" == 1 ]]
[[ "$(cat "$FIRST/created")" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{9}Z$ ]]
[[ "${FIRST##*/}" =~ ^[0-9]{8}T[0-9]{6}\.[0-9]{9}Z-[A-Za-z0-9]{8}$ ]]
rollback_validate "$FIRST"
pass "Versioned, timestamped and verified snapshot"

printf 'external changed\n' > "$TEST_ROOT/outside"
rollback_validate "$FIRST"
pass "Symlink targets recorded but external content never hashed"

variant() {
    VARIANT="$TEST_ROOT/variants/$1"
    cp -a -- "$FIRST" "$VARIANT"
}
variant bytes
printf 'corrupt\n' > "$VARIANT/items/0001/nested/config"
reject rollback_validate "$VARIANT"
pass "Nested regular file corruption rejected"
variant mode
chmod 600 "$VARIANT/items/0001/nested/config"
reject rollback_validate "$VARIANT"
pass "Permission changes rejected"
variant link
ln -sfn "$TEST_ROOT/elsewhere" "$VARIANT/items/0001/link"
reject rollback_validate "$VARIANT"
pass "Symlink target corruption rejected"
variant extra
touch "$VARIANT/items/0001/nested/unlisted"
reject rollback_validate "$VARIANT"
pass "Unexpected nested object rejected"
variant digest
printf 'invalid\n' > "$VARIANT/integrity.sha256"
reject rollback_validate "$VARIANT"
pass "Inventory checksum corruption rejected"
variant metadata
printf '2\n' > "$VARIANT/format-version"
reject rollback_validate "$VARIANT"
pass "Unsupported backup format rejected"
variant metadata-link
mv "$VARIANT/manifest.tsv" "$VARIANT/manifest.real"
ln -s manifest.real "$VARIANT/manifest.tsv"
reject rollback_validate "$VARIANT"
pass "Symlinked metadata rejected"

backup_create installation
SECOND="$CURRENT_BACKUP"
backup_create pre-rollback
rollback_find_latest
[[ "$ROLLBACK_SNAPSHOT" == "$SECOND" ]]
pass "Newest installation selected; pre-rollback snapshot ignored"

printf 'modified one\n' > "$CONFIG_HOME/hypr/nested/config"
printf 'modified two\n' > "$CONFIG_HOME/waybar/config"
reject rollback_restore "$TEST_ROOT/variants/bytes"
grep -qx 'modified one' "$CONFIG_HOME/hypr/nested/config"
grep -qx 'modified two' "$CONFIG_HOME/waybar/config"
pass "Corrupt snapshot cannot touch live configuration"

# Inject a second replacement failure inside the Python restore engine.
# No production test flags or unsafe environment hooks are added.
python3 - "$ROOT/installer/backup-integrity.py" "$FIRST" <<'PY'
import importlib.util
import os
from pathlib import Path
import sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("integrity", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
original = os.rename
calls = 0

def fail_second_install(source, target, *args, **kwargs):
    global calls
    if Path(source).name == "new":
        calls += 1
        if calls == 2:
            raise OSError("injected replacement failure")
    return original(source, target, *args, **kwargs)

os.rename = fail_second_install
try:
    mod.restore(Path(sys.argv[2]))
except OSError as exc:
    assert "injected replacement failure" in str(exc)
    assert calls == 2
else:
    raise AssertionError("restore was expected to fail")
PY
grep -qx 'modified one' "$CONFIG_HOME/hypr/nested/config"
grep -qx 'modified two' "$CONFIG_HOME/waybar/config"
[[ -z "$(find "$HOME" -type d -name '.restore-*' -print -quit)" ]]
pass "Failed replacement undoes earlier replacements and preserves current state"

rollback_apply "$FIRST"
grep -qx one "$CONFIG_HOME/hypr/nested/config"
grep -qx two "$CONFIG_HOME/waybar/config"
[[ "$(stat -c '%a' "$CONFIG_HOME/hypr/nested/config")" == 640 ]]
[[ -L "$DATA_HOME/hyprlock/avatar" && ! -e "$DATA_HOME/hyprlock/avatar" ]]
grep -qx 'external changed' "$TEST_ROOT/outside"
pass "Exact snapshot restores contents, permissions and dangling links"

mkfifo "$CONFIG_HOME/hypr/fifo"
reject backup_create installation
rm -- "$CONFIG_HOME/hypr/fifo"
rollback_find_latest
[[ "$ROLLBACK_SNAPSHOT" == "$SECOND" ]]
pass "Special objects rejected and incomplete snapshots never selected"

DRY_RUN=1
before=$(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 | wc -l)
backup_create installation
rollback_restore "$FIRST"
after=$(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 | wc -l)
[[ "$before" == "$after" ]]
pass "Dry-run creates no backup or restoration changes"

printf '\nBackup integrity tests passed: %d\n' "$PASSED"
