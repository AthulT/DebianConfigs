#!/usr/bin/env bash
# Sourced installer module. Root files are copied, not symlinked into HOME.
# Separate recovery boundary from user configuration deployment.
POWER_ETC=/etc

power_policy_copy()
{
    local source="$1" destination="$2" original="$2.debianconfigs-original" mode=644
    path_validate_regular_file "$source"
    path_validate_regular_file "$destination"
    path_validate_regular_file "$original"
    [[ -f "$source" ]] || die "Missing system policy template: $source"
    if [[ -f "$destination" ]]; then
        mode=$(stat -c '%a' -- "$destination")
        [[ "$mode" =~ ^[46][04][04]$ ]] ||
            die "Unexpected system policy permissions: $destination ($mode)"
    fi
    if cmp -s -- "$source" "$destination"; then
        log "System policy unchanged: $destination"
        return
    fi
    # Preserve the first pre-existing object; never replace it on update.
    if [[ -f "$destination" && ! -e "$original" ]]; then
        run sudo cp -a -- "$destination" "$original"
    fi
    run sudo install -d -m 755 -- "$(dirname "$destination")"
    # Stage a root-owned regular file beside the destination; reject an
    # unexpected pre-existing staging path and use atomic replacement.
    local staged="$destination.debianconfigs-new"
    path_validate_regular_file "$staged"
    [[ ! -e "$staged" ]] || die "Unexpected system policy staging file: $staged"
    run sudo install -o root -g root -m "$mode" -- "$source" "$staged"
    run sudo mv -T -- "$staged" "$destination"
    log "Installed system policy: $destination"
}

power_policy_install()
(
    local templates="$REPO_DIR/installer/power"
    local bluez="$POWER_ETC/bluetooth/main.conf"
    local lid="$POWER_ETC/systemd/logind.conf.d/90-debianconfigs-lid.conf"
    local unit="$POWER_ETC/systemd/system/debianconfigs-bluetooth-ready.service"
    local tmp path

    # No system changes in configs-only, packages-only or rollback.
    if [[ "$MODE" != full && "$MODE" != update ]]; then return 0; fi
    if (( DRY_RUN )); then
        log "Would install system-wide lid suspend policy and Bluetooth boot preparation; no live service restart."
        return 0
    fi
    # Validate all destinations before any privileged write.
    for path in "$lid" "$unit" "$bluez"; do
        path_validate_regular_file "$path"
        path_validate_regular_file "$path.debianconfigs-original"
        path_validate_regular_file "$path.debianconfigs-new"
        [[ ! -e "$path.debianconfigs-new" ]] || die "Unexpected system policy staging path: $path"
    done
    [[ -f "$bluez" ]] || die "BlueZ configuration is missing; install required packages first."
    tmp=$(mktemp)
    trap 'rm -f -- "$tmp"' EXIT
    python3 "$templates/bluez-policy.py" "$bluez" > "$tmp" ||
        die "BlueZ configuration requires manual review."
    power_policy_copy "$tmp" "$bluez"
    power_policy_copy "$templates/90-debianconfigs-lid.conf" "$lid"
    power_policy_copy "$templates/debianconfigs-bluetooth-ready.service" "$unit"
    run sudo systemctl daemon-reload
    run sudo systemctl enable debianconfigs-bluetooth-ready.service
    log "System policy installed; applies fully on next reboot. Existing Bluetooth/logind/display-manager processes not restarted."
)

# Standalone provisioning for an existing Stowed installation. Run as the
# normal user, with sudo only for the specific fixed system destinations.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -Eeuo pipefail
    (( EUID != 0 )) || { echo "Run as your normal user, not root." >&2; exit 1; }
    REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
    MODE=full
    case "${1:---dry-run}" in
        --dry-run) DRY_RUN=1 ;;
        --apply) [[ $# == 1 ]] || exit 2; DRY_RUN=0 ;;
        *) echo "Usage: bash installer/power-policy.sh [--dry-run|--apply]" >&2; exit 2 ;;
    esac
    log() { printf '[INFO] %s\n' "$*"; }
    die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
    run() {
        if (( DRY_RUN )); then printf '[DRY-RUN]'; printf ' %q' "$@"; printf '\n'
        else "$@"; fi
    }
    source "$REPO_DIR/installer/path-safety.sh"
    power_policy_install
fi
