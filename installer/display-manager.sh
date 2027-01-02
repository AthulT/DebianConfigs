#!/usr/bin/env bash
# Conditional greetd/tuigreet setup. Never take over an existing DM.
# System paths are fixed in production; tests source and override these locally.
DM_PROVISION=0
DM_ETC=/etc
DM_SHARE=/usr/share
DM_BIN=/usr/bin
DM_CACHE=/var/cache/tuigreet
DM_HELPER=/usr/local/libexec/debianconfigs-tuigreet-theme

# Return success also when state cannot be determined: preserve conservatively.
display_manager_present()
{
    local state inventory path status session sessions
    for path in "$DM_ETC/X11/default-display-manager" \
                "$DM_ETC/systemd/system/display-manager.service" \
                "$DM_ETC/systemd/system/greetd.service" \
                "$DM_ETC/lightdm" "$DM_ETC/greetd"; do
        if [[ -e "$path" || -L "$path" ]]; then return 0; fi
    done

    state=$(systemctl show display-manager.service -p LoadState --value 2>/dev/null) || true
    [[ "$state" == not-found ]] || return 0
    state=$(systemctl show greetd.service -p LoadState --value 2>/dev/null) || true
    [[ "$state" == not-found ]] || return 0

    inventory=$(dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\t${Provides}\n' 2>/dev/null) ||
        return 0
    status=$(awk -F '\t' '
        $1 !~ /^un/ && $2 ~ /^(lightdm|gdm3|gdm|sddm|plasma-login-manager|greetd|tuigreet|xdm|lxdm|slim|ly|nodm|wdm|entrance|emptty|lemurs)(:.*)?$/ {found=1}
        $1 !~ /^un/ && $3 ~ /(^|,[[:space:]]*)x-display-manager([[:space:](,]|$)/ {found=1}
        END {print found ? "present" : "absent"}
    ' <<< "$inventory") || return 0
    [[ "$status" == absent ]] || return 0

    # A compositor launched from another TTY must also be preserved.
    sessions=$(loginctl list-sessions --no-legend --no-pager 2>/dev/null) || return 0
    while read -r session _; do
        [[ -n "$session" ]] || continue
        status=$(loginctl show-session "$session" -p Type --value 2>/dev/null) || return 0
        case "$status" in wayland|x11) return 0 ;; esac
    done <<< "$sessions"
    return 1
}

display_manager_plan()
{
    DM_PROVISION=0
    case "$MODE" in full|update) ;; *) return 0 ;; esac
    if [[ "${XDG_SESSION_TYPE:-}" == wayland || "${XDG_SESSION_TYPE:-}" == x11 ||
          -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ]] ||
        display_manager_present; then
        log "Existing graphical login/session detected (or state uncertain); preserving it."
        return 0
    fi
    DM_PROVISION=1
    log "No display manager detected. greetd + tuigreet planned after desktop validation."
}

display_manager_validate_template()
{
    local source="$1"
    path_validate_regular_file "$source"
    [[ -f "$source" ]] || die "Missing greetd template: $source"
    if (( DRY_RUN )) && ! command -v python3 >/dev/null 2>&1; then
        warn "TOML validation deferred until python3 is installed."
        return 0
    fi
    # No automatic login, privileged greeter or arbitrary greetd configuration.
    python3 - "$source" <<'PY' || die "Invalid greetd/tuigreet template."
import shlex
import sys
import tomllib

def require(condition):
    if not condition:
        raise SystemExit("Unsafe greetd configuration template")

with open(sys.argv[1], "rb") as f:
    data = tomllib.load(f)
require(set(data) == {"terminal", "default_session"})
require(data["terminal"] == {"vt": 7})
session = data["default_session"]
require(set(session) == {"user", "command"})
require(session["user"] == "_greetd")
argv = shlex.split(session["command"])
require(bool(argv) and argv[0] == "/usr/bin/tuigreet")
require("--cmd" in argv and argv[-1] != "--cmd" and
        argv[argv.index("--cmd") + 1] == "/usr/bin/start-hyprland")
require(not any(arg in argv for arg in ("--debug", "-d", "--mock")))
PY
}

display_manager_configure()
{
    local source="${1:-$REPO_DIR/installer/greetd/config.toml}"
    local helper="$REPO_DIR/installer/greetd/theme.py"
    local dest="$DM_ETC/greetd/config.toml"
    local original="$dest.debianconfigs-original"
    local staging="$dest.debianconfigs-new"
    local state fragment selected target checksum actual group

    # Debian's maintainer scripts select greetd only if no competing manager
    # was present. Never force a different selection or overwrite a mask.
    [[ -r "$DM_ETC/X11/default-display-manager" ]] ||
        die "greetd packages installed but no default manager selected. See installer/GREETD.md."
    selected=$(cat "$DM_ETC/X11/default-display-manager")
    case "$selected" in
        greetd|/usr/sbin/greetd|/usr/bin/greetd) ;;
        *) die "Another display manager is selected; leaving it unchanged." ;;
    esac
    state=$(systemctl show display-manager.service -p LoadState --value 2>/dev/null) || true
    case "$state" in
        loaded)
            fragment=$(systemctl show display-manager.service -p FragmentPath --value 2>/dev/null) ||
                die "Cannot determine selected display manager unit."
            [[ "${fragment##*/}" == greetd.service ]] ||
                die "Another display-manager unit is selected; leaving it unchanged."
            ;;
        not-found) ;;
        *) die "Display manager unit state is unsafe or uncertain: $state" ;;
    esac
    state=$(systemctl show greetd.service -p LoadState --value 2>/dev/null) || true
    [[ "$state" == loaded ]] || die "greetd unit unavailable or masked: $state"

    [[ -r "$DM_SHARE/wayland-sessions/hyprland.desktop" &&
       -x "$DM_BIN/start-hyprland" && -x "$DM_BIN/tuigreet" ]] ||
        die "Hyprland session entry or login executable missing."
    group=$(id -gn _greetd) || die "Debian greeter account _greetd missing."

    display_manager_validate_template "$source"
    path_validate_regular_file "$dest"
    path_validate_regular_file "$original"
    path_validate_regular_file "$staging"
    path_validate_directory "$DM_CACHE"
    path_validate_regular_file "$helper"
    [[ -f "$helper" ]] || die "Missing greeter theme helper."
    path_validate_regular_file "$DM_HELPER"
    if [[ -e "$DM_HELPER" ]]; then
        cmp -s -- "$helper" "$DM_HELPER" ||
            die "Existing unmanaged greeter theme helper; not overwriting."
        [[ "$(stat -c '%u:%g:%a' -- "$DM_HELPER")" == "0:0:755" ]] ||
            die "Existing greeter theme helper has unsafe ownership or mode."
    fi

    if ! cmp -s -- "$source" "$dest"; then
        # Only replace the pristine Debian conffile installed in this stage.
        # If package conventions change, refuse rather than guess.
        [[ -f "$dest" && ! -e "$original" && ! -e "$staging" ]] ||
            die "Unexpected greetd configuration or existing recovery file; not overwriting."
        checksum=$(dpkg-query -W -f='${Conffiles}\n' greetd |
            awk '$1 == "/etc/greetd/config.toml" {print $2}')
        actual=$(md5sum -- "$dest")
        [[ "$checksum" =~ ^[[:xdigit:]]{32}$ && "${actual%% *}" == "$checksum" ]] ||
            die "greetd configuration does not match the Debian conffile; not overwriting."
        run sudo cp -a -- "$dest" "$original"
        run sudo install -o root -g root -m 644 -- "$source" "$staging"
        run sudo mv -T -- "$staging" "$dest"
        log "Installed tuigreet configuration; original Debian conffile retained: $original"
    else
        log "greetd configuration already matches."
    fi

    # Install the root-owned helper only for this fresh greetd setup.
    # Users may explicitly choose system-wide colours without executing
    # mutable repository code as root or restarting a display manager.
    if [[ ! -e "$DM_HELPER" ]]; then
        if [[ ! -d "${DM_HELPER%/*}" ]]; then
            run sudo install -d -o root -g root -m 755 -- "${DM_HELPER%/*}"
        fi
        run sudo install -o root -g root -m 755 -- "$helper" "$DM_HELPER"
    fi

    # Cache contains username/session history, not passwords. Do not chmod or
    # chown any pre-existing cache; Debian packaging may already create it.
    if [[ ! -e "$DM_CACHE" ]]; then
        run sudo install -d -o _greetd -g "$group" -m 700 -- "$DM_CACHE"
    elif [[ "$(stat -c %U -- "$DM_CACHE")" != _greetd ]]; then
        warn "Existing tuigreet cache ownership retained; remembering sessions may not work."
    fi

    # Keep the vendor PAM stack and systemd service. Never force a switch,
    # restart a live login service or replace a custom boot target.
    run sudo systemctl enable greetd.service ||
        die "Could not enable greetd. See installer/GREETD.md."
    target=$(systemctl get-default) || die "Cannot inspect boot target."
    case "$target" in
        graphical.target) log "Graphical boot target already selected." ;;
        multi-user.target)
            run sudo systemctl set-default graphical.target ||
                die "Could not select graphical boot target."
            ;;
        *) warn "Custom boot target retained: $target" ;;
    esac
    log "greetd + tuigreet configured. Reboot when ready."
}

display_manager_install()
{
    (( DM_PROVISION )) || return 0
    # Base packages may have pulled in another DM; recheck first.
    if display_manager_present; then
        log "A display manager is now present; preserving it."
        return 0
    fi

    display_manager_validate_template "$REPO_DIR/installer/greetd/config.toml"
    local chosen="${THEME_CHOSEN:-${THEME_REQUEST:-mocha}}" rendered
    # Validate the intended palette before the package install (and in dry-run).
    # On a minimal bootstrap dry-run, Python may not yet be installed.
    if command -v python3 >/dev/null 2>&1; then
        python3 "$REPO_DIR/installer/greetd/theme.py" render "$chosen"             "$REPO_DIR/installer/greetd/config.toml" >/dev/null ||
            die "Cannot render selected greeter theme."
    fi
    local PACKAGE_MANIFEST="$REPO_DIR/installer/greetd/packages.txt"
    packages_install reuse-metadata
    if (( DRY_RUN )); then
        log "Would configure new greetd with tuigreet ($chosen theme), Hyprland default and graphical boot. No restart."
        return 0
    fi
    (
        rendered=$(mktemp)
        trap 'rm -f -- "$rendered"' EXIT
        python3 "$REPO_DIR/installer/greetd/theme.py" render "$chosen"             "$REPO_DIR/installer/greetd/config.toml" > "$rendered" ||
            die "Cannot render selected greeter theme."
        display_manager_configure "$rendered"
    )
}
