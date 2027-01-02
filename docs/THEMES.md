# Desktop themes

Choose one versioned appearance without replacing your desktop's behaviour.
The DebianConfigs theme manager is independent of Omarchy and does not
execute any external installer, hooks, theme downloads or package changes.

| Profile | Window border | Corners | Terminal font |
| --- | --- | --- | --- |
| `mocha` | Mauve/blue | 10 px | FiraCode Nerd Font, existing GitHub Dark Dimmed palette |
| `dune` | Amber/gold/blue | 10 px | Courier Prime, Nerd Font symbols fallback |
| `hyprland` | Cyan/green | 10 px | FiraCode Nerd Font, neutral dark palette |

The Hyprland profile is inspired by the stock compositor border, not a reset
to stock keybindings, geometry, workflows or application defaults. All use
Dwindle, existing gaps, blur and animations, the three rounded Waybar pills,
the same wallpaper, current Kitty opacity (0.85), terminal background image,
right-click paste, native SwayNC calendar, multi-monitor workspaces, audio
routing, existing lid and lock lifecycle, and existing shortcuts.

## Install and switch

On a fresh interactive installation the installer asks once. A subsequent
installation or update preserves the selected profile unless specified.
Noninteractive initial installations choose Mocha, or explicitly specify:

```bash
./install.sh --yes --theme dune
./install.sh --configs-only --yes --theme mocha
./install.sh --dry-run --theme hyprland
```

The installer creates the user-owned `~/.local/bin/debian-theme` symlink.
No sudo is needed to change user desktop themes after installation.
Only the optional, explicit system-wide tuigreet command uses sudo.

```bash
debian-theme list
debian-theme status
debian-theme dune
debian-theme mocha
debian-theme hyprland
debian-theme previous
debian-theme toggle
debian-theme dune --dry-run
debian-theme validate
```

**Super+Ctrl+T** opens the Rofi theme selector. It can also be opened with
`debian-theme menu`; there is deliberately no Waybar button. If the command
is not in PATH yet, use `~/.local/bin/debian-theme` or add
`~/.local/bin` to PATH. From a non-graphical shell, or with
`--no-reload`, selection is applied at next login.

In a running Hyprland session the command checks that it is not locked,
reloads the compositor and checks configuration errors; requests a reload
of Kitty, Waybar and SwayNC; closes the Hyprlauncher daemon so the next
invocation uses the new configuration; and restarts the running SwayOSD
server to read its stylesheet. Only processes matching the current Hyprland
instance are targeted. App refreshes may be asynchronous. Reopening an
application or logging out/in applies the selected theme if an app does not
reload all settings. The terminal font in already-open windows and the
SwayOSD startup should be checked on the actual target device.

## Dune lock screen

Edit `configs/themes/catalog/dune/hyprlock.conf`. Exactly one of the
following native lock identity sources should be enabled:

```conf
source = ~/.config/hypr-local/active-theme/lock-with-avatar.conf
# source = ~/.config/hypr-local/active-theme/lock-without-avatar.conf
```

Swap the comments to use the minimal Monolith-inspired variant (no avatar,
username or generic icon). Both variants keep the date/time, identical
wallpaper, usable password field and native Hyprlock authentication. Do not
remove the password field or substitute a visual overlay for the secure lock.
The same lid controller handles primary-screen selection/secondary blackout
and suspend; these rules are not modified by the theme.

The shared `configs/themes/catalog/dune/lock-clock.conf`
displays time and date only, with no DUNE lettering.
Their vertical anchor positions are 153 and 62 (91 px apart).
Both identity variants share this layout.

Edit this canonical fragment to adjust spacing.
Press **Super+L** to preview the updated lock screen.
Logout using **Super+Shift+E** and select Log out.

## Scope, state and reproduction

Canonical palettes and application fragments are in
`configs/themes/catalog/{mocha,dune,hyprland}/`; compositor palettes are in
`configs/hypr/themes/`. The rest of the application configurations use the
same shared layout and import the active colours.

Local selection links live at `~/.config/hypr-local/active-theme` and
`previous-theme`. Neither is committed, and the installer does not overwrite
someone's local theme choice on update. The state is separate from the
existing fixed 14-path backup format: a failed configuration deployment
restores the original theme links/command as part of automatic recovery.
Manual installer rollback preserves the selected preference and does not
reset the Git repository. Use `debian-theme previous` for the preference or
Git revert for changes to a versioned theme. The command refuses unmanaged
destination files/symlinks and shares the installer lock.

A new theme must provide a complete catalog profile, appropriate Lua palette,
complete native Hyprlock input, menu and terminal colours, optional GTK3/4
and Firefox fragments, fresh-login ANSI palette, and a valid
catalog name. Update the command's allowlist and the installer's choices,
consolidator module list, and tests at the same time. Keep all palette assets
under Git; do not generate or edit Stow's projection manually.

```bash
debian-theme validate
bash installer/tests/test-themes.sh
bash installer/tests/test-optional-themes.sh
bash installer/tests/test-display-manager.sh
bash installer/tests/run-all.sh
bash installer/stow-migrate.sh --verify
hyprctl configerrors
```

After switching all three profiles, manually check tiled and grouped windows,
all Waybar pills and menu dropdowns (including audio and Bluetooth), Rofi,
SwayNC calendar/notifications, brightness/volume OSD, Hyprlauncher, Kitty
right-click paste/font/wallpaper/transparency, and native lock/unlock on both
single and multiple displays. Repeat after logout/login.

## Optional GTK3/GTK4 application colours

Disabled by default, including on fresh installations. Enable both or disable
both with:

```bash
debian-theme gtk-status
debian-theme gtk-on --dry-run
debian-theme gtk-on
debian-theme gtk-off
```

The command creates two user-level symlinks under `${XDG_CONFIG_HOME:-$HOME/.config}`:
`gtk-3.0/gtk.css` and `gtk-4.0/gtk.css`, pointing through the active profile
to the respective CSS fragment. Both toggle together; any existing unmanaged
stylesheet or symlink is protected, so nothing is overwritten. If you already
maintain these files, integrate the profile fragments manually after saving your
own file. Restart GTK applications to see the new palette. Modern libadwaita
has CSS variables, but not every GTK/libadwaita application honours every
override, and user CSS can affect i3 applications in the same account.
These are colour overlays, not complete replacement GTK themes; no settings.ini,
icon theme, fonts, cursor theme, global environment or GSettings are changed.

## Optional Firefox browser chrome

Off by default. In Firefox open `about:profiles`, and identify the **Root
Directory** of the current profile. Copy its exact path; do not use the
Local Directory (cache). For example:

```bash
PROFILE="$HOME/.mozilla/firefox/xxxxxxxx.default-esr" # replace with your actual path
debian-theme firefox-status --profile "$PROFILE"
debian-theme firefox-on --profile "$PROFILE" --dry-run
debian-theme firefox-on --profile "$PROFILE"
```

In that profile, open `about:config`, set
`toolkit.legacyUserProfileCustomizations.stylesheets` to true, and fully
restart Firefox. Each subsequent desktop theme selection changes the linked
palette, which Firefox loads on restart. The optional CSS touches toolbar,
tabs, address bar, sidebars and panel colours only, not websites or account
data. Firefox custom chrome is unsupported by Mozilla and can change across
ESR releases. No other profile is modified, no user.js or prefs.js is edited,
and an existing userChrome.css file or symlink is never overwritten.

To disable, run `debian-theme firefox-off --profile "$PROFILE"`, and revert
the preference if you enabled it only for this integration. Restart Firefox.
Disable both optional integrations before reverting the theme implementation,
so no app files are left pointing at a removed catalogue.

## Optional system-wide tuigreet colours

Fresh greetd provisioning uses the selected theme automatically. On machines
installed with the new root-owned helper, a later greeter change is explicitly
opt-in and requires sudo:

```bash
debian-theme dune --greeter       # desktop plus the system-wide palette
debian-theme greeter             # apply the current desktop theme to tuigreet
```

Run from a terminal that can prompt for sudo. Ordinary theme switches and
the Rofi selector never invoke sudo or touch the greeter. The root helper
checks a managed, selected greetd and changes only the ANSI colour argument;
no login manager is restarted or selected, no autologin is introduced, and
a reboot is the reliable way to apply the new greeter configuration.
A failed system-wide request does not roll back a successful user-theme switch.
Existing LightDM and unrelated login managers are untouched. See
[GREETD](../installer/GREETD.md). Real GTK4, Firefox and login-screen rendering
should be checked on the target system.

Shell prompt/Oh My Posh, Fastfetch, icon/cursor themes, i3 and Sway
configuration files remain unchanged.

## Release reproducibility checklist

- Keep all three theme profiles and their application fragments in Git.
- Regenerate the consolidated Lua configuration after changing Lua modules.
- Verify the staged Git tree using an isolated export and the complete
  installer regression suite.
- Run installer dry-runs for all three supported themes.
- Record the published revision using `git rev-parse HEAD`.
- On a fresh machine, run the normal interactive installer or explicitly
  select a profile using `./install.sh --yes --theme dune`.
- Existing installations preserve their theme preference unless an explicit
  theme is requested.
- GTK and Firefox integrations require separate user opt-in.
- Fresh managed greetd installations inherit the chosen theme.
  Later system-wide greeter changes require explicit authorization.
- Existing LightDM installations remain untouched.
- Local theme selection, browser profiles, hardware settings and backups
  are not version-controlled.

Automated installer tests establish configuration reproducibility.
A real fresh-machine installation is still required to validate the
complete graphical environment on different hardware.
Debian testing package versions are not pinned.

## Attribution

Dune Sandstorm colour values and visual direction are adapted from
[techaeris/omarchy-dune-theme](https://github.com/techaeris/omarchy-dune-theme)
(commit 0006308bece39beece6b44401574f76c6c065cd1, shell.toml and colors.toml).
Copyright (c) 2026 Techaeris (Alex Hernandez), MIT; the license notice is
included in [the Dune profile](../configs/themes/catalog/dune/LICENSE).
The Hyprlock design is a native adaptation inspired by Monolith, not the
Omarchy locker or any replacement for Hyprlock. No upstream wallpapers,
fonts, shell hooks or other assets were downloaded into the project.
The existing wallpapers and fonts are retained.
