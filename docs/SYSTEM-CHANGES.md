# Debian system changes and ownership

This is the system-change inventory for DebianConfigs' Hyprland installer.
The Git repository is the source of truth for templates and installer logic.
It is **not** a backup of the entire Debian system. Root-owned files are
installed explicitly; they are never Stow links into a user's writable checkout.

## Installation modes

| Mode | APT packages | User desktop, assets and user systemd configuration | System service/power policy | Conditional display manager |
| --- | --- | --- | --- | --- |
| Full (default) | Yes | Yes | Yes | Yes, only if none is present |
| `--update` | Yes | Yes | Yes | Same conservative detection |
| `--packages-only` | Base manifest only | No | No | No |
| `--configs-only` | No | Yes | No | No |
| `--rollback` | No | Restore selected snapshot | No | No |
| `--dry-run` (with another mode) | Preview only | Preview only | Preview only | Preview only |

APT installs required missing packages from
[`installer/packages.txt`](../installer/packages.txt), and can install their
dependencies and run Debian package maintainer scripts. The installer uses
`apt-get --no-remove --no-install-recommends`; the package manager still owns
its own files, package databases, conffiles, triggers and service presets.
DebianConfigs does not replace Debian's package repositories or purge packages.

## Direct root-owned file changes

These are the fixed paths explicitly written by the installer, separate from
the files installed by Debian packages:

| Installed path | Operation | Git source |
| --- | --- | --- |
| `/etc/systemd/logind.conf.d/90-debianconfigs-lid.conf` | Install/update a local logind drop-in: lid closure suspends on battery, AC and when docked. | [lid template](../installer/power/90-debianconfigs-lid.conf) |
| `/etc/systemd/system/debianconfigs-bluetooth-ready.service` | Install/update and enable a boot-only oneshot; wait for rfkill and BlueZ, power off the default controller if necessary, then clear and verify Bluetooth soft blocks. | [Bluetooth unit](../installer/power/debianconfigs-bluetooth-ready.service) |
| `/etc/bluetooth/main.conf` | Set only `[Policy] AutoEnable=false`, preserving unrelated settings, comments and supported existing file permissions. | [BlueZ policy transformer](../installer/power/bluez-policy.py) |
| `/etc/greetd/config.toml` | Fresh login-manager setup: replace a verified pristine Debian conffile with native tuigreet configuration (selected ANSI colours, Hyprland default, tty7, no autologin). Later palette changes require an explicit privileged request. | [greetd template](../installer/greetd/config.toml) |
| `/usr/local/libexec/debianconfigs-tuigreet-theme` | Fresh managed greetd only: install a root-owned 0755 helper for explicit, validated palette changes. Does not restart services or change the selected manager. | [helper source](../installer/greetd/theme.py) |
| `/var/cache/tuigreet` | Fresh login-manager setup only: create if absent, mode 0700, owned by the Debian `_greetd` account; preserve an existing directory. | [display-manager module](../installer/display-manager.sh) |

The two power-policy templates and the BlueZ edit are managed by
[`installer/power-policy.sh`](../installer/power-policy.sh).
When an existing file is replaced, its first original is retained as
`<destination>.debianconfigs-original` (not overwritten on subsequent
updates). The replacement is staged beside it as
`<destination>.debianconfigs-new` and atomically moved into place; the staging
file should not remain after a successful operation. The installer refuses
unexpected symlinked paths and pre-existing staging files.

The Bluetooth unit intentionally does not disable vendor systemd-rfkill
restoration or change Wi-Fi radio state. A machine without an adapter can
complete boot; an actual failure to unblock detected Bluetooth radios is
reported. The menu also unblocks Bluetooth on explicit ON, including after
hardware or software radio state changes. A physical hard block cannot be
removed by software. BlueZ configuration is applied fully on reboot, without
restarting an existing Bluetooth or logind process during provisioning.

## Systemd activation and default boot target

[`installer/services.sh`](../installer/services.sh) manages activation
conservatively in full/update mode:

- **NetworkManager:** enable and start when safe; retain an already-running
  manager. If systemd-networkd is active or non-loopback legacy interfaces
  are configured, defer switching. Network configuration files are read, not
  rewritten.
- **Bluetooth:** enable the vendor service; start it when a controller is
  detected. Existing active services are not restarted.
- **DebianConfigs Bluetooth boot unit:** enable via systemctl; its install
  link is normally `/etc/systemd/system/multi-user.target.wants/debianconfigs-bluetooth-ready.service`.
- **AccountsService, Polkit:** retain existing package-provided activation.
  No replacement vendor unit or authentication stack is installed.

For a fresh text-console system without an existing display manager,
[`installer/display-manager.sh`](../installer/display-manager.sh) may also
install `greetd` and `tuigreet` from
[`installer/greetd/packages.txt`](../installer/greetd/packages.txt). Debian's
maintainer scripts may create or select `/etc/X11/default-display-manager`
and `/etc/systemd/system/display-manager.service`. DebianConfigs checks that
selection rather than forcing it, enables greetd, and changes the default
boot target to `graphical.target` only from `multi-user.target` (systemctl
manages the corresponding `default.target` link). Custom targets are
preserved. Existing LightDM, other display managers and graphical sessions
are not replaced; the current display manager is not restarted.

All service enablement links are created by systemctl using vendor install
metadata, not by manually editing vendor files in `/usr/lib/systemd`.

## User-scoped systemd and desktop changes

The following two drop-ins are Stowed from Git under the user's XDG config
directory (normally `~/.config`), not installed in root's `/etc`:

| User destination | Git source |
| --- | --- |
| `systemd/user/swaync.service.d/90-hyprland-session.conf` | [SwayNC drop-in](../configs/systemd/user/swaync.service.d/90-hyprland-session.conf) |
| `systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf` | [Polkit agent drop-in](../configs/systemd/user/hyprpolkitagent.service.d/90-hyprland-session.conf) |

They constrain activation to a Hyprland environment. Session startup and
shutdown cooperate with the user's systemd manager. In full/update mode the
installer enables SwayNC and hyprpolkitagent, and enables/starts
`pipewire.socket`, `pipewire-pulse.socket` and `wireplumber.service` unless
standalone PulseAudio is active. SwayNC startup is session-aware; the
authentication agent is started by Hyprland's lifecycle helper. Portals and
GNOME Keyring retain vendor activation. User enablement links are managed by
systemctl --user, not by overwriting the user's systemd directory.

The latest desktop changes are versioned in `configs/hypr` and
`configs/waybar`: balanced multi-monitor workspace allocation, monitor-local
cycling and workspace buttons, immediate extend/duplicate switching,
external-only mode hidden by default, audio dropdown and routing,
Bluetooth ON recovery, lid suspend/wake and secure single-screen lock
presentation. The lid controller uses an active-session lid-switch inhibitor
and runtime compositor state; it does not edit additional root-owned policy
files. The laptop backlight retains its normal hardware control; no
unsupported DDC/CI probing or software dimming service is installed.

The seven managed desktop configuration groups are Hyprland, Waybar, Kitty,
Rofi, SwayNC, SwayOSD and themes. Hardware-generated settings
(`hypr-local/hardware.conf`), user fonts, wallpapers and the avatar are
managed separately from Stow. Existing i3 and legacy Sway files are retained.

## Not managed by this installer

The installer does not explicitly edit `/etc/fstab`, GRUB, kernel
parameters, firmware configuration, APT source lists, PAM rules, sudoers,
network interface files, or vendor systemd unit bodies. Standard Debian
package installation may have its own effects in these locations.

Earlier machine-specific maintenance on the development ThinkPad is
separate from this repository's portable installer policy:
- the session-aware autorandr override
  (`/etc/systemd/system/autorandr.service.d/90-session-aware.conf` and
  `/usr/local/libexec/autorandr-session-check.sh`);
- the manual `/etc/fstab` correction (remove the duplicate tmpfs /tmp
  entry and order /boot before /boot/efi);
- the manual removal of unused packages/firmware (including the Sway
  package on that machine, not its repository configuration).

These were local administrative actions, not new installer-managed
templates. Do not assume they are reproduced on a fresh machine.

## Review and verification

From the checkout:

```bash
git log --oneline -- installer/power installer/power-policy.sh installer/services.sh installer/greetd installer/display-manager.sh configs/systemd/user
git diff HEAD -- installer/power installer/power-policy.sh installer/services.sh installer/greetd installer/display-manager.sh configs/systemd/user
bash installer/power-policy.sh --dry-run
bash installer/stow-migrate.sh --verify
systemctl cat debianconfigs-bluetooth-ready.service
systemd-analyze cat-config systemd/logind.conf
systemctl --failed
systemctl --user --failed
```

Compare root policy templates to their installed copies with `sudo cmp`,
and inspect the effective BlueZ policy (rather than expecting all of
main.conf to match another machine). Following a reboot, verify the boot
unit is enabled and active (exited) and the controller is powered off.
The service verifies a soft-unblocked state when it completes, but
subsequent radio management may reintroduce a soft block.

A soft block while Bluetooth is off is acceptable. Verify that explicit
ON through the desktop dropdown clears the soft block and powers on
the controller, and that OFF subsequently powers it down. A physical
hard block should be resolved at the device.

The boot service, subsequent radio state, and desktop ON/OFF behavior
were verified on the development ThinkPad. No continuous rfkill
enforcement or additional system override is required.

## Recovery and cleanup

- Normal installer `--rollback` restores the verified managed user
  snapshot; it does **not** undo APT, system service enablement, root
  policy, Git history or changes made by later commits to Stow sources.
- The scoped lid-patch recovery checkpoint (if created when migrating an
  existing installation) also preserves the original three power-policy
  destinations and the Bluetooth unit enablement link, plus the paths named
  in that migration patch. It is not a full system image and does not
  include unrelated later Git edits or package state.
- Keep the original root conffile siblings and at least one verified
  installation snapshot. To undo root policy, review the saved originals
  or determine which objects were newly created before restoring/removing
  them, disable the custom boot unit if undoing it, reload systemd and
  reboot. Review greetd recovery separately in [GREETD.md](../installer/GREETD.md).
- `bash installer/prune-backups.sh --dry-run` previews recovery-point
  cleanup. `--apply` removes only verified redundant snapshots after
  interactive confirmation. Distinct or legacy snapshots require explicit
  review. The scoped lid-patch checkpoint and root conffile siblings are
  not pruned by that tool.

See [HYPRLAND.md](HYPRLAND.md) for user-facing behavior and scoped recovery
instructions and [INTEGRATION.md](../installer/INTEGRATION.md) for installer
transactions and limitations.

Optional GTK/Firefox colours affect only user-owned symlinks when explicitly
enabled; they do not change system settings, packages, Firefox preferences,
LightDM or any login service. See [THEMES.md](THEMES.md).
