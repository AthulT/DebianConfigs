#!/usr/bin/env bash
# Test projection menu without changing real monitors or running Rofi.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/runtime"
export XDG_CONFIG_HOME="$HOME/.config"
export MOCK_LOG="$T/calls" MOCK_OPTIONS="$T/options"
mkdir -p "$HOME/.config/hypr/scripts" "$XDG_RUNTIME_DIR" "$T/bin"
cp "$ROOT/configs/hypr/scripts/hardware.sh" "$HOME/.config/hypr/scripts/"
export PATH="$T/bin:$PATH"

cat > "$T/bin/rofi" <<'MOCK'
#!/bin/bash
cat > "$MOCK_OPTIONS"
echo 'menu' >> "$MOCK_LOG"
printf '%s\n' "$MOCK_CHOICE"
MOCK
cat > "$T/bin/hyprctl" <<'MOCK'
#!/bin/bash
case "$1" in
    -j) echo '[{"name":"eDP-1","disabled":false},{"name":"DP-1","disabled":false}]' ;;
    eval)
        echo 'eval' >> "$MOCK_LOG"
        if [[ "$MOCK_FAIL" == 1 && "$2" == *'output = "DP-1"'* ]]; then
            echo error
        else
            echo ok
        fi
        ;;
    reload) echo 'reload' >> "$MOCK_LOG"; echo ok ;;
    *) exit 1 ;;
esac
MOCK
cat > "$T/bin/notify-send" <<'MOCK'
#!/bin/bash
printf 'notify %s\n' "$*" >> "$MOCK_LOG"
MOCK
cat > "$T/bin/sleep" <<'MOCK'
#!/bin/bash
# Keep the watchdog asynchronous; allow a successful apply to disarm it.
if [[ "$1" == 15 ]]; then
    for _ in {1..100}; do
        compgen -G "$XDG_RUNTIME_DIR/display-rollback.*" >/dev/null || exit 0
        /bin/sleep 0.03
    done
fi
MOCK
chmod +x "$T/bin/"*

for MOCK_CHOICE in 'Laptop screen only' 'Duplicate displays' 'Extend displays'; do
    export MOCK_CHOICE MOCK_FAIL=0
    : > "$MOCK_LOG"
    bash "$ROOT/configs/hypr/scripts/display-menu.sh"
    [[ $(grep -c '^menu$' "$MOCK_LOG") == 1 ]]
    ! grep -aq 'External screen only' "$MOCK_OPTIONS"
    grep -q '^eval$' "$MOCK_LOG"
    ! grep -q '^reload$' "$MOCK_LOG"
    grep -Fq "$MOCK_CHOICE" "$MOCK_LOG"
    ! compgen -G "$XDG_RUNTIME_DIR/display-rollback.*" >/dev/null
    printf 'PASS: %s applied without confirmation\n' "$MOCK_CHOICE"
done

export MOCK_CHOICE='External screen only' MOCK_FAIL=0
: > "$MOCK_LOG"
bash "$ROOT/configs/hypr/scripts/display-menu.sh"
[[ $(cat "$MOCK_LOG") == menu ]]
! grep -aq 'External screen only' "$MOCK_OPTIONS"
echo 'PASS: External-only option hidden and manually typed choice refused'

sed 's/^SHOW_EXTERNAL_ONLY=0$/SHOW_EXTERNAL_ONLY=1/' \
    "$ROOT/configs/hypr/scripts/display-menu.sh" > "$T/opt-in-display-menu.sh"
: > "$MOCK_LOG"
bash "$T/opt-in-display-menu.sh"
grep -aq 'External screen only' "$MOCK_OPTIONS"
grep -q '^eval$' "$MOCK_LOG"
grep -Fq 'External screen only' "$MOCK_LOG"
! grep -q '^reload$' "$MOCK_LOG"
echo 'PASS: Setting SHOW_EXTERNAL_ONLY=1 restores option and functionality'

export MOCK_CHOICE='Extend displays' MOCK_FAIL=1
: > "$MOCK_LOG"
if bash "$ROOT/configs/hypr/scripts/display-menu.sh"; then
    echo 'FAIL: Rejected monitor operation reported success' >&2
    exit 1
fi
[[ $(grep -c '^menu$' "$MOCK_LOG") == 1 ]]
grep -q '^reload$' "$MOCK_LOG"
grep -q 'Default configuration restored' "$MOCK_LOG"
! compgen -G "$XDG_RUNTIME_DIR/display-rollback.*" >/dev/null
echo 'PASS: Failed change still restores default configuration'

export MOCK_CHOICE=Cancel MOCK_FAIL=0
: > "$MOCK_LOG"
bash "$ROOT/configs/hypr/scripts/display-menu.sh"
[[ $(cat "$MOCK_LOG") == menu ]]
echo 'PASS: Cancelling the selection makes no changes'

echo 'ALL DISPLAY MENU TESTS PASSED (7/7)'
