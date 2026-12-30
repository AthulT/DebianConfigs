#!/usr/bin/env bash
# Real Stow with sandbox targets; simulate only systemd and one failure.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
REAL_STOW=$(command -v stow) || { echo "GNU Stow is required." >&2; exit 1; }
export REAL_STOW
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
REPO="$TEST_ROOT/repo"
MOCK="$TEST_ROOT/bin"
mkdir -p "$REPO/installer" "$MOCK"
cp -a "$ROOT/installer/"{backup.sh,rollback.sh,path-safety.sh,backup-integrity.py,stow-layout.sh,stow-migrate.sh} "$REPO/installer/"

for name in hypr waybar kitty rofi swaync swayosd themes; do
    mkdir -p "$REPO/configs/$name"
    printf 'fixture %s\n' "$name" > "$REPO/configs/$name/config"
done
printf 'background_opacity 0.8\n' > "$REPO/configs/kitty/kitty.conf"
mkdir -p "$REPO/configs/kitty/Wallpapers" "$REPO/configs/kitty/themes"
printf 'fixture wallpaper\n' > "$REPO/configs/kitty/Wallpapers/test.png"
printf 'theme content\n' > "$REPO/configs/kitty/themes/one.conf"
for unit in swaync hyprpolkitagent; do
    mkdir -p "$REPO/configs/systemd/user/$unit.service.d"
    printf '[Unit]\nConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland\n' \
        > "$REPO/configs/systemd/user/$unit.service.d/90-hyprland-session.conf"
done

# Intercept only user systemd calls, not actual Stow operations.
cat > "$MOCK/systemctl" <<'MOCK'
#!/bin/sh
[ "$*" = '--user show-environment' ] || exit 99
exit 1
MOCK

# Exercise recovery after the real Stow command has created live-fixture links.
cat > "$MOCK/stow" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
"$REAL_STOW" "$@"
if [[ "${FAIL_LIVE:-0}" == 1 ]]; then
    target="" simulate=0 install=0
    for arg in "$@"; do
        case "$arg" in
            --target=*) target="${arg#--target=}" ;;
            --simulate) simulate=1 ;;
            --stow) install=1 ;;
        esac
    done
    if [[ "$target" == "${FAIL_TARGET:-}" ]] && (( install && !simulate )); then
        printf 'Injected post-Stow failure\n' >&2
        exit 44
    fi
fi
MOCK
chmod 755 "$MOCK/"*

setup_home()
{
    local home="$1"
    mkdir -p "$home/.config"
    cp -a "$REPO/configs/." "$home/.config/"
    rm -rf "$home/.config/kitty/Wallpapers"
    mkdir -p "$home/.config/kitty/Wallpapers" \
        "$home/.config/i3" "$home/.config/sway" \
        "$home/.config/hypr-local" "$home/.config/systemd/user/unrelated.service.d"
    printf 'local wallpaper\n' > "$home/.config/kitty/Wallpapers/local.png"
    printf 'legacy i3\n' > "$home/.config/i3/config"
    printf 'legacy sway\n' > "$home/.config/sway/config"
    printf 'hardware settings\n' > "$home/.config/hypr-local/hardware.conf"
    printf 'personal override\n' > "$home/.config/systemd/user/swaync.service.d/50-personal.conf"
    printf 'unrelated service\n' > "$home/.config/systemd/user/unrelated.service.d/override.conf"
}

invoke()
{
    local home="$1"
    shift
    env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY -u DISPLAY \
        HOME="$home" PATH="$MOCK:$PATH" \
        XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
        XDG_STATE_HOME="$home/.local/state" \
        bash "$REPO/installer/stow-migrate.sh" "$@"
}
checked()
{
    if ! invoke "$@" > "$TEST_ROOT/run.log" 2>&1; then
        cat "$TEST_ROOT/run.log"
        return 1
    fi
}

LIVE="$TEST_ROOT/home-success"
setup_home "$LIVE"
checked "$LIVE" --test
[[ ! -L "$LIVE/.config/hypr" ]]
echo "PASS: Real Stow sandbox test did not touch copied configurations"

checked "$LIVE" --apply
checked "$LIVE" --verify
[[ -L "$LIVE/.config/hypr" && -L "$LIVE/.config/kitty/kitty.conf" ]]
[[ -d "$LIVE/.config/kitty" && ! -L "$LIVE/.config/kitty" ]]
[[ "$(realpath -e "$LIVE/.config/hypr")" == "$REPO/configs/hypr" ]]
[[ "$(realpath -e "$LIVE/.config/kitty/kitty.conf")" == "$REPO/configs/kitty/kitty.conf" ]]
echo "PASS: All managed paths resolve to canonical repository sources"

grep -qx 'local wallpaper' "$LIVE/.config/kitty/Wallpapers/local.png"
[[ ! -e "$LIVE/.config/kitty/Wallpapers/test.png" ]]
grep -qx 'legacy i3' "$LIVE/.config/i3/config"
grep -qx 'legacy sway' "$LIVE/.config/sway/config"
grep -qx 'hardware settings' "$LIVE/.config/hypr-local/hardware.conf"
grep -qx 'personal override' "$LIVE/.config/systemd/user/swaync.service.d/50-personal.conf"
grep -qx 'unrelated service' "$LIVE/.config/systemd/user/unrelated.service.d/override.conf"
echo "PASS: Local assets, hardware, i3, Sway and unrelated systemd files preserved"

count_before=$(find "$LIVE/.local/state/debianconfigs/backups" -name COMPLETE | wc -l)
inode_before=$(stat -c '%i' "$LIVE/.config/hypr")
checked "$LIVE" --apply
count_after=$(find "$LIVE/.local/state/debianconfigs/backups" -name COMPLETE | wc -l)
[[ "$count_before" == "$count_after" &&
   "$inode_before" == "$(stat -c '%i' "$LIVE/.config/hypr")" ]]
echo "PASS: Repeated migration is idempotent"

FAILED="$TEST_ROOT/home-failure"
setup_home "$FAILED"
cp -a "$FAILED/.config" "$TEST_ROOT/before-failure"
if FAIL_LIVE=1 FAIL_TARGET="$FAILED/.config" invoke "$FAILED" --apply > "$TEST_ROOT/failure.log" 2>&1; then
    cat "$TEST_ROOT/failure.log"
    echo "FAIL: Expected injected installation failure" >&2
    exit 1
fi
grep -q 'Injected post-Stow failure' "$TEST_ROOT/failure.log"
grep -q 'Original copied configuration restored' "$TEST_ROOT/failure.log"
diff -qr --no-dereference "$TEST_ROOT/before-failure" "$FAILED/.config"
echo "PASS: Failure after Stow applies links restores exact original configurations"

# A local discrepancy must stop before any actual migration.
DIRTY="$TEST_ROOT/home-dirty"
setup_home "$DIRTY"
printf 'local change\n' > "$DIRTY/.config/hypr/config"
if invoke "$DIRTY" --apply > "$TEST_ROOT/dirty.log" 2>&1; then
    echo "FAIL: Unexpected success on divergent config" >&2
    exit 1
fi
grep -qx 'local change' "$DIRTY/.config/hypr/config"
[[ ! -L "$DIRTY/.config/hypr" ]]
echo "PASS: Divergent local files refused without overwriting"

echo "ALL STOW MIGRATION TESTS PASSED (6/6)"
