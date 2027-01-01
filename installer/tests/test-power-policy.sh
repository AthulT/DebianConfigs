#!/usr/bin/env bash
# All privileged commands are mocked and restricted to a temporary directory.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
REPO_DIR="$ROOT"
source "$ROOT/installer/path-safety.sh"
source "$ROOT/installer/power-policy.sh"
POWER_ETC="$T/etc"
mkdir -p "$POWER_ETC/bluetooth" "$POWER_ETC/systemd/logind.conf.d" "$POWER_ETC/systemd/system"
bluez="$POWER_ETC/bluetooth/main.conf"
lid="$POWER_ETC/systemd/logind.conf.d/90-debianconfigs-lid.conf"
unit="$POWER_ETC/systemd/system/debianconfigs-bluetooth-ready.service"
cat > "$bluez" <<'EOF'
# Personal BlueZ configuration
[General]
Name=My controller
[Policy]
# keep this comment
AutoEnable=true
ReconnectAttempts=7
EOF
chmod 600 "$bluez"
cp "$bluez" "$T/original"
MODE=full
DRY_RUN=1
log() { printf 'INFO: %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
run() {
    (( DRY_RUN == 0 )) || { echo "unexpected write"; exit 91; }
    [[ "$1" == sudo ]] || exit 92
    shift
    printf '%s\n' "$*" >> "$T/calls"
    case "$1" in
        systemctl) [[ "$*" == "systemctl daemon-reload" || "$*" == "systemctl enable debianconfigs-bluetooth-ready.service" ]] ;;
        install)
            shift
            local -a args=()
            while (( $# )); do
                case "$1" in -o|-g) shift 2 ;; *) args+=("$1"); shift ;; esac
            done
            [[ "${args[-1]}" == "$T/"* ]]
            command install "${args[@]}"
            ;;
        cp|mv)
            [[ "${@: -1}" == "$T/"* ]] || exit 93
            command "$@"
            ;;
        *) exit 94;;
    esac
}

power_policy_install
[[ ! -e "$unit" && ! -e "$lid" && ! -e "$T/calls" ]]
cmp "$bluez" "$T/original"
echo "PASS: System policy dry-run is read-only"

DRY_RUN=0
MODE=configs
power_policy_install
[[ ! -e "$unit" && ! -e "$lid" && ! -e "$T/calls" ]]
echo "PASS: Configs-only does not alter system policy"

MODE=full
power_policy_install
cmp "$bluez.debianconfigs-original" "$T/original"
grep -qx 'AutoEnable=false' "$bluez"
grep -qx 'ReconnectAttempts=7' "$bluez"
grep -qx 'Name=My controller' "$bluez"
grep -qx '# keep this comment' "$bluez"
[[ "$(stat -c %a "$bluez")" == 600 ]]
cmp "$lid" "$ROOT/installer/power/90-debianconfigs-lid.conf"
cmp "$unit" "$ROOT/installer/power/debianconfigs-bluetooth-ready.service"
grep -qx 'HandleLidSwitchDocked=suspend' "$lid"
grep -qx 'HandleLidSwitchExternalPower=suspend' "$lid"
grep -qx 'ExecStartPre=-/usr/bin/udevadm wait --timeout=5 --initialized=false /dev/rfkill' "$unit"
grep -qx 'After=systemd-udev-trigger.service systemd-rfkill.service bluetooth.service' "$unit"
grep -qx 'Wants=bluetooth.service' "$unit"
grep -qx 'TimeoutStartSec=35s' "$unit"
grep -qx 'RemainAfterExit=yes' "$unit"
if grep -q '^ConditionPathExists=' "$unit"; then die "Early rfkill condition reintroduced"; fi
grep -qx 'Environment=LC_ALL=C' "$unit"
grep -qx 'systemctl enable debianconfigs-bluetooth-ready.service' "$T/calls"
! grep -Eq '^systemctl (start|restart|stop|disable)' "$T/calls"
echo "PASS: Root policy preserves BlueZ content, permissions, backup and live services"

before=$(stat -c '%i %Y' "$bluez" "$lid" "$unit")
power_policy_install
[[ "$before" == "$(stat -c '%i %Y' "$bluez" "$lid" "$unit")" ]]
echo "PASS: Policy provisioning is idempotent"

# Exercise the exact systemd shell command with simulated coldplug, radio
# power state and rfkill restoration. No real hardware is accessed.
python3 - "$unit" "$T" <<'PYCODE'
import os
from pathlib import Path
import shlex
import subprocess
import sys

unit = Path(sys.argv[1]).read_text().replace(chr(92) + chr(10), " ")
root = Path(sys.argv[2])
line = next(line for line in unit.splitlines() if line.startswith("ExecStart=:/bin/sh "))
argv = shlex.split(line.removeprefix("ExecStart=:"))
assert argv[:2] == ["/bin/sh", "-ec"], argv
mock = root / "boot-mock"
mock.write_text("""#!/usr/bin/env python3
import os, sys
from pathlib import Path
r = Path(os.environ["BOOT_STATE"])
name = Path(sys.argv[0]).name
args = " ".join(sys.argv[1:])
with (r / "calls").open("a") as out:
    print(name, args, file=out)
if name == "boot-sleep":
    sys.exit(0)
if name == "boot-bluetoothctl":
    if args == "--timeout 1 show":
        count = int((r / "shows").read_text()) + 1
        (r / "shows").write_text(str(count))
        if os.environ["BOOT_RADIO"] == "yes" and count > int(os.environ["BOOT_DELAY"]):
            print("    Powered:", (r / "power").read_text())
    elif args == "--timeout 2 power off":
        (r / "power").write_text("no")
        # A late power-off can soft-block the radio again.
        (r / "soft").write_text("yes")
    else:
        sys.exit(99)
elif name == "boot-rfkill":
    if args == "list bluetooth":
        if os.environ["BOOT_RADIO"] == "yes":
            print("0: hci0: Bluetooth")
            print("    Soft blocked:", (r / "soft").read_text())
            print("    Hard blocked: no")
    elif args == "unblock bluetooth":
        if os.environ["BOOT_FAILURE"] == "command":
            sys.exit(1)
        count = int((r / "unblocks").read_text()) + 1
        (r / "unblocks").write_text(str(count))
        mode = os.environ["BOOT_FAILURE"]
        if mode != "persistent" and not (mode == "race" and count == 1):
            (r / "soft").write_text("no")
    else:
        sys.exit(99)
else:
    sys.exit(99)
""")
mock.chmod(0o755)
for name in ("rfkill", "bluetoothctl", "sleep"):
    (root / ("boot-" + name)).symlink_to(mock)
def exercise(device, radio, power="no", delay=0, failure=""):
    state = root / "boot-state"
    state.mkdir(exist_ok=True)
    for name, value in (("calls", ""), ("shows", "0"), ("unblocks", "0"),
                        ("power", power), ("soft", "yes")):
        (state / name).write_text(value)
    env = dict(os.environ, BOOT_STATE=str(state), BOOT_RADIO=radio,
               BOOT_DELAY=str(delay), BOOT_FAILURE=failure)
    cmd = argv[2].replace("/dev/rfkill", device)
    for path in ("/usr/sbin/rfkill", "/usr/bin/bluetoothctl", "/bin/sleep"):
        cmd = cmd.replace(path, str(root / ("boot-" + Path(path).name)))
    result = subprocess.run(argv[:2] + [cmd], env=env, capture_output=True, text=True)
    return result, (state / "calls").read_text().splitlines(), (state / "soft").read_text(), (state / "power").read_text()

result, calls, _, _ = exercise(str(root / "absent-device"), "no")
assert result.returncode == 0 and not calls
result, calls, _, _ = exercise("/dev/null", "no")
assert result.returncode == 0 and "boot-rfkill unblock bluetooth" not in calls
result, calls, soft, power = exercise("/dev/null", "yes", delay=2)
assert result.returncode == 0 and soft == power == "no", (result, calls)
assert "boot-bluetoothctl --timeout 2 power off" not in calls
result, calls, soft, power = exercise("/dev/null", "yes", power="yes", delay=2, failure="race")
assert result.returncode == 0 and soft == power == "no", (result, calls)
assert calls.index("boot-bluetoothctl --timeout 2 power off") < calls.index("boot-rfkill unblock bluetooth")
assert calls.count("boot-rfkill unblock bluetooth") == 2, calls
for failure in ("persistent", "command"):
    result, calls, soft, _ = exercise("/dev/null", "yes", failure=failure)
    assert result.returncode != 0 and soft == "yes", (result, calls)
print("PASS: Coldplug, powered-off state, power-off ordering, transient and persistent rfkill failures")
PYCODE


mv "$lid" "$T/valid-lid"
printf 'unrelated\n' > "$T/protected"
ln -s "$T/protected" "$lid"
if (power_policy_install); then die "Symlink destination accepted"; fi
grep -qx unrelated "$T/protected"
echo "PASS: Symlink destination rejected without touching unrelated data"

# Use the actual Bluetooth menu power function with fake commands. No GUI,
# radio, pairing or hardware state is touched.
eval "$(sed -n '/^set_power() {$/,/^}$/p' "$ROOT/configs/hypr/scripts/bluetooth-menu.sh")"
THEME=/dev/null
exec 9>/dev/null
rofi() { :; }
sleep() { :; }
notify() { printf '%s\n' "$*" > "$T/notification"; }
rfkill() {
    [[ "$*" == "unblock bluetooth" ]]
    printf '%s\n' "$*" >> "$T/rfkill"
    [[ ! -e "$T/hard" ]] || return 1
    rm -f "$T/soft"
}
bluetoothctl() {
    if [[ "$*" == show ]]; then
        printf 'Powered: %s\n' "$(cat "$T/powered")"
    elif [[ "$*" == "--timeout 10 power on" ]]; then
        [[ ! -e "$T/soft" && ! -e "$T/hard" ]] || return 1
        printf 'yes\n' > "$T/powered"
    elif [[ "$*" == "--timeout 10 power off" ]]; then
        printf 'no\n' > "$T/powered"
    else return 1; fi
}
touch "$T/soft"
printf 'no\n' > "$T/powered"
set_power on
grep -qx yes "$T/powered"
grep -qx 'unblock bluetooth' "$T/rfkill"
[[ ! -e "$T/soft" ]]
set_power off
grep -qx no "$T/powered"
[[ "$(wc -l < "$T/rfkill")" == 1 ]]
echo "PASS: Explicit ON clears Bluetooth soft block; OFF powers down only"
touch "$T/hard"
if set_power on; then die "Hard-blocked adapter reported enabled"; fi
grep -qx no "$T/powered"
grep -q 'Power transition failed' "$T/notification"
echo "PASS: Blocked or missing controller not reported as successfully enabled"

PYTHONDONTWRITEBYTECODE=1 python3 - "$ROOT" <<'PY'
import importlib.util
import pathlib
import sys
spec = importlib.util.spec_from_file_location("bluez_policy", pathlib.Path(sys.argv[1]) / "installer/power/bluez-policy.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
assert m.configure("[Policy]\nAutoEnable=false\n") == "[Policy]\nAutoEnable=false\n"
assert m.configure("[General]\nName=Test\n").endswith("[Policy]\nAutoEnable=false\n")
assert m.configure("[Policy]\n#AutoEnable=true\n[Other]\nKey=value\n") == "[Policy]\nAutoEnable=false\n#AutoEnable=true\n[Other]\nKey=value\n"
try:
    m.configure("[Policy]\nAutoEnable=true\nAutoEnable=false\n")
except ValueError:
    pass
else:
    raise AssertionError("ambiguous conffile accepted")
print("PASS: BlueZ policy transformation preserves local settings; invalid duplicates rejected")
PY
echo "ALL SYSTEM POWER AND BLUETOOTH POLICY TESTS PASSED"
