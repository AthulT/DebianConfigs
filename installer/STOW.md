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

Run as the normal user. The desktop should already match the repository:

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
update to the projection (the final installer integration will automate this).
Don't edit the live file-level links with editors or atomic save commands that
replace symlinks; edit the canonical repository paths instead.

Commit the generated relative symlinks in `stow/desktop/` along with the
installer changes at the project's final commit. Do not use `git add` on
unrelated local state or temporary staging paths.

## Interim installer limitations

The current v0.2.0 copy-based installer deliberately refuses symlink destinations.
Do not run a real configuration installation or update until the Stow-aware
installer integration is complete. A manual `--rollback` can restore the most
recent verified installation snapshot back to copied configurations (which is
the pre-migration snapshot immediately after a successful migration). Do not
remove the projection while links are active. If automatic recovery fails,
retain the printed exact backup and staging paths and inspect them before
retrying.

The migration does not undo package or service enablement changes and does not
guarantee atomic recovery across a power loss, hard termination or concurrent
external filesystem changes.
