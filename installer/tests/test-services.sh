#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(realpath "$SCRIPT_DIR/../..")"

TEST_ROOT=$(mktemp -d)

trap 'rm -rf -- "$TEST_ROOT"' EXIT

PASSED=0
DRY_RUN=0

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

source "$REPO_DIR/installer/services.sh"

# ------------------------------------------------------------
# Mock service inventory
# ------------------------------------------------------------

declare -A MOCK_LOAD=()
declare -A MOCK_ENABLED=()
declare -A MOCK_ACTIVE=()

MOCK_MANAGER=1
MOCK_HYPRLAND=1
MOCK_BLUETOOTH=1
MOCK_NETWORK_SAFE=1
MOCK_FAIL_UNIT=""

MUTATIONS="$TEST_ROOT/mutations.log"

SYSTEM_UNITS=(
    NetworkManager.service
    bluetooth.service
)

USER_UNITS=(
    pipewire.socket
    pipewire-pulse.socket
    wireplumber.service
    swaync.service
    hyprpolkitagent.service
)

pass()
{
    printf 'PASS: %s\n' "$*"
    PASSED=$((PASSED + 1))
}

reset_mock()
{
    local unit

    MOCK_LOAD=()
    MOCK_ENABLED=()
    MOCK_ACTIVE=()

    MOCK_MANAGER=1
    MOCK_HYPRLAND=1
    MOCK_BLUETOOTH=1
    MOCK_NETWORK_SAFE=1
    MOCK_FAIL_UNIT=""

    DRY_RUN=0

    SERVICES_CHANGED=0
    SERVICES_SKIPPED=0
    SERVICES_DEFERRED=0

    : > "$MUTATIONS"

    for unit in "${SYSTEM_UNITS[@]}"; do
        MOCK_LOAD["system/$unit"]=loaded
        MOCK_ENABLED["system/$unit"]=disabled
        MOCK_ACTIVE["system/$unit"]=inactive
    done

    for unit in "${USER_UNITS[@]}"; do
        MOCK_LOAD["user/$unit"]=loaded
        MOCK_ENABLED["user/$unit"]=disabled
        MOCK_ACTIVE["user/$unit"]=inactive
    done

    MOCK_LOAD["user/pulseaudio.service"]=loaded
    MOCK_ENABLED["user/pulseaudio.service"]=disabled
    MOCK_ACTIVE["user/pulseaudio.service"]=inactive
}

# ------------------------------------------------------------
# Mock systemctl queries.
#
# All real systemctl calls are intercepted.
# Unexpected operations fail closed.
# ------------------------------------------------------------

systemctl()
{
    local scope=system
    local action
    local unit
    local key
    local state

    if [[ "${1:-}" == --user ]]; then
        scope=user
        shift
    fi

    action="${1:-}"
    shift

    if [[ "$action" == show-environment ]]; then
        [[ "$MOCK_MANAGER" -eq 1 ]]
        return
    fi

    if [[ "${1:-}" == --quiet ]]; then
        shift
    fi

    unit="${1:-}"
    key="$scope/$unit"

    case "$action" in
        show)
            printf '%s\n' "${MOCK_LOAD[$key]:-not-found}"
            ;;

        is-enabled)
            state="${MOCK_ENABLED[$key]:-not-found}"

            printf '%s\n' "$state"

            case "$state" in
                enabled|enabled-runtime|static|alias|indirect|generated)
                    return 0
                    ;;
                *)
                    return 1
                    ;;
            esac
            ;;

        is-active)
            [[ "${MOCK_ACTIVE[$key]:-inactive}" == active ]]
            ;;

        *)
            die "Unexpected systemctl operation: $scope $action $unit"
            ;;
    esac
}

# ------------------------------------------------------------
# Mock mutation handler.
#
# Never executes sudo or systemctl.
# ------------------------------------------------------------

run()
{
    local scope=system
    local action
    local unit
    local key

    if [[ "${1:-}" == sudo ]]; then
        shift
    fi

    [[ "${1:-}" == systemctl ]] ||
        die "Unexpected command: $*"

    shift

    if [[ "${1:-}" == --user ]]; then
        scope=user
        shift
    fi

    action="${1:-}"
    unit="${2:-}"
    key="$scope/$unit"

    case "$action" in
        enable|start)
            ;;
        *)
            die "Prohibited mutation: $action"
            ;;
    esac

    if (( DRY_RUN )); then
        printf '[DRY-RUN] %s %s %s\n' \
            "$scope" "$action" "$unit"

        return 0
    fi

    if [[ "$unit" == "$MOCK_FAIL_UNIT" ]]; then
        return 1
    fi

    printf '%s %s %s\n' \
        "$scope" "$action" "$unit" >> "$MUTATIONS"

    case "$action" in
        enable)
            MOCK_ENABLED["$key"]=enabled
            ;;
        start)
            MOCK_ACTIVE["$key"]=active
            ;;
    esac
}

# ------------------------------------------------------------
# Mock hardware and session detection.
# ------------------------------------------------------------

services_user_manager_available()
{
    [[ "$MOCK_MANAGER" -eq 1 ]]
}

services_hyprland_session()
{
    [[ "$MOCK_HYPRLAND" -eq 1 ]]
}

services_bluetooth_present()
{
    [[ "$MOCK_BLUETOOTH" -eq 1 ]]
}

services_network_safe()
{
    [[ "$MOCK_NETWORK_SAFE" -eq 1 ]]
}

assert_enabled()
{
    [[ "${MOCK_ENABLED[$1]:-missing}" == enabled ]] ||
        die "Expected enabled: $1"
}

assert_active()
{
    [[ "${MOCK_ACTIVE[$1]:-missing}" == active ]] ||
        die "Expected active: $1"
}

assert_inactive()
{
    [[ "${MOCK_ACTIVE[$1]:-missing}" == inactive ]] ||
        die "Expected inactive: $1"
}

# ------------------------------------------------------------
# Test 1: Healthy existing installation
# ------------------------------------------------------------

printf '\n=== TEST 1: Healthy installation ===\n'

reset_mock

for unit in "${SYSTEM_UNITS[@]}"; do
    MOCK_ENABLED["system/$unit"]=enabled
    MOCK_ACTIVE["system/$unit"]=active
done

for unit in "${USER_UNITS[@]}"; do
    MOCK_ENABLED["user/$unit"]=enabled
    MOCK_ACTIVE["user/$unit"]=active
done

services_configure

[[ "$SERVICES_CHANGED" -eq 0 ]]
[[ "$SERVICES_SKIPPED" -eq 14 ]]
[[ "$SERVICES_DEFERRED" -eq 0 ]]
[[ ! -s "$MUTATIONS" ]]

pass "Healthy installation preserved"

# ------------------------------------------------------------
# Test 2: Fresh installation
# ------------------------------------------------------------

printf '\n=== TEST 2: Fresh installation ===\n'

reset_mock

services_configure

for unit in "${SYSTEM_UNITS[@]}"; do
    assert_enabled "system/$unit"
    assert_active "system/$unit"
done

for unit in "${USER_UNITS[@]}"; do
    assert_enabled "user/$unit"

    if [[ "$unit" == hyprpolkitagent.service ]]; then
        assert_inactive "user/$unit"
    else
        assert_active "user/$unit"
    fi
done

[[ "$SERVICES_CHANGED" -eq 13 ]]
[[ "$SERVICES_DEFERRED" -eq 1 ]]

pass "Fresh installation configured"

# ------------------------------------------------------------
# Test 3: Idempotency
# ------------------------------------------------------------

printf '\n=== TEST 3: Idempotency ===\n'

: > "$MUTATIONS"

services_configure

[[ "$SERVICES_CHANGED" -eq 0 ]]
[[ ! -s "$MUTATIONS" ]]

pass "Repeated installation makes no changes"

# ------------------------------------------------------------
# Test 4: Dry-run
# ------------------------------------------------------------

printf '\n=== TEST 4: Dry-run ===\n'

reset_mock

DRY_RUN=1

services_configure

[[ ! -s "$MUTATIONS" ]]

for unit in "${SYSTEM_UNITS[@]}"; do
    [[ "${MOCK_ENABLED[system/$unit]}" == disabled ]]
    assert_inactive "system/$unit"
done

for unit in "${USER_UNITS[@]}"; do
    [[ "${MOCK_ENABLED[user/$unit]}" == disabled ]]
    assert_inactive "user/$unit"
done

pass "Dry-run performs no mutations"

# ------------------------------------------------------------
# Test 5: No Bluetooth hardware
# ------------------------------------------------------------

printf '\n=== TEST 5: No Bluetooth hardware ===\n'

reset_mock

MOCK_BLUETOOTH=0

services_configure

assert_enabled system/bluetooth.service
assert_inactive system/bluetooth.service

pass "Bluetooth startup deferred"

# ------------------------------------------------------------
# Test 6: Network conflict
# ------------------------------------------------------------

printf '\n=== TEST 6: Network conflict ===\n'

reset_mock

MOCK_NETWORK_SAFE=0

services_configure

[[ "${MOCK_ENABLED[system/NetworkManager.service]}" == disabled ]]

assert_inactive system/NetworkManager.service

pass "Conflicting network configuration preserved"

# ------------------------------------------------------------
# Test 7: User manager unavailable
# ------------------------------------------------------------

printf '\n=== TEST 7: User manager unavailable ===\n'

reset_mock

MOCK_MANAGER=0

services_configure

if grep -q '^user ' "$MUTATIONS"; then
    die "Unexpected user service mutation."
fi

pass "User services safely deferred"

# ------------------------------------------------------------
# Test 8: Other desktop or terminal session
# ------------------------------------------------------------

printf '\n=== TEST 8: Non-Hyprland session ===\n'

reset_mock

MOCK_HYPRLAND=0

services_configure

assert_inactive user/swaync.service
assert_inactive user/hyprpolkitagent.service

assert_active user/pipewire.socket
assert_active user/pipewire-pulse.socket
assert_active user/wireplumber.service

pass "Graphical startup deferred; audio configured"

# ------------------------------------------------------------
# Test 9: Existing standalone PulseAudio
# ------------------------------------------------------------

printf '\n=== TEST 9: Standalone PulseAudio ===\n'

reset_mock

MOCK_ACTIVE["user/pulseaudio.service"]=active

services_configure

assert_active user/pulseaudio.service
assert_inactive user/pipewire.socket
assert_inactive user/pipewire-pulse.socket
assert_inactive user/wireplumber.service

pass "Existing audio server preserved"

# ------------------------------------------------------------
# Test 10: Masked service
# ------------------------------------------------------------

printf '\n=== TEST 10: Masked service ===\n'

reset_mock

MOCK_ENABLED["system/bluetooth.service"]=masked

services_configure

[[ "${MOCK_ENABLED[system/bluetooth.service]}" == masked ]]

assert_inactive system/bluetooth.service

if grep -q 'bluetooth.service' "$MUTATIONS"; then
    die "Masked service was modified."
fi

pass "Masked service preserved"

# ------------------------------------------------------------
# Test 11: Missing service
# ------------------------------------------------------------

printf '\n=== TEST 11: Missing service ===\n'

reset_mock

MOCK_LOAD["user/swaync.service"]=not-found

services_configure

if grep -q 'swaync.service' "$MUTATIONS"; then
    die "Missing service was modified."
fi

[[ "$SERVICES_DEFERRED" -gt 0 ]]

pass "Missing service reported and deferred"

# ------------------------------------------------------------
# Test 12: Static activation
# ------------------------------------------------------------

printf '\n=== TEST 12: Static service ===\n'

reset_mock

MOCK_ENABLED["user/wireplumber.service"]=static

services_configure

[[ "${MOCK_ENABLED[user/wireplumber.service]}" == static ]]

assert_active user/wireplumber.service

pass "Static activation preserved"

# ------------------------------------------------------------
# Test 13: Service activation failure
# ------------------------------------------------------------

printf '\n=== TEST 13: Activation failure ===\n'

reset_mock

MOCK_ENABLED["system/bluetooth.service"]=enabled
MOCK_FAIL_UNIT=bluetooth.service

if (services_configure); then
    die "Service failure was incorrectly ignored."
else
    status=$?

    [[ "$status" -eq 1 ]] ||
        die "Unexpected failure status: $status"
fi

pass "Service activation failure propagated"

# ------------------------------------------------------------
# Test 14: Unmanaged services
# ------------------------------------------------------------

printf '\n=== TEST 14: Unmanaged services ===\n'

reset_mock

services_configure

if grep -Eq \
    'autorandr|lightdm|accounts-daemon|polkit.service|xdg-desktop-portal|gnome-keyring|networking.service|systemd-networkd' \
    "$MUTATIONS"; then

    die "Unmanaged service was modified."
fi

pass "Unmanaged services preserved"

printf '\n=== Service regression summary ===\n'

printf 'Passed: %d/14\n' "$PASSED"

[[ "$PASSED" -eq 14 ]]

echo "ALL SERVICE REGRESSION TESTS PASSED"
