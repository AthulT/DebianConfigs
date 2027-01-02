# Installer integration — 1.1.0

This release uses GNU Stow for all seven desktop configurations and the two
individual systemd user drop-ins. The canonical files remain in `configs/`;
the generated relative-link package is `stow/desktop/`. Hardware settings,
personal settings, all repository fonts and the two wallpapers remain local
assets. Kitty retains its existing theme and `debian_dune.png`.
Legacy i3 and Sway are outside the managed scope.

## Verification on the target Debian Forky/Sid machine

From the repository root:

```bash
bash installer/tests/run-all.sh
./install.sh --configs-only --dry-run
./install.sh --dry-run
git diff --check
```

The regression suites are sandboxed or mock privileged operations. The assets suite
uses the real repository's fonts and wallpapers. The full pipeline suite uses
a small artificial fixture and intercepts APT, systemctl and remote Git calls.
It exercises the deployed shell functions, not a second installer implementation.

## Installation

```bash
./install.sh --help
./install.sh --configs-only
./install.sh
./install.sh --update
./install.sh --rollback
```

Choose the appropriate mode, not all commands in succession. Run as the normal
user. Full installation installs missing manifest packages, snapshots managed
files, detects hardware, stows and validates configurations/drop-ins, installs assets,
and sets up services. Config-only mode skips package and service enablement but
reloads user systemd unit definitions when a manager is available. The installer
does not force a restart of the graphical session; log out and back in after a
successful deployment. Use `--yes` for explicitly confirmed noninteractive use.
Full and update modes conditionally provision greetd + tuigreet after desktop
validation and the user-file transaction succeeds. The existing display manager,
active graphical sessions and i3/Sway configurations are preserved. See
[GREETD.md](GREETD.md) for the separate system-wide scope and recovery procedure.

After this version is committed and pushed, a fresh machine can download just
the raw `install.sh` from the repository and execute it. It clones the repository
if absent. The standalone dry-run avoids downloading or modifying files, so it
cannot inspect an absent repository. Real installation requires working sudo,
network access and Debian Forky/Sid APT repositories. If Git is absent, full and
packages-only modes install Git and CA certificates via APT. Do not pipe
unreviewed scripts into a root shell.

## Backups and recovery

Snapshots are stored in `$XDG_STATE_HOME/debianconfigs/backups` (default
`~/.local/state/debianconfigs/backups`). Logs and an advisory lock are in the
same state tree. Version 1 snapshots contain the complete managed-path manifest,
nanosecond UTC timestamps, SHA-256 inventory and inventory digest. Recursive
inventory records regular file contents, sizes and permissions, directory
permissions, and symlink targets without following the symlinks. Special
filesystem objects are refused. This detects accidental corruption, not an
attacker who can rewrite and re-seal the snapshot. Old unversioned snapshots are
not automatically restored; they remain on disk for manual recovery.

A rollback validates the entire snapshot and the exact managed path scope before
changing anything. Replacement objects are staged beside their destinations;
existing objects are moved aside rather than deleted first. Failure during the
replacement phase attempts to undo all replacements. Explicit rollback creates
a pre-rollback safety snapshot first; automatic recovery on failed installation
uses the exact pre-installation snapshot. A failed operation retains its log
and backup even when managed-file recovery succeeds.

Package installation, Git pulls, service enablement/activation, greetd setup, and arbitrary
changes outside the 14 managed paths are **not** rolled back. Font cache and user
systemd definitions are refreshed after restoration if available. A successful
rollback does not restart graphical applications. No filesystem transaction is
guaranteed across power loss, SIGKILL, disk failure, changing mount points or
concurrent edits by other processes. The installer lock only coordinates
installer instances; avoid editing managed files during installation. In a
failed recovery, retain all snapshots and any reported staging directories.
The verified snapshot contains file contents and symlinks, not a full machine
image. Do not remove the state backups until satisfied with the installation.

`--update` uses fast-forward-only Git pull and refuses a dirty repository.
Dry-run with a clean existing repository inspects the checked-out version; it
does not fetch or predict incoming remote changes. Updates snapshot the
managed filesystem before pulling and log the old Git revision. A real update
requires a clean checkout. Existing owned Stow links are retained, and new or
removed top-level Kitty entries are reconciled. Foreign symlinks and unsafe
parent paths are refused. The generated projection is ignored by Git.

**Stow rollback boundary:** snapshots preserve the link itself, not the
contents behind it. Rollback restores copied files, local assets and symlink
topology; it does not revert canonical Git files or reconstruct removed
repository entries. After a successful Git update, links from an older
snapshot may be dangling if a canonical file was removed. Use the logged
Git revision to recover repository contents deliberately, then run
`./install.sh --configs-only` to reconcile links. Automatic deployment
recovery restores the previous projection if it was replaced during that
transaction; Git is still never reset automatically.

## Limitations of the integration verification

The live Debian Forky installation and Stow integration have been tested on
the maintainer's machine. Final live desktop regression passed. Clean VM installation testing has been deferred. The orchestration tests
mock OS/platform changes and may use a Lua invocation stub only when Lua is
absent on the test host. The actual installer always requires real Lua syntax
validation before deploying.

## Backup housekeeping

See [the backup cleanup guide](../docs/HYPRLAND.md#local-backup-cleanup).

## Theme preference

Configuration modes validate the bundled catalogue, choose a profile only
when needed, and provision local preference links and the user command.
The preference is restored if the installer transaction fails; the fixed
backup manifest schema remains unchanged. Manual rollback preserves the
preference. Optional GTK/Firefox links are not installed automatically.
Fresh greetd
provisioning follows the selected desktop palette, and explicit sudo-backed
updates are separate from the user configuration transaction. Existing login
managers are not modified. See
[docs/THEMES.md](../docs/THEMES.md).
