# Hyprland configuration centre

**Super+Ctrl+C** opens a searchable, icon-and-name Rofi dropdown positioned
near the top of the focused screen. It inherits the current Dune, Mocha or
Hyprland palette. No extra Waybar module, service, polling or watcher is
installed. **Super+Shift+C** runs the checked Hyprland reload.

## Edit configuration

Select a single file to open the canonical source in Nano inside Kitty.
Close Nano after saving: if content changed, static and applicable native
checks run and the supported component is reloaded automatically. Unchanged
files and cancelled editors cause no reload. If a check fails, the saved
edit remains available to fix; the centre does not request a reload or
overwrite your work. The editor displays the diagnostic and waits before
closing on error.

Select a multi-file component to open its canonical directory in Nemo.
Nemo may reuse an existing process and cannot reliably report when all
editing has finished, so use **Maintenance — validate and reload supported
desktop components** after editing there. The centre does not guess when
you have finished. The menu exposes the canonical files only, not the
generated consolidated Lua or Stow projection. The local hardware file
is explicitly labelled local-only and remains outside Git.

The active theme's optional GTK3/4 and Firefox CSS can be opened even if
the integrations are disabled. Editing the stylesheet does not enable
them; see [THEMES.md](THEMES.md). System-wide lid, Bluetooth and greetd
entries open repository templates; nothing under /etc is edited, installed
or restarted by this menu. Existing i3 and Sway configurations are not
included. No sudo is invoked.

## Checked reloads

| Component | Check | Activation |
| --- | --- | --- |
| Hyprland Lua and local hardware | Stow, Lua/shell/Python/JSON(C)/theme static checks, local hardware assignment format, regenerated temporary consolidated Lua, restricted Lua evaluation and read-only compositor option metadata | On success publish regenerated Lua and request `hyprctl reload`; read configerrors afterwards |
| Waybar | Static JSONC and GTK3 CSS parser | SIGUSR2, only current-session Waybar |
| Kitty | Static checks and installed Kitty's config loader (`kitty +runpy`) | SIGUSR1, only current-session Kitty |
| SwayNC | JSON and GTK4 CSS parser | Reload config and CSS with swaync-client if current-session service is running |
| SwayOSD | GTK4 CSS parser | Refresh only the running current-session server (same method as the theme manager) |
| Rofi | Read-only managed RASI structure, imports and colour references across all three profiles | Reads settings on next invocation |
| Optional GTK3/4 CSS | Respective GTK CSS parser | Restart affected apps if enabled |
| Other files (including Hyprlock, Hypridle, Hyprpaper, Hyprtoolkit, helper scripts, Firefox and templates) | Applicable static syntax and theme checks only | Next launch/login or separate explicit component/system deployment; no blind restart of locker, idle/power services, user units or login manager |

The all-supported action validates Hyprland, Waybar, Kitty, SwayNC, SwayOSD
and Rofi before issuing any reload request. The **validate configuration**
action performs those same checks without changing the generated Lua
or requesting a reload. Parser/preflight errors, timeouts and missing dependencies fail closed.

Hyprland's standalone `--verify-config` is deliberately not invoked: in
0.57.2 it can run real `config.reloaded` callbacks and segfault. Instead the
checker evaluates consolidated Lua in an isolated Lua environment with an
explicit API model: timers, event callbacks, shell commands and live dispatches
are not executed. The running compositor is queried only for read-only
option descriptions (or individual option lookups); recognized type and
range metadata is checked. Unknown APIs/options or evaluation errors stop
reloads. This is not a full native semantic verifier; callback bodies,
complex native rule values and graphics are not fully simulated.
The real compositor's configerrors is checked after an approved reload.
The numbered workspace manager retains its most-recently-focused history
within the current Hyprland instance across checked reloads and theme
switches; the restricted preflight neither reads nor writes that runtime
history. See [HYPRLAND.md](HYPRLAND.md#dynamic-numbered-workspaces-and-multiple-displays).

Rofi's standalone `-rasi-validate` also crashes on the tested Debian build,
so the centre uses `check-rasi.py` instead. It checks the actual managed
palette link, balanced syntax, property declarations, import existence and
cycles, hexadecimal colour syntax and references across all three profiles.
It does not launch Rofi or replace its interactive parser. This is a
deliberately restricted preflight for the project's RASI syntax, not a
full Rofi grammar or property/type validator; new syntax (e.g. media
queries) may require extending it. Visually test the actual menus after
changing RASI files.

Runtime errors after reload are reported rather
than claiming success; an offline syntax/parser check cannot guarantee
every option or graphical/runtime behavior. Saved changes are not silently
rolled back. Some application settings still require a restart.

Hyprland's built-in reload-on-save is disabled in `modules/misc.lua`;
Waybar's stylesheet watcher is explicitly disabled, and Kitty's automatic
config watcher is disabled (`auto_reload_config -1`). **Fully close and
reopen Kitty or log out/in once after installing this change**: Kitty does
not change that watcher setting in existing processes via a reload. The
checked reload gates requests made by the centre, not other manual
commands, applications with independent watchers, or later fresh logins.
Do not start a logout/login with known invalid saved files. Direct edits
outside the centre now require a checked reload for Hyprland and Kitty.
The original native reload-on-save options are retained as comments.

The shared installer/theme lock prevents a configuration-centre editor
and installer/theme switch from applying concurrently. The new shortcut
does not work when the compositor is locked. No background process keeps
watching the files. Theme selection continues to use the established
theme manager and its own checks and recovery behavior.

## Terminal commands

```bash
~/.config/hypr/scripts/config-centre.py menu
~/.config/hypr/scripts/config-centre.py list
~/.config/hypr/scripts/config-centre.py validate
~/.config/hypr/scripts/config-centre.py apply hyprland
~/.config/hypr/scripts/config-centre.py apply waybar
~/.config/hypr/scripts/config-centre.py apply kitty
~/.config/hypr/scripts/config-centre.py apply swaync
~/.config/hypr/scripts/config-centre.py apply swayosd
~/.config/hypr/scripts/config-centre.py apply all
```

Maintenance entries also open the repository, launch the established
theme selector and run the complete regression suite in a terminal.
Regressions do not automatically commit or push.

## Installation and maintenance

The regular installer deploys the entire Hyprland and Rofi source
directories through the existing Stow links. The included Lua checker uses the existing lua5.4 dependency.
The package manifest includes Nano and GTK3/GTK4 GObject introspection dependencies for parser checks;
Kitty, Rofi and Nemo were already required. No new managed backup paths,
privileged changes or root helpers are needed.

On an existing machine installing the keyboard shortcut for the first
time, ensure the dependencies are installed, verify Stow, and run the
checked Hyprland reload. If a parser or the restricted Lua model does not support a future
package version, update the checker or report the exact diagnostic; do not
silently downgrade to an unchecked reload. The ordinary `hyprctl reload`
is still available as a manual recovery command when justified.

Edit the allowlisted entry catalog when the project adds another managed
component. Keep script executable modes and the native parser dependencies
in Git. Regenerate consolidated Lua when bindings or modules change.
Test before committing:

```bash
bash installer/tests/test-config-centre.sh
bash installer/tests/run-all.sh
bash installer/stow-migrate.sh --verify
~/.config/hypr/scripts/config-centre.py validate
```

Manually check Rofi in all three themes, cancellation, opening an existing
file and folder, saving and exiting an editor, invalid input refusing a
reload, and the checked reload shortcut. Check that the generated Lua and
other modified canonical files are included in the eventual commit. A
fresh VM test remains separate from automated tests.

## Workspace lifecycle compatibility

The Configuration Centre preserves workspace focus history across
checked Hyprland reloads and theme changes.

Hyprland 0.57.2 cannot restart expired native one-shot timers.
The workspace controller creates fresh one-shot timers for
deferred close and topology events.

The existing 750 ms topology watchdog provides fallback occupancy
checks. No additional repeating timer, background process,
IPC polling loop, package or systemd service is introduced.

Repeated automatic workspace returns were verified on the live
Debian Forky desktop.

Inspect workspace controller state using:

    hyprctl repl 'debianconfigs_workspace_status()'

Run both targeted regression suites before publishing:

    bash installer/tests/test-workspaces.sh
    bash installer/tests/test-config-centre.sh

The complete regression suite remains mandatory.
