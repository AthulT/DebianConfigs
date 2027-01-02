# Fresh-install login manager — greetd + tuigreet

Installer v1.1.0 uses Debian's native `greetd` and `tuigreet` packages
when running a full installation or update on a machine without an existing
display manager or graphical session. Both packages are in Debian Forky;
no source builds, external repositories, graphical greeter or Cage are needed.

## Behaviour and protection

- Full/update installation checks existing display-manager configuration, the
  systemd alias, installed/residual display-manager packages, local graphical
  sessions and current session environment. Uncertain state is treated as an existing manager.
- Existing LightDM, greetd, SDDM, GDM and other managers are not changed,
  disabled, removed or restarted. Neither i3 nor Sway is managed.
- The package group is rechecked and installed only after successful desktop
  validation. `--packages-only`, `--configs-only` and `--rollback` do not
  provision it. Dry-run only previews; it never creates system files.
- The installer preserves Debian's PAM configuration and packaged service.
  The original, unmodified Debian greetd conffile is retained at
  `/etc/greetd/config.toml.debianconfigs-original`. A modified conffile is
  refused, and a competing display-manager selection is never forced.
- The login service is enabled, not explicitly started or restarted. Debian
  package maintainer scripts may start greetd during installation; if they do,
  it initially uses the packaged console configuration. Reboot after success.
- A custom systemd boot target is retained. The normal multi-user target is
  changed to graphical.target; graphical.target is preserved.
- greetd is a system-wide system service, not a Stow user configuration.
  Its configuration and packages are outside the 14-path user rollback scope.

## Login screen

The default session command is `/usr/bin/start-hyprland`. On the first login
enter your username and password. F3 offers installed desktop sessions from
the system's Wayland/X11 session directories. Subsequently the greeter remembers
the last successful username and session per user when the cache is writable.
X11 sessions require working Xorg/startx already installed. No session files
belonging to i3 or Sway are modified. F12 opens the power menu; available
actions depend on the existing system authorization policy.

The greeter runs on Debian's default tty7 as the package account `_greetd`.
The centred login box and date/time use an ANSI palette corresponding to the
chosen desktop theme (Mocha, Dune or Hyprland).
Actual colours depend on the Linux console. It cannot display the Dune image;
the image remains the desktop and lock-screen wallpaper. Password characters
are hidden, and no autologin, passwordless sudo or new Polkit rule is added.

Canonical template: [greetd/config.toml](greetd/config.toml).
Installed configuration: `/etc/greetd/config.toml` (root-owned, mode 0644).
The installer provisions it once from the selected profile; later updates
preserve all existing display-manager configurations. On a fresh managed
installation it also installs the root-owned 0755 helper
`/usr/local/libexec/debianconfigs-tuigreet-theme` from [greetd/theme.py](greetd/theme.py).
Only an explicit terminal command updates the system-wide palette:

```bash
debian-theme dune --greeter
debian-theme greeter
# If you want only a specific greeter palette, independent of the user desktop:
sudo /usr/local/libexec/debianconfigs-tuigreet-theme apply mocha
```

The helper validates the selected display manager and exact recognized
tuigreet command, refuses custom commands or untrusted file types and
atomically changes only the ANSI palette. It retains the original Debian
conffile backup. There is no service restart; reboot when appropriate.
Older managed greetd installations without the installed helper are preserved
rather than automatically adopting it. The root-owned helper is installed
as a copy, not a live symlink. Future updates to it require separate, explicit
privileged review; a Git pull alone never changes the installed system helper. LightDM is never changed.
Do not stow or symlink root service files into a user-owned repo.

## Fresh installation and verification

Run the standard installer as a normal user on a console-only Debian Forky
system. The ordinary commands remain unchanged:

```bash
git clone https://github.com/AthulT/DebianConfigs.git ~/DebianConfigs
cd ~/DebianConfigs
./install.sh --dry-run
./install.sh
```

On an already configured system, run only the dry-run to check preservation.
A full installation on a no-DM machine should log the conditional provision.
Before reboot, on that fresh machine:

```bash
cat /etc/X11/default-display-manager
systemctl is-enabled greetd.service
systemctl get-default
sudo cat /etc/greetd/config.toml
```

After reboot, select Hyprland and check `hyprctl configerrors`,
`systemctl --failed`, and `systemctl --user --failed`.
For diagnostic logs use `sudo journalctl -b -u greetd.service`.

If something fails, switch to another TTY (e.g. Ctrl+Alt+F3), log in and run
`start-hyprland` **as the ordinary user**, or inspect the greetd service.
A failed system-wide provisioning step does not undo the already validated
user desktop. Re-running the installer will preserve any greetd now installed.
On a fresh system only, if Debian has not selected greetd, inspect
`/etc/X11/default-display-manager` and use `sudo dpkg-reconfigure greetd`
to select it deliberately. Review the saved vendor file and installed template
before editing the system configuration. To undo the boot selection on a
machine where greetd was newly installed (not an existing display manager),
use `sudo systemctl disable greetd.service` and, if the original target
was multi-user.target, `sudo systemctl set-default multi-user.target`.
These commands affect the next boot; do not stop a running graphical session.

## Tests

```bash
bash installer/tests/test-display-manager.sh
bash installer/tests/test-installer.sh
```

The targeted regression simulates APT/package selection and root/service
operations in a temporary directory, including preservation, invalid files,
new provisioning and idempotency. Actual first boot/login/logout is a separate
test, not implied by the mocked results.

References: [Debian tuigreet package](https://packages.debian.org/forky/tuigreet),
[Debian greetd package](https://packages.debian.org/forky/greetd),
[tuigreet documentation](https://github.com/tuigreet/tuigreet),
[tuigreet man page](https://manpages.debian.org/testing/tuigreet/tuigreet.1.en.html).
