# GNU Stow desktop migration

The canonical configuration files remain under `configs/`. The generated
package `stow/desktop/` contains relative symbolic links only, plus its local
ignore file. GNU Stow places the corresponding relative links under
`$XDG_CONFIG_HOME` (normally `~/.config`).

The package is deliberately restricted to:

- Whole directories: hypr, waybar, rofi, swaync, swayosd and themes.
- Kitty entries other than the repository's `Wallpapers` asset directory.
- Two individual systemd user drop-ins: SwayNC and Hyprpolkitagent.

The live Kitty and systemd parent directories remain ordinary directories.
Local Kitty wallpapers, local hardware settings, unrelated systemd files, i3,
Sway, fonts, personal settings and the installed wallpapers are not migrated.
There is no `--adopt` and no copying of live changes into Git.

## First migration

Run as the normal user. For a first installation or routine reconciliation, use `./install.sh --configs-only`.
The optional dedicated migration below is for an existing copied desktop
that already matches the repository:

```bash
bash installer/tests/test-stow-migration.sh
bash installer/stow-migrate.sh --apply
bash installer/stow-migrate.sh --verify
git status --short
```

The test uses the installed GNU Stow against disposable targets. The migration
checks the copied configuration, tests Stow install/restow/delete in a sandbox,
creates a versioned verified pre-migration snapshot with the existing backup
module, moves copied objects aside, stows and verifies all selected paths, and
reloads user systemd and an active Hyprland session. It attempts restoration
from that exact snapshot on failure. Temporary moved copies are removed after
successful verification or successful recovery. The normal verified installer
snapshot is retained. An advisory installer lock prevents parallel installer
and migration runs. Do not edit the managed files while migration is active.

The optional `--test` operation generates the projection and performs the Stow
sandbox check, but does not touch the live configuration. `--apply` on an
already migrated and verified desktop is a no-op.

## Daily workflow

Edit the canonical file in the Git repository, for example:

```bash
cd ~/DebianConfigs
# Edit configs/hypr/modules/keybindings.lua, configs/waybar/style.css, etc.
hyprctl reload
```

There is no copy-back step. The six whole-directory links expose existing files
and new files immediately. Kitty top-level additions/removals need a corresponding
update to the projection; run `./install.sh --configs-only` to reconcile them.
Don't edit the live file-level links with editors or atomic save commands that
replace symlinks; edit the canonical repository paths instead.

The projection is generated, not a second source of truth. Commit
`stow/.gitignore` rather than the generated `stow/desktop/` directory.
If the generated package was previously added to Git, remove only its
index entries with `git rm -r --cached -- stow/desktop` (which leaves the
working files and live links intact). Do not stage local state or backups.

## Installer integration

Since version 1.0.0 the installer uses Stow in full, config-only and update installations.
A dry-run previews the allowlist without writing, an installation creates
a verified snapshot before replacing copied configs, and repeated
deployment verifies existing links without recopying them. Only obsolete
Kitty links owned by this exact package are pruned. Unrelated Kitty files
and systemd drop-ins remain untouched.

Rollback restores the snapshot's copied files or symlink topology, not
Git-tracked contents behind links. An older link may become dangling if its
canonical file was removed; see INTEGRATION.md for the recovery boundary.
The initial pre-migration snapshot remains available. Do not remove
the projection while live links are active.

The migration does not undo package or service enablement changes and does not
guarantee atomic recovery across a power loss, hard termination or concurrent
external filesystem changes.

The obsolete standalone copy-based systemd deployment module has been
removed. Both managed drop-ins are now deployed and verified through Stow.
