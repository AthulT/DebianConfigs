# DebianConfigs — Hyprland desktop

A modular, repository-managed Hyprland setup for Debian Forky/Sid. The tested
desktop baseline is Hyprland 0.57.2. Installer v1.0.0 passed live desktop
and regression testing. v1.1.0 adds conditional greetd + tuigreet provisioning.
Fresh VM installation and actual greetd boot testing remain deferred.

## What is included

- Modular Hyprland Lua configuration and a reproducible consolidated Lua file.
- Hypridle, Hyprlock, Hyprpaper, Hyprlauncher and the Hyprland polkit agent.
- Waybar with compact horizontal pills, a clickable centre clock and notification
  bell; the native SwayNC control centre contains the calendar and notifications.
- Rofi Wi-Fi, Bluetooth and display menus, NetworkManager applet, SwayOSD,
  Kitty (existing terminal theme), Nemo and screenshot/clipboard integration.
- Portable display, brightness and CPU sensor detection with optional machine
  overrides. Normal CPU temperature is green; critical temperature is red.
- PipeWire/WirePlumber audio, desktop portals and session-aware user service
  startup; existing display managers and unrelated desktop services are preserved.
- On a fresh machine without a display manager, greetd + tuigreet provides a
  lightweight terminal login, with Hyprland as the initial desktop session.
- All repository TTF/OTF fonts (41 at the tested baseline), Debian Noto
  packages including Malayalam support, Font Awesome, Nerd Fonts and wallpapers.

Legacy i3 and Sway configurations are retained and are outside the installer
scope. This is a desktop configuration installer, not an operating-system installer.

## Installation

Use an ordinary user account with working sudo, internet access and Debian
Forky/Sid APT sources. On a working Debian system:

```bash
git clone https://github.com/AthulT/DebianConfigs.git ~/DebianConfigs
cd ~/DebianConfigs
./install.sh --dry-run
./install.sh
```

If Git is unavailable, install Git and CA certificates first, or download
the standalone installer from the repository after the release is pushed:

```bash
curl -fL https://raw.githubusercontent.com/AthulT/DebianConfigs/main/install.sh -o install.sh
# Read and review install.sh before executing it.
bash install.sh --dry-run
bash install.sh
```

The standalone installer clones the repository when absent. Existing
repositories are reused unless `--update` is requested. The initial standalone
dry-run does not clone, install packages or create state. Never run the entire
installer under sudo. APT may request sudo for selected system operations.

If a display manager already exists, log out and choose Hyprland from it.
The installer never replaces an existing display manager or changes its default
session. On a fresh console-only installation, full installation (or update)
installs Debian's greetd and tuigreet after validating the desktop, enables
greetd, and selects graphical boot if the previous default was multi-user.target.
Reboot when ready; the login screen defaults to Hyprland, remembers successful
per-user choices and offers installed sessions via F3. The theme uses an ANSI
approximation of Mocha; the Dune image remains the desktop/lock-screen wallpaper,
not a terminal-greeter background. See [login manager setup](../installer/GREETD.md).

| Mode | Purpose |
| --- | --- |
| `./install.sh` | Install packages, configuration links, assets, services and conditional login manager |
| `./install.sh --packages-only` | Install/reconcile dependencies without deploying configs |
| `./install.sh --configs-only` | Reconcile links, hardware file, fonts, wallpapers and user drop-ins |
| `./install.sh --update` | Snapshot, fast-forward Git pull, reconcile packages/configs |
| `./install.sh --rollback` | Restore the latest verified installation snapshot |
| `--dry-run` | Preview without making managed filesystem changes |
| `--yes` | Noninteractive confirmation for the selected installation operation |

Package names live in [installer/packages.txt](../installer/packages.txt).
Optional applications and hardware-specific packages are commented out.
Fresh login-manager packages are in [installer/greetd/packages.txt](../installer/greetd/packages.txt);
packages-only and configs-only deliberately do not provision a login manager.

## Repository layout and configuration workflow

```text
DebianConfigs/
  install.sh
  installer/                  Installer modules, documentation and tests
    greetd/                   Fresh-install package manifest and system config
  configs/
    hypr/                     Main Lua entry point, modules, scripts, themes
    waybar/                   JSONC modules, stylesheet, notification listener
    kitty/                    Terminal settings and wallpaper assets
    rofi/                     Menus and styling
    swaync/                   Native calendar and notification centre
    swayosd/                  On-screen display
    themes/                   Shared theme assets
    systemd/user/             Two Hyprland-specific service drop-ins
  fonts/                      All repository font files
  Picutres/Wallpapers/        Existing repository spelling; desktop wallpaper source
  stow/
    .gitignore                Generated package exclusion
    desktop/                  Generated relative-link projection (not tracked)
```

Edit canonical files in `configs/`. The installer uses GNU Stow to link six
whole directories, selected Kitty entries and two systemd drop-ins under
`~/.config` (or `$XDG_CONFIG_HOME`). Kitty and systemd parent directories are
ordinary directories so unrelated files remain local. There is no copy-back
step and no `stow --adopt`. Do not manually delete `stow/desktop/` while
the desktop depends on its links. A new clone recreates the projection.

```bash
cd ~/DebianConfigs
bash installer/stow-migrate.sh --verify
# Edit configs/hypr/modules/keybindings.lua or another canonical file.
hyprctl reload
hyprctl configerrors
# Reconcile new/removed top-level Kitty entries or install changed assets:
./install.sh --configs-only
```

The active Hyprland entry point remains `configs/hypr/hyprland.lua`. The
consolidated file is an alternative, not a second independently edited source.
Regenerate it from the canonical modules:

```bash
HYPR_CONFIG_DIR="$PWD/configs/hypr" bash configs/hypr/scripts/consolidate-config.sh
luac5.4 -p configs/hypr/hyprland.consolidated.lua
```

See [Stow details](../installer/STOW.md) and
[installer implementation and recovery](../installer/INTEGRATION.md).

## Keybindings and desktop controls

The authoritative keybindings are in
[`configs/hypr/modules/keybindings.lua`](../configs/hypr/modules/keybindings.lua),
[`modules/workspaces.lua`](../configs/hypr/modules/workspaces.lua) and the related
group, screenshot, resize and display modules. View active bindings in Hyprland:

```bash
hyprctl -j binds | jq -r '.[] | [.modmask, .key, .dispatcher, (.description // "")] | @tsv'
```

The first column is the modifier mask reported by Hyprland. The Lua modules
show the human-readable modifier combinations and configured commands.
Hardware brightness/media keys use the configured helper scripts.
Rofi menus use single-click selection.

In Waybar, left-click the clock or bell to toggle the native SwayNC centre.
The calendar is above the notification list; right-click toggles DND.
The bell is hidden when history is empty. A new notification while the centre
is closed displays a dot; opening clears that dot without clearing history.
Arrivals while the centre is open are marked seen. Clearing all notifications
hides the bell again. The existing popup notifications remain on the right.
See [notification implementation and its count-only limitations](../installer/WAYBAR-CENTRE.md).

## Dynamic numbered workspaces and multiple displays

The native Hyprland Lua workspace manager allocates IDs 1–10 across enabled,
independent outputs. The internal laptop output is primary (using the local
`INTERNAL_OUTPUT` override where available, otherwise eDP/LVDS/DSI detection).
If absent or disabled, the leftmost external output is primary. Remaining
outputs are sorted by logical x, then y, then connector name. Mirrored outputs
do not get separate ranges; DPMS never changes workspace assignment.

| Independent outputs | Allocation in display order |
| --- | --- |
| 1 | 1–10 |
| 2 | 1–5 / 6–10 |
| 3 | 1–4 / 5–7 / 8–10 |
| 4 | 1–3 / 4–6 / 7–8 / 9–10 |
| 5 | 1–2 / 3–4 / 5–6 / 7–8 / 9–10 |

In general each output gets `10 // n` numbers and the first `10 % n`
outputs get one extra. Beyond ten outputs, extra outputs are unrestricted;
named, special and numbered workspaces outside 1–10 are never moved by this
policy. The display projection menu and wdisplays continue to manage output
resolution, scale and mirroring as before. Selecting a projection mode
accepts a successful change immediately, without a Keep/Revert dialogue.
Failed or timed-out applications still restore the default configuration.
The manual External screen only option is hidden by default. To expose it,
set `SHOW_EXTERNAL_ONLY=1` in `configs/hypr/scripts/display-menu.sh`.
Automatic external-display use after closed-lid wake is unaffected.

- **Super+1–0:** focus the assigned monitor and workspace, including empty ones.
- **Super+Shift+1–0:** move the focused window and follow it.
- **Super+N/P** and **Super+scroll:** cycle occupied workspaces within the
  focused monitor's assigned range; **Super+Shift+N** moves and follows.
- Closing the last window of the focused workspace returns to the most
  recently focused **occupied** workspace assigned to that same monitor.
  If none was previously visited, use its lowest occupied workspace; if
  there is no local occupied workspace, stay on the now-empty one. Closing
  background windows, leaving the workspace during a close, or deliberately
  selecting an empty workspace does not steal focus. Close and destroy events
  request a fresh, coalesced 100 ms native one-shot check of the focused
  workspace. A fired one-shot is never rearmed: on Hyprland 0.57.2 the
  enable/timeout setters do not restart an expired timer. The existing
  750 ms topology watchdog provides fallback for delayed unmaps or missed
  events, with no additional repeating timer. Stable ticks read occupancy
  without enumerating windows or writing history to disk. A window moved
  to another workspace is not classified as a close when the move event or
  mapped window identity is available.
  The ten-number focus history survives configuration reloads and theme
  switches in the same compositor instance via
  `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/debianconfigs-workspace-history`.
  It is runtime-only, not a Git-managed file, and a new compositor instance
  starts with independent history. If the runtime file is unavailable, the
  manager still works with in-memory history.
- Dock/undock, display reordering, mirror/extend, and reload reconcile the
  bindings using fresh, debounced native one-shots. Existing workspaces move as whole
  units, preserving IDs, apps and groups. The focus present when reconciliation
  begins is restored where possible; Hyprland may itself change focus when an
  output physically disappears before the Lua callback runs.
- The existing native three-finger workspace gesture, application rules, and
  compositor focus-follows-mouse settings are unchanged. Numbered workspaces
  created or moved outside their assignment are reconciled automatically.

Waybar has one native module per numbered workspace, with the original icons
and Malayalam labels. The active/visible states both show the full label and
use matching styling, including the visible workspace on an unfocused output.
Inactive occupied workspaces show the short icon. No persistent empty
workspaces are created. Waybar's empty selected native button is visually
collapsed via GTK CSS (not removed from Waybar's internal widget list).

The Stow package already projects the entire canonical Hyprland and Waybar
trees; the new Lua policy is automatically included in a fresh installation.
No new package, service or machine-local setting is required. The consolidated
Lua configuration embeds the same module. Run:

```bash
bash installer/tests/test-workspaces.sh
python3 installer/tests/verify-workspaces.py
```

The first command tests allocation and native Lua callbacks against an isolated
fake compositor, verifies the Waybar configuration and checks the regenerated
consolidated file. The second is read-only and requires the actual Hyprland
session; wait for monitor detection to settle first. It verifies all ten
monitor rules plus existing and visible workspaces against the connected layout.
If rules are not exposed in the expected JSON form, inspect
`hyprctl -j workspacerules` before making any change. Repeat after unplugging,
reconnecting, switching projection modes, and reloading. Physically exercise
cross-monitor keybindings, mouse focus, Waybar clicking, closing the last
window after visiting a different occupied workspace, and repeating that test
after a checked reload as final checks;
mock tests do not test compositor rendering or actual monitor hardware.

## Machine-local settings and assets

The installer creates `${XDG_CONFIG_HOME:-$HOME/.config}/hypr-local/hardware.conf`
only when absent, preserving existing overrides. A value of `auto` enables
device detection where supported. Examples (edit the existing keys, not a
second copy):

| Key | Example / meaning |
| --- | --- |
| `INTERNAL_OUTPUT` | `auto`, or a connector such as `eDP-1` |
| `INTERNAL_MODE` | `preferred` or the supported monitor mode |
| `INTERNAL_SCALE` | `1` or an appropriate fractional scale |
| `INTERNAL_POSITION` | `0x0` |
| `EXTERNAL_MODE` | `preferred` |
| `EXTERNAL_SCALE` | `1` |
| `EXTERNAL_POSITION` | `auto-right` |
| `BACKLIGHT_DEVICE` | `auto` |
| `BRIGHTNESS_STEP`, `BRIGHTNESS_MIN` | `5`, `2` percent |
| `IDLE_DIM_PERCENT` | `2` percent |
| `CPU_SENSOR` | `auto` or a valid sensor input path |
| `TRACKPOINT_DEVICE`, `TOUCHPAD_DEVICE` | `auto` |

These settings are intentionally not stowed. Machine-specific files,
personal meeting URLs, avatars, private keys, SSH/VPN credentials and live
desktop state do not belong in Git. Personal meeting configuration is read
from `~/.local/share/hypr/personal/meeting-url`; keep the directory and file
private. Use your own meeting link only if desired.

Font installation copies the repository fonts into
`${XDG_DATA_HOME:-$HOME/.local/share}/fonts/DebianConfigs` and refreshes the
font cache. Other user fonts are untouched. The desktop wallpaper is
`~/Pictures/Wallpapers/dune.jpeg` (from `Picutres/Wallpapers/dune.jpg`).
Kitty uses `~/Pictures/Wallpapers/debian_dune.png` (from
`configs/kitty/Wallpapers/debian_dune.png`). Its existing theme, transparency
and mouse configuration come from the canonical Kitty files.
The Hyprlock avatar is local at `~/.local/share/hyprlock/avatar`; the installer
preserves a readable existing avatar, uses a suitable local account image,
or generates a generic fallback.

## Verification and troubleshooting

```bash
cd ~/DebianConfigs
bash installer/tests/run-all.sh
./install.sh --configs-only --dry-run
bash installer/stow-migrate.sh --verify
hyprctl configerrors
systemctl --failed --no-pager
systemctl --user --failed --no-pager
```

Use `hyprctl monitors`, `hyprctl devices`, and `brightnessctl --list` for
hardware diagnostics; use `journalctl --user -b -u swaync.service -u
hyprpolkitagent.service` for notification/authentication issues.
After a SwayNC change, use `swaync-client -R` and `swaync-client -rs`; restart
SwayNC when its window placement changes, then restart Waybar or log out/in
as appropriate. Use `notify-send "Desktop test" "Notification verification"`
to check the bell and control centre. Do not start a second notification daemon.

For a stale consolidated file, regenerate it rather than editing it manually.
If a linked configuration appears broken, verify the Stow layout before
changing it. Foreign symlinks, missing sources and unsafe permissions are
refused; correct the source/destination deliberately before retrying.
A clean Git checkout is necessary for `--update`, which uses fast-forward-only
pulls. It never silently discards local changes.

## Backups, rollback and updates

Installer state is at
`${XDG_STATE_HOME:-$HOME/.local/state}/debianconfigs/`. Versioned snapshots
are under `backups/`, logs under `logs/`. The installer verifies the complete
SHA-256 inventory before restoration. Run `./install.sh --rollback --dry-run`
before a deliberate rollback.

Git records canonical configuration history. Snapshots record the managed
filesystem objects and local assets, including original copied configurations
or symlink targets; they do not capture the bytes behind a Stow symlink.
A rollback will not undo a Git pull, package installation, service enablement,
arbitrary personal files or system-wide changes (including greetd). An old link can become dangling
if its canonical file was removed. Restore or reconcile the desired Git version
deliberately, then run `./install.sh --configs-only`.

### Local backup cleanup

```bash
bash installer/prune-backups.sh --dry-run
```

This reports verified duplicate installer snapshots and lists distinct,
invalid, legacy and manual backups. It does not modify anything. Once the
working tree is clean and its HEAD matches the GitHub main branch, run
`bash installer/prune-backups.sh --apply` to remove verified duplicate
snapshots after reviewing the plan and confirming. Use `--review` with
`--apply` to select older distinct verified snapshots or immediate child
directories of `~/.config-backups` by number. Nothing unique is selected
without an explicit choice. The most recent valid installation snapshot
and the most recent valid pre-rollback snapshot (if present) are always kept.
Invalid/unversioned installer snapshots, symlinked backup paths, unknown
filesystem objects, logs and other local files are never automatically deleted.
Review historical or machine-specific contents before selecting a distinct
backup. Git is not a backup of hardware overrides, local credentials, avatars,
personal settings or files that were never committed.

### Release checklist

- Run all regression suites using the target Debian packages.
- Reboot, verify lock/unlock, suspend/resume, displays, audio, menus, tray,
  calendar/notifications and services.
- Fresh Debian Forky VM testing including greetd login/logout: deferred.
- Review licensing/permissions for redistributed assets, especially fonts and
  wallpaper images; preserve their notices and do not assume public redistribution
  is permitted merely because an asset exists in Git.
- Review the diff, commit, push and tag only after verification.

Actual desktop screenshots can be added after this last verification; this
document deliberately does not include simulated screenshots.

### Display-mode transitions

The workspace allocator observes the logical monitor topology with a lightweight
native Lua timer in addition to the existing monitor events. This catches
native duplicate-to-extend transitions even if the compositor does not emit a
layout-change notification or the event-driven reconciliation has not settled.
It preserves the focused window and restores the assigned numbered workspace
ranges automatically. Ordinary pointer focus does not move workspaces.
This same existing 750 ms callback checks focused workspace occupancy as a
fallback; it does not start a second polling loop. To inspect state without
changing it, use `hyprctl repl 'debianconfigs_workspace_status()'`.
The most recent handled empty transition and monitor-local focus history
are reported; the command does not collect continuous logs.

Brightness uses the original laptop hardware backlight controls. External
software brightness and DDC/CI are deliberately not managed. Hyprland may
hide the mirror destination from its Wayland output registry, so independent
software brightness in duplicate mode is not reliable. Use external monitor
physical controls when necessary.

### Automatic audio routing

Audio routing is session-local and uses PipeWire through pactl. Physically
available HDMI/DisplayPort audio, Bluetooth, wired headphones and USB audio
can become the default when they appear. A disconnected HDMI sink may still
exist in PipeWire; it is excluded unless its active port is explicitly
available. Internal speakers with unknown jack availability remain usable.
The newest observed available external endpoint wins, with a deterministic
priority order when multiple devices appear in the same observation. On
startup, an already-selected available external endpoint is retained; otherwise
an available external endpoint is preferred. Disconnecting the selected
output restores the most recently available remaining external device, then
the laptop speaker or another valid endpoint. A manual selection is respected
until a new device appears or the selected endpoint disappears.

Waybar speaker controls:
- Left-click: audio selector when multiple playback devices are available;
  otherwise the original mute toggle.
- Right-click: mute/unmute the current output.
- Middle-click: microphone and Bluetooth profile selector even with one output.
- Scroll and hardware volume/mic-mute keys: unchanged, acting on current defaults.

The selector uses the same top-right Rofi dropdown theme and mouse interaction as the Bluetooth menu. For Bluetooth,
high-quality A2DP playback is preserved; choosing a headset/hands-free profile
explicitly enables bidirectional audio when supported. If the selected Bluetooth
headset exposes an available microphone, it is selected automatically, with
capture fallback when disconnected. HDMI outputs do not change the microphone.
Existing streams on the former default are requested to move; explicitly routed
streams on other devices are left alone. Volume and mute values are not reset.
A singleton helper watches PipeWire changes during the Hyprland session.
No system-wide audio rules, i3/Sway settings or display-manager files are edited.

Diagnostics: `python3 ~/.config/hypr/scripts/audio-routing.py status`,
`pactl get-default-sink`, `pactl get-default-source`.
Run `bash installer/tests/test-audio-routing.sh` for the offline audio
availability regressions, and `bash installer/tests/run-all.sh` for all suites.
The offline tests verify audio routing decisions. Actual HDMI playback and
Bluetooth profiles must also be tested with the relevant hardware connected.

### Lid close, external displays and secure lock screen

Full installations and updates install a system-wide logind drop-in that
requests suspend on lid closure, including on AC power and while docked.
In the active local Hyprland session the lid watcher holds only a low-level
lid-switch inhibitor and handles the open-to-closed edge itself: lock with
Hyprlock, confirm the compositor is locked, then request suspend. Hypridle
also waits for the genuine Wayland session lock before sleep. Manual and idle
suspend remain available; the original idle timeout and hardware brightness
controls are retained.

- With the lid open, the enabled laptop screen is the primary lock display;
  otherwise use the first available external display in left-to-right order.
- Secondary displays show black pixels while locked. In duplicate mode,
  temporarily separate mirrored outputs after the session is securely locked.
  A short transition before secondary blackout is possible.
- Closing the lid suspends even when docked. After a successful external
  keyboard/mouse wake with the lid still closed, use the external display(s)
  independently, with the first external as primary. Do not sleep again
  merely because the lid remains closed; idle timeout still applies.
- Reopening the lid while locked shows the lock on the laptop, if available.
  Restore the previous extend/duplicate (or external-only) configuration on
  authentication and lid reopen. If already unlocked, reopen restores it
  immediately. A subsequent lid close suspends again.
- If the external output disappears, retain a usable display where possible.
  The workspace allocator reconciles numbered workspaces on topology changes.

The temporary blackout uses Hyprland's CTM v2 output protocol and is not an
external brightness feature. Hyprlock and PAM remain the sole authentication
boundary. If the protocol is absent, occupied by another client, or the
display handoff fails, the native secure lock remains visible rather than
risking a black primary or weakening authentication. The watcher saves the
mode, position, scale, transform and mirror layout in the session runtime
directory; exotic per-output color/HDR options are not serialized. USB or
Bluetooth wake capability depends on firmware, hardware and kernel support.
The closed-lid wake edge policy is specific to Hyprland; other desktops use
native logind behavior.

Diagnostics: `hyprctl locked`, `systemd-inhibit --list`,
`python3 ~/.config/hypr/scripts/lid-session.py status`.
If the lock display is unexpectedly black, switch to another TTY; the
watcher releases its temporary mask when the Hyprland session is inactive.
Do not terminate Hyprlock or bypass authentication.

### Bluetooth boot policy

BlueZ is configured with `AutoEnable=false`. A boot-only systemd oneshot
orders after normal udev/rfkill startup and waits briefly for the rfkill
device and default BlueZ controller instead of relying on an early path
condition. It powers off a ready controller if necessary, then unblocks
Bluetooth (power-off may itself change rfkill state). It retries boundedly
and checks both the soft-block state and the ready controller's power state.
An absent adapter is allowed; a persistent failure on detected hardware
is reported. Very late controllers still rely on BlueZ AutoEnable=false
and the menu's explicit unblock-on-enable logic. The Bluetooth dropdown's
ON action unblocks and enables the controller. OFF powers it down without
deliberately blocking the radio. Hardware blocks must be resolved at the
device; WLAN, pairing data and audio volume are not modified.

The boot service verifies the powered-off, soft-unblocked state at
completion. Subsequent desktop or platform radio management may
soft-block Bluetooth again. This is acceptable while the controller
is powered off. The final functional requirement is that explicit ON
through the Bluetooth dropdown clears the soft block and enables the
controller, and OFF powers it down successfully.

This behavior has been verified on the development ThinkPad.
Permanent soft-unblocked state is not a requirement, and no
continuous rfkill enforcement is installed.

See [Debian system changes](SYSTEM-CHANGES.md) for the complete inventory
of copied system files, systemd activation, conditional greetd setup,
package-manager side effects and recovery boundaries.

Existing installations can preview and install the two system policies with:

```bash
bash installer/power-policy.sh --dry-run
bash installer/power-policy.sh --apply
```

Reboot to activate the policy and updated hypridle configuration. The installer
does not restart logind, Bluetooth or the display manager. Configs-only and
user rollback do not touch these root-owned files. The policy writes only
`/etc/systemd/logind.conf.d/90-debianconfigs-lid.conf`,
`/etc/systemd/system/debianconfigs-bluetooth-ready.service` and the BlueZ
`[Policy] AutoEnable` setting in `/etc/bluetooth/main.conf`. Any replaced
file is preserved once beside it as `.debianconfigs-original`. To undo root
provisioning, disable `debianconfigs-bluetooth-ready.service`, review and
restore the corresponding original files (or remove the two newly created
files if there were no originals), then reload systemd and reboot.

Run `bash installer/tests/test-lid-session.sh` and
`bash installer/tests/test-power-policy.sh` for the offline tests.
Actual lid events, monitor blackout, USB wake and Bluetooth controller startup
must be tested on hardware after reboot.

### Single-point recovery for the lid/audio/Bluetooth update

On an existing checkout, use the recovery helper **before applying this
combined patch**. Extract only its new file into a temporary directory, not
into the live checkout. With the downloaded patch path assigned to `PATCH`:

```bash
BOOTSTRAP=$(mktemp -d)
git -C "$BOOTSTRAP" init -q
git -C "$BOOTSTRAP" apply --include=installer/lid-patch-recovery.py "$PATCH"
python3 "$BOOTSTRAP/installer/lid-patch-recovery.py" apply \
    "$HOME/DebianConfigs" "$PATCH"
```

The helper checks the patch and active unlocked Hyprland session, creates
and verifies one checkpoint **before any application of the patch**, then
applies the saved patch, runs the complete test suite and Stow verifier, and
provisions the root-owned policies only if these checks pass. It does not
reboot or commit/push Git. A failed stage stops and keeps the recovery point.

The checkpoint is at
`${XDG_STATE_HOME:-$HOME/.local/state}/debianconfigs/lid-patch-recovery`.
It saves exact pre-patch bytes and permissions (including uncommitted changes)
for all repository files named in the patch; records originally absent files;
and saves the three root policy files, their possible original/staging files,
and the specific Bluetooth service enablement link. It also retains the
original patch, recovery script, checksums and read-only pre-update monitor
and radio diagnostics. The Git index, unrelated files and existing backup
snapshots are left alone. An existing checkpoint is never overwritten.

Check or restore from either Hyprland or a regular TTY as the original user:

```bash
RECOVERY="${XDG_STATE_HOME:-$HOME/.local/state}/debianconfigs/lid-patch-recovery"
python3 "$RECOVERY/restore.py" verify
python3 "$RECOVERY/restore.py" restore
```

Restore deliberately affects the saved paths only: changes made to those
paths after installing the patch are saved inside the same checkpoint in
a `before-restore-*` directory before replacement. Unrelated paths remain
untouched. The recovery script restores the original contents, permissions,
symlink or absence; removes only empty patch-created directories; reloads
systemd without restarting graphical/logind/Bluetooth processes; and verifies
the restored files. Reboot afterwards to return to the original configuration.
The checkpoint remains available even after successful restoration.

This is a scoped recovery point, not a disk image. It does not alter Git
history or index, restore volatile monitor/audio/radio runtime states or
roll back unrelated package upgrades. The pre-update diagnostics are for
manual inspection only. The normal fresh-install pipeline remains separate
and does not require this patch-migration checkpoint.

## Desktop theme selection

Choose Mocha, Dune or Hyprland during first installation, or switch with
`debian-theme dune` (Super+Ctrl+T opens the selector). See [THEMES.md](THEMES.md)
for profiles, lock screen variants, and manual verification.

## Configuration centre

Press **Super+Ctrl+C** for the theme-aware, searchable configuration dropdown.
Single-file entries open Nano inside Kitty; multi-file entries open Nemo.
**Super+Shift+C** requests a checked Hyprland reload. See
[CONFIG-CENTRE.md](CONFIG-CENTRE.md) for automatic reload coverage,
limitations, maintenance actions and reproducibility instructions.
