#!/usr/bin/env bash
# End-to-end test of the actual orchestration in a private sandbox.
# No system package, Git remote, notification or service mutations are performed.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
PASSED=0

pass() { PASSED=$((PASSED+1)); printf 'PASS: %s\n' "$*"; }
die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

FIXTURE="$TEST_ROOT/fixture"
REPO="$TEST_ROOT/repository"
MOCK="$TEST_ROOT/bin"
LIVE="$TEST_ROOT/home"
CONFIG="$LIVE/.config"
DATA="$LIVE/.local/share"
STATE="$LIVE/.local/state/debianconfigs"
mkdir -p "$MOCK" "$LIVE" "$FIXTURE" "$TEST_ROOT/hardware" "$TEST_ROOT/accounts"

cp -a "$ROOT/install.sh" "$ROOT/installer" "$FIXTURE/"
mkdir -p "$FIXTURE/stow"
cp "$ROOT/stow/.gitignore" "$FIXTURE/stow/"
for name in hypr waybar kitty rofi swaync swayosd themes; do
    mkdir -p "$FIXTURE/configs/$name"
    printf 'fixture %s\n' "$name" > "$FIXTURE/configs/$name/config"
done
mkdir -p "$FIXTURE/configs/hypr/scripts" "$FIXTURE/fonts" \
    "$FIXTURE/configs/kitty/Wallpapers" "$FIXTURE/Picutres/Wallpapers"

cp -a "$ROOT/configs/themes/catalog" "$FIXTURE/configs/themes/"
cp -a "$ROOT/configs/hypr/scripts/debian-theme" "$FIXTURE/configs/hypr/scripts/"

cp -a "$ROOT/configs/hypr/scripts/config-centre.py" \
    "$ROOT/configs/hypr/scripts/check-hyprland.lua" \
    "$ROOT/configs/hypr/scripts/check-rasi.py" "$FIXTURE/configs/hypr/scripts/"
mkdir -p "$FIXTURE/configs/rofi/themes"
cp -a "$ROOT/configs/rofi/themes/config-centre.rasi" "$FIXTURE/configs/rofi/themes/"

printf 'return {}\n' > "$FIXTURE/configs/hypr/hyprland.lua"
cp "$FIXTURE/configs/hypr/hyprland.lua" "$FIXTURE/configs/hypr/hyprland.consolidated.lua"
printf '#!/bin/sh\nexit 0\n' > "$FIXTURE/configs/hypr/scripts/example.sh"
chmod 755 "$FIXTURE/configs/hypr/scripts/example.sh"
printf '%s\n' '{"url":"https://example.com", /* comment */ "modules": ["clock",],}' > "$FIXTURE/configs/waybar/config.jsonc"
printf '* { color: white; }\n' > "$FIXTURE/configs/waybar/style.css"
printf '{}\n' > "$FIXTURE/configs/swaync/config.json"
printf '* { color: white; }\n' > "$FIXTURE/configs/swaync/style.css"
printf 'background_image ~/Pictures/Wallpapers/debian_dune.png\nbackground_opacity 0.75\n' > "$FIXTURE/configs/kitty/kitty.conf"
for unit in swaync hyprpolkitagent; do
    mkdir -p "$FIXTURE/configs/systemd/user/$unit.service.d"
    printf '[Unit]\nConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland\nConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE\n' \
        > "$FIXTURE/configs/systemd/user/$unit.service.d/90-hyprland-session.conf"
done
# Both private and conventional Git checkout permissions must be accepted.
chmod 600 "$FIXTURE/configs/systemd/user/swaync.service.d/90-hyprland-session.conf"
chmod 644 "$FIXTURE/configs/systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf"
# Use a host-installed font as the artificial fixture. The separate asset suite
# still verifies the actual 41 repository fonts on the target machine.
font=$(fc-match -f '%{file}' sans-serif)
[[ -r "$font" ]] || die "No readable system font for test fixture"
cp -- "$font" "$FIXTURE/fonts/fixture.ttf"

python3 - "$FIXTURE" <<'PY'
import base64
from pathlib import Path
import sys
p = Path(sys.argv[1])
(p / "configs/kitty/Wallpapers/debian_dune.png").write_bytes(base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGM0NHJhYGBgYmBgYGBgAAAH6wCr3kmRDAAAAABJRU5ErkJggg=="))
(p / "Picutres/Wallpapers/dune.jpg").write_bytes(base64.b64decode(
    "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDzOiiiugk//9k="))
PY
# Scope the package simulation to two artificial manifest entries.
printf 'bash\nstow\n' > "$FIXTURE/installer/packages.txt"
# The test machine may be a different Debian release.
# Override only the fixture OS check, never the deployed installer.
printf '\npreflight_os() { log "Sandbox OS check"; }\n' >> "$FIXTURE/installer/preflight.sh"
# System provisioning uses its own mock-root regression suite. Record the
# orchestration invocation here instead of modifying the host /etc.
cat >> "$FIXTURE/installer/power-policy.sh" <<'MOCK_POWER'
power_policy_install() {
    if [[ "$MODE" == full || "$MODE" == update ]] && (( ! DRY_RUN )); then
        printf 'power-policy %s\n' "$MODE" >> "$MOCK_LOG"
    fi
}
MOCK_POWER


REAL_GIT="$(command -v git)"
REAL_JQ="$(command -v jq)"
export REAL_GIT REAL_JQ
"$REAL_GIT" -C "$FIXTURE" init -q -b main
"$REAL_GIT" -C "$FIXTURE" add .
"$REAL_GIT" -C "$FIXTURE" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm fixture
"$REAL_GIT" -C "$FIXTURE" remote add origin https://github.com/AthulT/DebianConfigs.git

cat > "$MOCK/git" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [[ "$1" == clone ]]; then
    printf 'clone\n' >> "$MOCK_LOG"
    cp -a -- "$FIXTURE" "${@: -1}"
elif [[ "$*" == *" pull "* ]]; then
    printf 'pull\n' >> "$MOCK_LOG"
else
    exec "$REAL_GIT" "$@"
fi
MOCK
cat > "$MOCK/dpkg-query" <<'MOCK'
#!/bin/sh
if [ "$3" = stow ] && [ ! -e "$PACKAGE_FLAG" ]; then exit 1; fi
# Last argument is the package, regardless of dpkg-query flags.
for arg do package=$arg; done
if [ "$package" = stow ] && [ ! -e "$PACKAGE_FLAG" ]; then exit 1; fi
printf 'ii '
MOCK
cat > "$MOCK/apt-cache" <<'MOCK'
#!/bin/sh
printf 'Candidate: 1.0\n'
MOCK
cat > "$MOCK/apt-get" <<'MOCK'
#!/bin/sh
printf 'apt-get %s\n' "$*" >> "$MOCK_LOG"
case "$*" in *--simulate*) exit 0;; esac
case "$*" in *install*) touch "$PACKAGE_FLAG";; esac
MOCK
cat > "$MOCK/sudo" <<'MOCK'
#!/bin/sh
case "$1" in apt-get|systemctl) exec "$@";; *) exit 99;; esac
MOCK
cat > "$MOCK/systemctl" <<'MOCK'
#!/bin/sh
case "$*" in
    *show-environment*) exit 0;;
    *LoadState*) printf 'loaded\n';;
    *is-enabled*) printf 'enabled\n';;
    *is-active*pulseaudio.service*|*is-active*systemd-networkd.service*) exit 1;;
    *is-active*) exit 0;;
    *daemon-reload*)
        printf 'daemon-reload\n' >> "$MOCK_LOG"
        [ "${FAIL_RELOAD:-0}" != 1 ];;
    *" enable "*|*" start "*) printf 'systemctl mutation %s\n' "$*" >> "$MOCK_LOG";;
    *) exit 99;;
esac
MOCK
cat > "$MOCK/jq" <<'MOCK'
#!/bin/sh
case "$*" in
    *"/home/.config/swaync/config.json"*)
        if [ "${FAIL_VALIDATION:-0}" = 1 ]; then exit 42; fi;;
esac
exec "$REAL_JQ" "$@"
MOCK
chmod 755 "$MOCK"/*
if ! command -v luac5.4 >/dev/null 2>&1; then
    # In a host without Lua, record invocations rather than claim real parsing.
    # On a configured Debian target the actual luac5.4 is always used.
    printf '#!/bin/sh\n[ "$1" = -p ] && [ -f "$2" ]\n' > "$MOCK/luac5.4"
    chmod 755 "$MOCK/luac5.4"
    echo "NOTE: luac5.4 unavailable; fixture test uses invocation stub."
fi

cat > "$TEST_ROOT/run.sh" <<'RUN'
#!/usr/bin/env bash
source "$INSTALLER_ENTRY"
bootstrap_os() { log "Sandbox bootstrap OS check"; }
main "$@"
RUN
cat > "$TEST_ROOT/fonts.conf" <<CONF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
    <dir>$DATA/fonts/DebianConfigs</dir>
    <cachedir>$LIVE/.cache/fontconfig</cachedir>
</fontconfig>
CONF

export INSTALLER_ENTRY="$ROOT/install.sh" FIXTURE
export MOCK_LOG="$TEST_ROOT/mock.log" PACKAGE_FLAG="$TEST_ROOT/package-installed"
: > "$MOCK_LOG"

invoke() {
    env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY -u DISPLAY \
        PATH="$MOCK:$PATH" HOME="$LIVE" XDG_CONFIG_HOME="$CONFIG" \
        XDG_DATA_HOME="$DATA" XDG_STATE_HOME="$LIVE/.local/state" \
        XDG_CACHE_HOME="$LIVE/.cache" DEBIANCONFIGS_REPO_DIR="$REPO" \
        FONTCONFIG_FILE="$TEST_ROOT/fonts.conf" HW_SYS_ROOT="$TEST_ROOT/hardware" \
        ASSET_ACCOUNTS_DIR="$TEST_ROOT/accounts" \
        bash "$TEST_ROOT/run.sh" "$@"
}
check_log() {
    if ! invoke "$@" > "$TEST_ROOT/run.log" 2>&1; then
        cat "$TEST_ROOT/run.log"; die "Installer command failed: $*"
    fi
}
expect_failure() {
    if invoke "$@" > "$TEST_ROOT/run.log" 2>&1; then
        cat "$TEST_ROOT/run.log"; die "Unexpected installer success: $*"
    fi
}

check_log --dry-run
[[ ! -e "$REPO" && ! -e "$STATE" && ! -e "$CONFIG" && ! -s "$MOCK_LOG" ]]
pass "Standalone dry-run makes no changes or remote calls"

check_log --packages-only --yes
[[ -d "$REPO/.git" && -e "$PACKAGE_FLAG" && ! -e "$CONFIG" ]]
grep -qx clone "$MOCK_LOG"
grep -q 'apt-get .*install stow' "$MOCK_LOG"
pass "Standalone bootstrap and packages-only mode work with simulated APT/Git"

mkdir -p "$CONFIG/i3" "$CONFIG/sway"
printf 'keep i3\n' > "$CONFIG/i3/config"
printf 'keep sway\n' > "$CONFIG/sway/config"

# Existing-repository dry-run must not create backup snapshots or change config.
before=$(find "$STATE/backups" -mindepth 1 -maxdepth 1 | wc -l)
check_log --configs-only --dry-run
after=$(find "$STATE/backups" -mindepth 1 -maxdepth 1 | wc -l)
[[ "$before" == "$after" && ! -e "$CONFIG/hypr" && ! -e "$REPO/stow/desktop" ]]
pass "Existing-repository dry-run performs real validation without deployment"

dropin="$REPO/configs/systemd/user/swaync.service.d/90-hyprland-session.conf"
chmod 666 "$dropin"
expect_failure --configs-only --dry-run
grep -q 'Unsafe systemd drop-in permissions (666)' "$TEST_ROOT/run.log"
chmod 600 "$dropin"
pass "Unsafe writable drop-ins rejected before deployment"

check_log --yes
[[ -L "$CONFIG/hypr" && -L "$CONFIG/kitty/kitty.conf" ]]
[[ "$(realpath "$CONFIG/hypr")" == "$REPO/configs/hypr" ]]
cmp "$REPO/configs/kitty/kitty.conf" "$CONFIG/kitty/kitty.conf"
[[ -z "$("$REAL_GIT" -C "$REPO" status --porcelain)" ]]
cmp "$REPO/configs/kitty/Wallpapers/debian_dune.png" "$LIVE/Pictures/Wallpapers/debian_dune.png"
[[ -f "$DATA/fonts/DebianConfigs/fixture.ttf" && -f "$CONFIG/hypr-local/hardware.conf" ]]
grep -q 'All installed configuration, font, wallpaper and systemd file checks passed' "$TEST_ROOT/run.log"
grep -q daemon-reload "$MOCK_LOG"
grep -qx "power-policy full" "$MOCK_LOG"
[[ "$(stat -Lc '%a' "$CONFIG/systemd/user/swaync.service.d/90-hyprland-session.conf")" == 600 ]]
[[ "$(stat -Lc '%a' "$CONFIG/systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf")" == 644 ]]
[[ -x "$CONFIG/hypr/scripts/config-centre.py" ]]
cmp "$REPO/configs/hypr/scripts/config-centre.py" "$CONFIG/hypr/scripts/config-centre.py"
cmp "$REPO/configs/hypr/scripts/check-hyprland.lua" "$CONFIG/hypr/scripts/check-hyprland.lua"
cmp "$REPO/configs/hypr/scripts/check-rasi.py" "$CONFIG/hypr/scripts/check-rasi.py"
cmp "$REPO/configs/rofi/themes/config-centre.rasi" "$CONFIG/rofi/themes/config-centre.rasi"
echo "PASS: Fresh deployment includes the configuration centre and Rofi theme"
pass "Full pipeline installs files, assets, hardware, drop-ins and preserves permissions"

before=$(stat -c '%i %Y' "$CONFIG/kitty/kitty.conf" "$DATA/fonts/DebianConfigs" "$LIVE/Pictures/Wallpapers/debian_dune.png")
check_log --configs-only --yes
after=$(stat -c '%i %Y' "$CONFIG/kitty/kitty.conf" "$DATA/fonts/DebianConfigs" "$LIVE/Pictures/Wallpapers/debian_dune.png")
[[ "$before" == "$after" ]]
pass "Repeated configuration deployment is idempotent"
[[ "$(cat "$CONFIG/hypr-local/active-theme/name")" == mocha ]]
[[ -L "$LIVE/.local/bin/debian-theme" ]]
check_log --configs-only --yes --theme dune
[[ "$(cat "$CONFIG/hypr-local/active-theme/name")" == dune ]]
check_log --configs-only --yes
[[ "$(cat "$CONFIG/hypr-local/active-theme/name")" == dune ]]
FAIL_RELOAD=1 expect_failure --configs-only --yes --theme hyprland
[[ "$(cat "$CONFIG/hypr-local/active-theme/name")" == dune ]]
[[ "$(cat "$CONFIG/hypr-local/previous-theme/name")" == mocha ]]
pass "Theme defaults, explicit selection, preservation and failure recovery"

# Inject an error after a repository layout change; the projection and
# original live links must be restored without deleting the canonical addition.
cp -a "$REPO/stow/desktop" "$TEST_ROOT/previous-projection"
printf 'new theme\n' > "$REPO/configs/kitty/new-theme.conf"
FAIL_RELOAD=1 expect_failure --configs-only --yes
grep -q 'Managed files restored successfully' "$TEST_ROOT/run.log"
diff -qr --no-dereference "$TEST_ROOT/previous-projection" "$REPO/stow/desktop"
[[ ! -L "$CONFIG/kitty/new-theme.conf" ]]
grep -qx 'new theme' "$REPO/configs/kitty/new-theme.conf"
rm "$REPO/configs/kitty/new-theme.conf"
pass "Failed projection reconciliation restores old links and layout, never Git contents"

# A user's copied configuration must remain recoverable after migration.
unlink "$CONFIG/hypr"
cp -a "$REPO/configs/hypr" "$CONFIG/hypr"
printf 'user custom config\n' > "$CONFIG/hypr/config"
cp -a "$CONFIG" "$TEST_ROOT/previous-config"
FAIL_RELOAD=1 expect_failure --configs-only --yes
grep -q 'Managed files restored successfully' "$TEST_ROOT/run.log"
diff -qr --no-dereference "$TEST_ROOT/previous-config" "$CONFIG"
pass "Systemd reload failure automatically restores exact pre-install files"

FAIL_VALIDATION=1 expect_failure --configs-only --yes
grep -q 'Managed files restored successfully' "$TEST_ROOT/run.log"
diff -qr --no-dereference "$TEST_ROOT/previous-config" "$CONFIG"
pass "Post-install validation failure automatically restores exact snapshot"

printf 'temporary changed\n' > "$CONFIG/hypr/config"
check_log --rollback --dry-run
grep -qx 'temporary changed' "$CONFIG/hypr/config"
check_log --rollback --yes
diff -qr --no-dereference "$TEST_ROOT/previous-config" "$CONFIG"
pass "Manual rollback previews then restores latest verified snapshot"

printf 'dirty\n' > "$REPO/configs/hypr/config"
expect_failure --update --dry-run
grep -q 'local changes. Update refused' "$TEST_ROOT/run.log"
"$REAL_GIT" -C "$REPO" restore configs/hypr/config
check_log --update --yes
grep -qx pull "$MOCK_LOG"
grep -qx "power-policy update" "$MOCK_LOG"
[[ -L "$CONFIG/hypr" ]]
grep -q 'Pre-update Git revision:' "$TEST_ROOT/run.log"
pass "Dirty update rejected; clean update snapshots before pull and reconciles links"

(
    exec 8>>"$STATE/install.lock"
    flock -n 8
    expect_failure --configs-only --yes
    grep -q 'Another installer instance is running' "$TEST_ROOT/run.log"
)
pass "Concurrent installation rejected by lock"

grep -qx 'keep i3' "$CONFIG/i3/config"
grep -qx 'keep sway' "$CONFIG/sway/config"
pass "i3 and Sway remain untouched throughout pipeline"

expect_failure --unknown-option
expect_failure --update --rollback
expect_failure --theme arbitrary
expect_failure --theme
expect_failure --packages-only --theme dune
pass "Invalid command-line arguments rejected"

printf '\nInstaller orchestration tests passed: %d\n' "$PASSED"
