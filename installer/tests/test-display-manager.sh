#!/usr/bin/env bash
# Test the real DM decision/configuration functions with no real sudo or APT.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST=$(mktemp -d)
trap 'rm -rf -- "$TEST"' EXIT
REPO_DIR="$TEST/repo"
mkdir -p "$REPO_DIR/installer"
cp -a "$ROOT/installer/greetd" "$REPO_DIR/installer/"
source "$ROOT/installer/path-safety.sh"
source "$ROOT/installer/display-manager.sh"
DM_ETC="$TEST/etc"
DM_SHARE="$TEST/share"
DM_BIN="$TEST/bin"
DM_CACHE="$TEST/cache/tuigreet"
DM_HELPER="$TEST/libexec/debianconfigs-tuigreet-theme"
LOG="$TEST/commands"
PASSED=0

log() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
pass() { PASSED=$((PASSED+1)); printf 'PASS: %s\n' "$*"; }

reset()
{
    rm -rf -- "$DM_ETC" "$DM_SHARE" "$DM_BIN" "$TEST/cache" "$TEST/libexec"
    mkdir -p "$DM_ETC" "$DM_SHARE/wayland-sessions" "$DM_BIN"
    unset DISPLAY WAYLAND_DISPLAY XDG_SESSION_TYPE
    MODE=full
    DRY_RUN=1
    DM_PROVISION=0
    THEME_CHOSEN=mocha
    LOAD=not-found
    GREETD_LOAD=not-found
    FRAGMENT=/usr/lib/systemd/system/greetd.service
    BOOT=multi-user.target
    INVENTORY=$'ii \tbash\t'
    SESSION_TYPE=tty
    : > "$LOG"
}

systemctl()
{
    case "$*" in
        'show display-manager.service -p LoadState --value') printf '%s\n' "$LOAD" ;;
        'show greetd.service -p LoadState --value') printf '%s\n' "$GREETD_LOAD" ;;
        'show display-manager.service -p FragmentPath --value') printf '%s\n' "$FRAGMENT" ;;
        get-default) printf '%s\n' "$BOOT" ;;
        *) die "Unmocked systemctl: $*" ;;
    esac
}
dpkg-query()
{
    if [[ "$*" == *Conffiles* ]]; then
        printf ' /etc/greetd/config.toml %s\n' "$VENDOR_MD5"
    else
        printf '%s\n' "$INVENTORY"
    fi
}
loginctl()
{
    case "$*" in
        'list-sessions --no-legend --no-pager') echo '1 1000 fixture seat0 tty1' ;;
        'show-session 1 -p Type --value') echo "$SESSION_TYPE" ;;
        *) die "Unmocked loginctl: $*" ;;
    esac
}
id()
{
    [[ "$*" == '-gn _greetd' ]] || die 'Unexpected id invocation'
    echo _greetd
}

# Intercept every privileged command and restrict mock writes to TEST.
run()
{
    [[ "$1" == sudo ]] || die "Unexpected command: $*"
    shift
    printf '%s\n' "$*" >> "$LOG"
    case "$1" in
        cp|mv)
            [[ "${@: -2:1}" == "$TEST/"* && "${@: -1}" == "$TEST/"* ]]
            command "$@"
            ;;
        install)
            [[ "${@: -1}" == "$TEST/"* ]]
            if [[ "$2" == -d ]]; then
                command mkdir -p -- "${@: -1}"
                command chmod 700 -- "${@: -1}"
            else
                command install -m "${*: -4:1}" -- "${@: -2:1}" "${@: -1}"
            fi
            ;;
        systemctl)
            case "$*" in
                'systemctl enable greetd.service'|'systemctl set-default graphical.target') ;;
                *) die "Unexpected systemctl mutation: $*" ;;
            esac
            ;;
        *) die "Unexpected privileged command: $*" ;;
    esac
}

packages_install()
{
    [[ "$1" == reuse-metadata ]]
    [[ "$PACKAGE_MANIFEST" == "$REPO_DIR/installer/greetd/packages.txt" ]]
    [[ "$(grep -v '^#' "$PACKAGE_MANIFEST")" == $'greetd\ntuigreet' ]]
    echo packages >> "$LOG"
    (( DRY_RUN )) && return 0
    # Simulate the Debian fresh conffile and default-manager selection.
    mkdir -p "$DM_ETC/greetd" "$DM_ETC/X11"
    printf 'greetd\n' > "$DM_ETC/X11/default-display-manager"
    cat > "$DM_ETC/greetd/config.toml" <<'VENDOR'
[terminal]
vt = 7
[default_session]
command = "/usr/sbin/agreety --cmd /bin/sh"
user = "_greetd"
VENDOR
    VENDOR_MD5=$(md5sum "$DM_ETC/greetd/config.toml")
    VENDOR_MD5=${VENDOR_MD5%% *}
    LOAD=loaded
    GREETD_LOAD=loaded
    touch "$DM_SHARE/wayland-sessions/hyprland.desktop"
    touch "$DM_BIN/start-hyprland" "$DM_BIN/tuigreet"
    chmod 755 "$DM_BIN/"*
}

expect_skip()
{
    display_manager_plan
    [[ "$DM_PROVISION" == 0 ]]
    display_manager_install
    [[ ! -s "$LOG" ]]
}
expect_failure()
{
    if ("$@"); then die "Unexpected success: $*"; fi
}

reset
display_manager_plan
[[ "$DM_PROVISION" == 1 ]]
display_manager_install
[[ "$(cat "$LOG")" == packages && ! -e "$DM_ETC/greetd" && ! -e "$DM_CACHE" ]]
pass "Fresh dry-run validates template and plans only packages, with no system writes"

reset
mkdir -p "$DM_ETC/X11" "$DM_ETC/lightdm"
echo /usr/sbin/lightdm > "$DM_ETC/X11/default-display-manager"
echo protected > "$DM_ETC/lightdm/lightdm.conf"
expect_skip
grep -qx protected "$DM_ETC/lightdm/lightdm.conf"
pass "Existing LightDM selection and configuration untouched"

reset
INVENTORY=$'ii \tcustom-dm:amd64\tfoo, x-display-manager (= 1)'
expect_skip
INVENTORY=$'iU \tgreetd\t'
expect_skip
INVENTORY=$'ii \tsddm\t'
expect_skip
pass "Installed, partially installed and virtual-provider managers protected"

reset
LOAD=masked
expect_skip
LOAD=''
expect_skip
LOAD=not-found
GREETD_LOAD=loaded
expect_skip
GREETD_LOAD=not-found
mkdir -p "$DM_ETC/greetd"
expect_skip
pass "Masked, unknown and previously configured display managers protected"

reset
XDG_SESSION_TYPE=wayland
expect_skip
XDG_SESSION_TYPE=x11
expect_skip
unset XDG_SESSION_TYPE
SESSION_TYPE=wayland
expect_skip
pass "Current and other graphical sessions protected"

reset
for MODE in packages configs rollback; do expect_skip; done
MODE=update
display_manager_plan
[[ "$DM_PROVISION" == 1 ]]
pass "Only full/update modes provision a fresh display manager"

reset
display_manager_plan
INVENTORY=$'ii \tlightdm\t'
display_manager_install
[[ ! -s "$LOG" ]]
pass "Rechecks after desktop packages to protect newly detected manager"

reset
DRY_RUN=0
display_manager_plan
display_manager_install
cmp "$REPO_DIR/installer/greetd/config.toml" "$DM_ETC/greetd/config.toml"
[[ -f "$DM_ETC/greetd/config.toml.debianconfigs-original" && -d "$DM_CACHE" ]]
[[ -x "$DM_HELPER" ]]
cmp "$DM_HELPER" "$REPO_DIR/installer/greetd/theme.py"
grep -qx 'systemctl enable greetd.service' "$LOG"
grep -qx 'systemctl set-default graphical.target' "$LOG"
! grep -Eq 'systemctl (start|restart|stop|disable|mask)' "$LOG"
[[ "$(stat -c %a "$DM_ETC/greetd/config.toml")" == 644 ]]
: > "$LOG"
expect_skip
pass "Fresh provisioning retains vendor config, enables boot, and is idempotent without restart"

for theme in dune hyprland; do
    reset
    DRY_RUN=0
    THEME_CHOSEN="$theme"
    display_manager_plan
    display_manager_install
    python3 "$REPO_DIR/installer/greetd/theme.py" render "$theme"         "$REPO_DIR/installer/greetd/config.toml" | cmp - "$DM_ETC/greetd/config.toml"
    [[ -x "$DM_HELPER" ]]
    ! grep -Eq 'systemctl (start|restart|stop|disable|mask)' "$LOG"
done
pass "Fresh installation follows the chosen desktop theme only"

reset
DRY_RUN=0
packages_install_test() {
    local PACKAGE_MANIFEST="$REPO_DIR/installer/greetd/packages.txt"
    packages_install reuse-metadata
}
packages_install_test
mkdir -p "${DM_HELPER%/*}"
printf 'existing unrelated helper\n' > "$DM_HELPER"
: > "$LOG"
expect_failure display_manager_configure
grep -qx 'existing unrelated helper' "$DM_HELPER"
[[ ! -s "$LOG" ]]
pass "Refuses to replace an unmanaged privileged helper"


reset
DRY_RUN=0
display_manager_plan
BOOT=custom.target
display_manager_install
! grep -q 'set-default' "$LOG"
pass "Custom boot target retained"

reset
DRY_RUN=0
display_manager_plan
packages_install_test() {
    local PACKAGE_MANIFEST="$REPO_DIR/installer/greetd/packages.txt"
    packages_install reuse-metadata
}
packages_install_test
echo /usr/sbin/lightdm > "$DM_ETC/X11/default-display-manager"
: > "$LOG"
expect_failure display_manager_configure
[[ ! -s "$LOG" ]]
echo greetd > "$DM_ETC/X11/default-display-manager"
FRAGMENT=/usr/lib/systemd/system/lightdm.service
expect_failure display_manager_configure
[[ ! -s "$LOG" ]]
FRAGMENT=/usr/lib/systemd/system/greetd.service
echo '# locally configured' >> "$DM_ETC/greetd/config.toml"
expect_failure display_manager_configure
grep -qx '# locally configured' "$DM_ETC/greetd/config.toml"
[[ ! -s "$LOG" ]]
pass "Competing selector, alias and modified vendor conffile refused"

reset
DRY_RUN=0
packages_install_test
mv "$DM_ETC/greetd/config.toml" "$TEST/protected"
ln -s "$TEST/protected" "$DM_ETC/greetd/config.toml"
: > "$LOG"
expect_failure display_manager_configure
[[ -L "$DM_ETC/greetd/config.toml" && ! -s "$LOG" ]]
pass "Symlinked privileged destination refused"

reset
printf '\n[initial_session]\ncommand = "sh"\nuser = "root"\n' >> "$REPO_DIR/installer/greetd/config.toml"
display_manager_plan
expect_failure display_manager_install
[[ ! -s "$LOG" ]]
pass "Unsafe autologin template rejected before package operation"

PYTHONDONTWRITEBYTECODE=1 python3 "$ROOT/installer/tests/test-greeter-theme.py"
echo "ALL DISPLAY MANAGER TESTS PASSED ($PASSED/14)"
[[ "$PASSED" == 14 ]]
