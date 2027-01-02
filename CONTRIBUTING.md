# Contributing to DebianConfigs

This guide is the maintenance workflow for the Hyprland desktop and its
installer on Debian Forky / Sid. The goal is that an approved change to
the desktop can be reproduced on a fresh machine using the Git repository,
without copying personal state or relying on undocumented manual system
changes.

Read [the desktop guide](docs/HYPRLAND.md), [the system-change inventory](docs/SYSTEM-CHANGES.md),
[Stow management](installer/STOW.md) and [installer integration and recovery](installer/INTEGRATION.md)
before changing the corresponding components. Keep the existing i3 and Sway
configurations and unrelated user/system settings outside the managed Hyprland
scope.

## 1. Understand the source of truth

Edit the canonical files under `configs/` in this repository. GNU Stow
projects these into the user's XDG configuration directory (normally
`~/.config`). Changes to existing Stowed files become visible to applications
reading them, but applications may need a reload, restart or new login to
activate those changes. An editor that atomically replaces a live file-level
symlink can break this relationship: edit repository paths instead.

| Path | Role |
| --- | --- |
| `configs/hypr/` | Modular Lua, generated consolidated Lua, desktop scripts and lock/idle configuration |
| `configs/waybar/`, `configs/kitty/`, `configs/rofi/`, `configs/swaync/`, `configs/swayosd/`, `configs/themes/` | Other managed desktop configuration |
| `configs/systemd/user/` | The individually managed user-systemd drop-ins |
| `fonts/`, `Picutres/Wallpapers/`, `configs/kitty/Wallpapers/` | Repository assets; installed separately where specified |
| `installer/packages.txt`, `installer/greetd/packages.txt` | Required Debian packages and conditional greeter packages |
| `installer/` | Deployment, hardware detection, system policies, backups, validation and tests |
| `stow/desktop/` | Generated relative-link projection; do **not** edit or commit |
| `docs/` | Desktop usage, system policy inventory and recovery guidance |

The six whole-directory Stow links expose additions and removals in their
canonical directories. Kitty entries and systemd user drop-ins are managed
individually; layout changes require reconciliation and, for new managed
paths, explicit installer support. Do not copy files back from the live
configuration or use `stow --adopt` to resolve conflicts.

Keep local hardware output (such as `~/.config/hypr-local/hardware.conf`),
generated projections, backups, runtime files, credentials, Wi-Fi secrets,
pairings and personal account data out of Git. Do not overwrite another
person's local settings, network configuration or existing display manager.

## 2. Choose the correct installation/update mode

Run installers as the normal user; the installer uses sudo only for its
privileged operations.

| Command | Behavior |
| --- | --- |
| `./install.sh` | Full installation. Clones the official main branch if the repository is absent; otherwise reuses the checkout. Installs missing packages, deploys user files/assets and provisions supported system policies/services. |
| `./install.sh --update` | Requires a clean checkout on main of the official repository. Uses a fast-forward-only pull, then reruns the full update pipeline. |
| `./install.sh --configs-only` | Reconciles Stow configurations and local assets from the current checkout; no package installation or system-wide policy/service provisioning. User systemd definitions may be refreshed. |
| `./install.sh --packages-only` | Installs required manifest packages without deploying the desktop or project system policy. |
| `./install.sh --rollback` | Restores a verified managed filesystem snapshot; not a Git reset or full system rollback. |
| `--dry-run` with an appropriate mode | Previews the checked-out implementation without making changes. Update dry-run does not fetch or preview incoming remote changes. |

The installer is not a continuous automatic updater. Committing locally
does not publish changes; pushing to GitHub makes them available to new
clones and later explicit updates. A full install in an existing checkout
does **not** implicitly pull remote changes.

On another installed machine with a clean checkout:

```bash
cd ~/DebianConfigs
./install.sh --update --dry-run
./install.sh --update
```

Record the revision with `git rev-parse HEAD`. Log out and back in or
reboot when the changed session/system policy requires it. Do not start
an update or switch branches in a Stowed live checkout while editing
managed files: links expose the checkout's contents directly.

## 3. Maintenance workflow

### A. Start with a known revision

```bash
cd ~/DebianConfigs
git status --short --branch
git fetch origin main
git rev-parse HEAD
```

Review existing local changes. Never discard work or force a pull to make
the tree clean. Collaborators should work on a topic branch and submit a
pull request to main. Use a separate development checkout or VM when a
branch change could affect the live Stowed desktop. The installer validates
the official origin; do not weaken that safeguard to test a fork. Use a
disposable official-origin checkout with the proposed changes for full
installer testing.

### B. Edit canonical files and account for dependencies

| Change | Required maintenance |
| --- | --- |
| Existing desktop configuration or script | Edit under `configs/`, check syntax, verify functionality and Stow; add a focused regression if behavior changes. |
| New shell/Python script | Add it explicitly to Git; preserve executable mode if invoked directly; list required commands, Python packages and assets in the appropriate installer manifest. |
| Hyprland Lua module, theme or entry point | Update the modular configuration and regenerate the consolidated file. When adding an active module, maintain the consolidator's module allowlist/order too. |
| New top-level Kitty entry or removal | Reconcile the Stow projection with config-only deployment and verify unrelated Kitty files remain untouched. |
| New managed configuration group, user drop-in or asset destination | Review the explicit allowlists in `install.sh`, `installer/stow-layout.sh`, `installer/deploy.sh`, `installer/backup.sh`, `installer/rollback.sh`, `installer/assets.sh` and `installer/validation.sh` as applicable. Update migration, safety, rollback, cleanup and integration tests as needed; do not widen ownership indiscriminately. |
| New dependency | Add the Debian package to `installer/packages.txt` (or the conditional `installer/greetd/packages.txt` for the greeter). Installing it manually on the development machine is insufficient. Verify its availability on supported Debian suites. |
| Font/wallpaper/theme asset | Track the source asset and update installation, verification and expected asset counts if the intended set changes. Use portable paths and confirm redistribution rights. |
| New systemd user service | Track user configuration and explicitly integrate service activation, Stow scope, backup/rollback and verification where relevant. |
| New or altered root configuration | Add a repository template/transformer and deliberate privileged deployment/validation with safe destinations, dry-run, idempotency, backup/restore guidance and tests. Update the system inventory. Do not Stow a privileged file into a user-writable checkout. |
| Hardware-specific behavior | Update hardware detection, provide sensible fallbacks and test missing/alternative hardware. Avoid hard-coded connector names, absolute home paths, audio sink IDs and device-specific assumptions in portable defaults. |

### C. Regenerate Hyprland Lua when relevant

From the repository root, use the canonical directory explicitly, including
when testing a non-live checkout:

```bash
HYPR_CONFIG_DIR="$PWD/configs/hypr" \
    bash configs/hypr/scripts/consolidate-config.sh

luac5.4 -p configs/hypr/hyprland.lua
luac5.4 -p configs/hypr/hyprland.consolidated.lua
```

The consolidator validates the active modules and writes
`configs/hypr/hyprland.consolidated.lua`. Review the generated diff and
commit the regenerated file with the modular inputs. Never hand-edit the
generated consolidated file. External scripts and assets are still separate
dependencies.

### D. Reconcile and verify the live desktop

If the change adds/removes managed entries or changes deployed assets,
preview and run a config-only deployment using the intended live checkout:

```bash
./install.sh --configs-only --dry-run
./install.sh --configs-only
bash installer/stow-migrate.sh --verify
```

For edits to already-managed configuration, reconciliation is usually
unnecessary. In an active Hyprland session, verify changes where appropriate:

```bash
bash installer/stow-migrate.sh --verify
hyprctl reload
hyprctl configerrors
python3 installer/tests/verify-workspaces.py
python3 configs/hypr/scripts/audio-routing.py status
systemctl --failed --no-pager
systemctl --user --failed --no-pager
```

Expect no Hyprland errors or failed system/user units. Reload or restart
only affected applications when needed and test the actual UI. Full/update
provisioning is needed for tracked system policies or missing packages;
config-only will not apply those. Reboot or relogin when required by the
changed policy. Never live-test lock, lid suspend, display-manager or radio
changes without an accessible recovery path and a known-good backup.

### E. Run regression checks and installer previews

Before publishing a functional or installer change, run the complete
suite on the target Debian machine (the current runner contains 18 suites):

```bash
bash installer/tests/run-all.sh
./install.sh --configs-only --dry-run
./install.sh --dry-run
git diff --check
```

Run `./install.sh --update --dry-run` from a clean main checkout when
testing the update mode (it refuses a dirty checkout or another branch).
The suite uses disposable fixtures or mocks for privileged operations;
it is not a substitute for live hardware testing or a clean OS install.
A purely cosmetic/documentation change may use focused validation rather
than the whole suite, but record what was and was not tested.

For new behavior, extend or add the appropriate tests under
`installer/tests/` and register new suite wrappers in
`installer/tests/run-all.sh`. Cover relevant success, absence, failure,
retry and idempotent paths. Check that destructive operations are scoped
and leave unrelated files alone.

For monitor/workspace, audio, Bluetooth, lock and lid changes, exercise
the affected features on real compatible hardware after deployment. For
Bluetooth, the boot unit must succeed and the controller must start off;
a later soft block while the controller is off is acceptable if the
dropdown can clear it on explicit ON, and OFF works correctly. Do not
treat merely running a systemd unit as proof of the user-visible result.

### F. Document, review and publish

Update [HYPRLAND.md](docs/HYPRLAND.md) for user-facing behavior and
[SYSTEM-CHANGES.md](docs/SYSTEM-CHANGES.md) for system-wide paths,
service enablement, mode gates and recovery boundaries. Update the
installer integration or Stow guide when deployment semantics change.

```bash
git status --short
git diff
git add -p
# Stage intended new files explicitly with: git add -- path/to/file
git diff --cached --check
git diff --cached --stat
git diff --cached
git commit -m "Describe the desktop or installer change"
```

Inspect the exact staged paths and contents; include all required new
files and the generated consolidated Lua when relevant. Do not commit
local secrets, backups, the generated Stow projection or unrelated work.

Maintainers publishing directly from main should fetch and verify that
the remote revision is an ancestor before pushing:

```bash
test "$(git branch --show-current)" = main &&
    git fetch origin main &&
    git merge-base --is-ancestor origin/main HEAD &&
    git push origin main &&
    git fetch origin main &&
    test "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" &&
    git status --short --branch &&
    git fsck --full --no-dangling
```

The chained commands stop on the first failure. Resolve a divergent history deliberately; never force-push as a
maintenance shortcut. Contributors without direct push permission should
push their topic branch to an authorized remote and open a PR for review.
Include test results, system-wide impact and known limitations in the PR.

## 4. Reproducibility checklist

Use this list in a PR description or before publishing an update. Mark
inapplicable items N/A with a reason when the change is documentation-only
or does not affect that component.

- [ ] Canonical source files and every required new file are tracked in Git.
- [ ] No required project changes exist solely in live `~/.config`,
      installed assets, `/etc`, user services, or manual package installations.
- [ ] Required commands and dependencies are in the correct Debian package
      manifest; package availability has been checked.
- [ ] Assets are tracked and their deployment/verification paths are correct.
- [ ] Portable defaults, hardware detection and XDG/home paths work
      without development-machine-specific assumptions.
- [ ] Consolidated Lua has been regenerated and syntax-checked if affected.
- [ ] Stow projection is not tracked; all new managed paths are included
      in the appropriate deployment, validation and recovery scope.
- [ ] Stow links validate, and affected live desktop features work.
- [ ] System-wide changes are represented by installer code/templates,
      not by root-owned symlinks into the checkout; backup, dry-run,
      idempotency and recovery boundaries are covered.
- [ ] Install/update/config-only behavior is checked as applicable;
      unrelated files, existing login managers and legacy i3/Sway
      configurations remain preserved.
- [ ] Regression tests cover the change and all required suites pass.
- [ ] Relevant hardware scenarios and service states have been tested.
- [ ] Documentation is accurate, including new dependencies, system-wide
      modifications, known limitations and recovery instructions.
- [ ] Staged diff contains no private data, generated local state, backups
      or unintended changes; required scripts have appropriate modes.
- [ ] Clean installation in a disposable Debian VM has been tested for
      changes that affect fresh installation, or this test is explicitly
      recorded as deferred.
- [ ] Reviewed commit is published to GitHub main (or a PR is submitted
      for review), and the published revision is recorded.

## 5. What reproducibility means

The installer targets the intended desktop, package set, assets and defined
system policies using the packages available in supported Debian Forky/Sid
repositories. It does not pin every Debian package, kernel, firmware,
hardware device, or upstream repository snapshot. Exact historical,
bit-for-bit system reproduction is not guaranteed. Manual local maintenance
such as unrelated package/firmware cleanup or bespoke fstab/autorandr edits
is not part of the portable installation unless deliberately integrated.

For release-level assurance, record the Git revision, Debian release, relevant
package versions and test results. Test a new installation in a disposable
VM (including absence of an existing display manager), repeat deployment
to verify idempotency, test an update from the previous revision, and test
supported rollback and recovery. Hardware-specific monitor, Bluetooth,
audio and lid behavior still requires physical-machine verification.
As of the initial full live integration, clean-VM installation validation
was intentionally deferred: regression and live-machine success alone
do not establish fresh-machine compatibility.

Keep verified recovery snapshots and first-original root configuration
backups. Git history only restores versioned repository content; it is
not a backup of all machine-local files, installed packages, service
enablement or system configuration. See
[installer recovery](installer/INTEGRATION.md) and
[system recovery boundaries](docs/SYSTEM-CHANGES.md). Preview cleanup with
`bash installer/prune-backups.sh --dry-run`; delete redundant snapshots
only with the interactive scoped tool after reviewing its report.

**Rule:** if a change is required to reproduce the desktop on another
machine, its source, dependencies, deployment, verification and recovery
instructions must be represented in the repository.

## Theme maintenance

Follow [docs/THEMES.md](docs/THEMES.md) when changing appearance profiles.
Keep palette fragments, Lua modules and the consolidated configuration in sync.
Run the theme, optional-theme and display-manager regressions and complete
suite, then verify every profile live. New profiles must carry the GTK3/4 and
Firefox fragments (opt-in) and a matching tuigreet ANSI palette. The
installed greeter helper is a root-owned snapshot; updates to it require
separate, deliberate privileged review, not a Git pull alone.
Do not commit the active/previous theme links from a user home directory.

## Configuration centre maintenance

When adding or removing a managed configuration, review the allowlisted
entries in `configs/hypr/scripts/config-centre.py`. Use canonical repository
paths and make the scope of any local-only file explicit. Do not expose i3,
Sway, arbitrary shell commands or live privileged destinations. Run
`bash installer/tests/test-config-centre.sh` and the complete regression
suite. See [the configuration centre guide](docs/CONFIG-CENTRE.md) for the
validation and reload boundary.

## Workspace lifecycle maintenance

Do not reuse expired Hyprland native one-shot timers.

Preserve event-driven workspace return and reuse the existing
topology watchdog rather than introducing continuous polling.

When modifying workspace behavior:

- Preserve monitor-local workspace allocation and focus history.
- Test repeated final-window closes in the same compositor session.
- Test delayed destruction, manual navigation and background closes.
- Verify hotplug and duplicate-to-extend transitions.
- Verify history survives checked configuration reloads.
- Regenerate and commit consolidated Hyprland configuration.
- Run workspace, Configuration Centre and full installer tests.
- Verify behavior in an actual running Hyprland session.

Offline tests do not replace native compositor testing.
