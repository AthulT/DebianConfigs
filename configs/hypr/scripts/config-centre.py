#!/usr/bin/env python3
"""Hyprland configuration centre; allowlisted paths, checked explicit reloads."""
import argparse
import contextlib
import dataclasses
import hashlib
import html
import importlib.machinery
import importlib.util
import json
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve()
ROOT = SCRIPT.parents[3]
HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
RELOADABLE = ("hyprland", "waybar", "kitty", "swaync", "swayosd")
SCOPES = (*RELOADABLE, "rofi")
OPTIONAL_SCOPES = ("gtk3", "gtk4")


@dataclasses.dataclass(frozen=True)
class Entry:
    key: str
    label: str
    icon: str
    kind: str
    path: str = ""
    scope: str = "deferred"
    local: bool = False


def file(key, label, icon, path, scope="deferred", local=False):
    return Entry(key, label, icon, "file", path, scope, local)


def folder(key, label, icon, path):
    return Entry(key, label, icon, "folder", path)


def action(key, label, icon):
    return Entry(key, label, icon, "action")


# Font Awesome codepoints are also present in the shipped Symbols Nerd Font.
# Keep the action identifiers separate from the human-readable Rofi labels.
ENTRIES = (
    file("main", "Hyprland — main configuration", "", "configs/hypr/hyprland.lua", "hyprland"),
    folder("modules", "Hyprland — all Lua modules", "", "configs/hypr/modules"),
    file("keys", "Hyprland — keyboard shortcuts and media keys", "", "configs/hypr/modules/keybindings.lua", "hyprland"),
    file("input", "Hyprland — keyboard, touchpad and gestures", "", "configs/hypr/modules/input.lua", "hyprland"),
    file("appearance", "Hyprland — gaps, borders and blur", "", "configs/hypr/modules/appearance.lua", "hyprland"),
    file("animations", "Hyprland — animations", "", "configs/hypr/modules/animations.lua", "hyprland"),
    file("layout", "Hyprland — tiling layout", "", "configs/hypr/modules/layouts.lua", "hyprland"),
    file("groups", "Hyprland — grouped windows", "", "configs/hypr/modules/groups.lua", "hyprland"),
    file("rules", "Hyprland — window rules", "", "configs/hypr/modules/windowrules.lua", "hyprland"),
    file("applications", "Hyprland — application assignments", "", "configs/hypr/modules/applications.lua", "hyprland"),
    file("workspaces", "Hyprland — workspace shortcuts and events", "", "configs/hypr/modules/workspaces.lua", "hyprland"),
    file("workspace-policy", "Hyprland — workspace allocation policy", "", "configs/hypr/modules/workspace_policy.lua", "hyprland"),
    file("monitors", "Hyprland — monitor defaults", "", "configs/hypr/modules/monitors.lua", "hyprland"),
    file("display-bindings", "Hyprland — display shortcuts", "", "configs/hypr/modules/displays.lua", "hyprland"),
    file("local-hardware", "Hardware — generated local settings (local only)", "", "hypr-local/hardware.conf", "hyprland", True),
    file("hardware-detection", "Hardware — installer detection", "", "installer/hardware.sh"),
    file("programs", "Hyprland — default applications", "", "configs/hypr/modules/programs.lua", "hyprland"),
    file("autostart", "Hyprland — startup and lifecycle", "", "configs/hypr/modules/autostart.lua", "hyprland"),
    file("environment", "Hyprland — environment variables", "", "configs/hypr/modules/environment.lua", "hyprland"),
    file("permissions", "Hyprland — permissions (restart required for changes)", "", "configs/hypr/modules/permissions.lua", "hyprland"),
    file("misc", "Hyprland — miscellaneous and reload policy", "", "configs/hypr/modules/misc.lua", "hyprland"),
    file("resize", "Hyprland — resize mode", "", "configs/hypr/modules/resize.lua", "hyprland"),
    file("screenshots", "Hyprland — screenshot shortcuts", "", "configs/hypr/modules/screenshots.lua", "hyprland"),
    folder("scripts", "Hyprland — desktop helper scripts", "", "configs/hypr/scripts"),
    file("idle", "Hypridle — idle, lock and suspend timers", "", "configs/hypr/hypridle.conf"),
    folder("lock", "Hyprlock — shared lock configuration", "", "configs/hypr/hyprlock"),
    file("wallpaper", "Hyprpaper — wallpaper configuration", "", "configs/hypr/hyprpaper.conf"),
    file("launcher", "Hyprlauncher — Hyprtoolkit settings", "", "configs/hypr/hyprtoolkit.conf"),
    file("kitty", "Kitty — terminal configuration", "", "configs/kitty/kitty.conf", "kitty"),
    folder("kitty-files", "Kitty — configuration folder", "", "configs/kitty"),
    folder("waybar", "Waybar — configuration and modules", "", "configs/waybar"),
    file("waybar-config", "Waybar — layout and modules", "", "configs/waybar/config.jsonc", "waybar"),
    file("waybar-style", "Waybar — stylesheet", "", "configs/waybar/style.css", "waybar"),
    folder("waybar-modules", "Waybar — individual module configurations", "", "configs/waybar/modules"),
    folder("rofi", "Rofi — menus and themes", "", "configs/rofi"),
    file("rofi-config", "Rofi — common settings", "", "configs/rofi/config.rasi", "rofi"),
    folder("swaync", "SwayNC — notifications and calendar", "", "configs/swaync"),
    file("swaync-config", "SwayNC — notification configuration", "", "configs/swaync/config.json", "swaync"),
    file("swaync-style", "SwayNC — stylesheet", "", "configs/swaync/style.css", "swaync"),
    file("swayosd", "SwayOSD — volume and brightness styling", "", "configs/swayosd/style.css", "swayosd"),
    file("audio", "Audio — automatic output and microphone routing", "", "configs/hypr/scripts/audio-routing.py"),
    file("bluetooth", "Bluetooth — dropdown and radio controls", "", "configs/hypr/scripts/bluetooth-menu.sh"),
    file("wifi", "Wi-Fi — dropdown", "", "configs/hypr/scripts/wifi-menu.sh"),
    file("brightness", "Brightness — backlight helper", "", "configs/hypr/scripts/brightness.sh"),
    file("display-menu", "Display — extend and duplicate menu", "", "configs/hypr/scripts/display-menu.sh"),
    file("lid", "Lid — session and lock lifecycle", "", "configs/hypr/scripts/lid-session.py"),
    file("blackout", "Lock — secondary display blackout", "", "configs/hypr/scripts/lock_blackout.py"),
    folder("theme-lua", "Themes — compositor colours and rounding", "", "configs/hypr/themes"),
    file("rounding", "Themes — compositor selection and rounding", "", "configs/hypr/themes/init.lua", "hyprland"),
    folder("dune", "Theme — Dune Sandstorm", "", "configs/themes/catalog/dune"),
    folder("mocha", "Theme — Catppuccin Mocha", "", "configs/themes/catalog/mocha"),
    folder("hyprland-theme", "Theme — Hyprland default-inspired", "", "configs/themes/catalog/hyprland"),
    folder("active-theme", "Theme — active profile", "", "configs/themes/catalog/{active}"),
    file("dune-lock", "Dune — lock screen identity selection", "", "configs/themes/catalog/dune/hyprlock.conf"),
    file("dune-clock", "Dune — lock screen clock and date", "", "configs/themes/catalog/dune/lock-clock.conf"),
    file("gtk3", "Theme — GTK3 overlay (active profile)", "", "configs/themes/catalog/{active}/gtk3.css", "gtk3"),
    file("gtk4", "Theme — GTK4 overlay (active profile)", "", "configs/themes/catalog/{active}/gtk4.css", "gtk4"),
    file("firefox", "Theme — Firefox chrome (active profile)", "", "configs/themes/catalog/{active}/firefox.css"),
    folder("fonts", "Assets — repository fonts", "", "fonts"),
    folder("wallpapers", "Assets — desktop wallpapers", "", "Picutres/Wallpapers"),
    folder("kitty-wallpapers", "Assets — Kitty wallpapers", "", "configs/kitty/Wallpapers"),
    folder("user-units", "Systemd — managed user drop-ins", "", "configs/systemd/user"),
    folder("power-templates", "System templates — lid and Bluetooth policies", "", "installer/power"),
    folder("greetd", "System templates — greetd and tuigreet", "", "installer/greetd"),
    file("packages", "Installer — required Debian packages", "", "installer/packages.txt"),
    folder("installer", "Installer — modules and deployment", "", "installer"),
    folder("tests", "Installer — regression tests", "", "installer/tests"),
    folder("docs", "Documentation — desktop and maintenance", "", "docs"),
    action("validate", "Maintenance — validate configuration (read-only)", ""),
    action("apply-all", "Maintenance — validate and reload supported desktop components", ""),
    action("reload-hyprland", "Maintenance — validate and reload Hyprland", ""),
    action("reload-waybar", "Maintenance — validate and reload Waybar", ""),
    action("reload-kitty", "Maintenance — validate and reload Kitty", ""),
    action("reload-swaync", "Maintenance — validate and reload SwayNC", ""),
    action("reload-swayosd", "Maintenance — validate and refresh SwayOSD", ""),
    action("theme-menu", "Maintenance — switch desktop theme", ""),
    action("run-tests", "Maintenance — run all regression tests", ""),
    folder("repo", "Maintenance — open DebianConfigs repository", "", "."),
)
BY_KEY = {entry.key: entry for entry in ENTRIES}


def api():
    """Reuse the theme manager's lock and session-isolation helpers."""
    loader = importlib.machinery.SourceFileLoader("dc_theme", str(SCRIPT.with_name("debian-theme")))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def run(args, *, timeout=30, env=None, cwd=None, captured=False):
    args = [str(x) for x in args]
    proc = subprocess.run(args, text=True, capture_output=captured, timeout=timeout, env=env, cwd=cwd)
    if proc.returncode:
        detail = "\n".join(filter(None, (proc.stdout, proc.stderr))) if captured else ""
        raise RuntimeError(f"{args[0]} failed ({proc.returncode})" + (f":\n{detail[-8000:]}" if detail else ""))
    return (proc.stdout or "").strip()


def require_session():
    theme = api()
    if not theme.live_session():
        raise RuntimeError("Run the configuration centre inside Hyprland")
    theme.ensure_unlocked()
    return theme


def target(entry):
    if entry.kind == "action":
        raise ValueError("An action is not a file")
    rel = entry.path
    if "{active}" in rel:
        theme = api()
        active = theme.selected(theme.ACTIVE) or "mocha"
        rel = rel.replace("{active}", active)
    base = CONFIG if entry.local else ROOT
    p = base / rel
    # Resolve no symlinks within the repository or local hardware directory.
    if not p.is_relative_to(base) or ".." in p.parts:
        raise ValueError("Path leaves managed configuration")
    for item in (p, *p.parents):
        if item == base:
            break
        if item.is_symlink():
            raise ValueError(f"Refusing a symbolic link: {item}")
    if entry.local:
        api().safe_parent(p)
    correct = p.is_file() if entry.kind == "file" else p.is_dir()
    if not correct:
        raise ValueError(f"Missing {entry.kind}: {p}")
    return p


def clean_message(message):
    # Strip terminal CSI escapes from an application's diagnostic.
    return re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", str(message))


def notify(message, error=False):
    message = clean_message(message)
    print(message, file=sys.stderr if error else sys.stdout, flush=True)
    if os.environ.get("WAYLAND_DISPLAY"):
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            # Notifications are not log viewers. Keep the error summary legible;
            # full diagnostics remain in the editor/maintenance terminal.
            short = message.splitlines()[0][:220]
            if error:
                short += "\nRun the check in a terminal to see details."
            subprocess.run(["notify-send", "-a", "DebianConfigs",
                            "-u", "critical" if error else "normal",
                            "Configuration centre", html.escape(short)], timeout=4, check=False)


def available_entries():
    result = []
    for e in ENTRIES:
        if e.kind == "action":
            result.append(e)
            continue
        try:
            target(e)
        except (ValueError, OSError):
            continue
        result.append(e)
    return result


def select_index(value, entries):
    if not re.fullmatch(r"[0-9]+", value):
        raise ValueError("Invalid menu selection")
    index = int(value)
    if index >= len(entries):
        raise ValueError("Menu selection out of range")
    return entries[index]


def markup(entry):
    return f'<span font_desc="Symbols Nerd Font 14">{entry.icon}</span>  {html.escape(entry.label)}'


def terminal(title, args, hold=False):
    cmd = ["kitty", "--class", "debianconfigs-config", "--title", title]
    if hold:
        cmd.append("--hold")
    subprocess.Popen([*cmd, *map(str, args)], start_new_session=True)


def open_entry(entry):
    if entry.kind == "folder":
        p = target(entry)
        subprocess.Popen(["nemo", str(p)], start_new_session=True)
        notify("Folder opened. After editing, use Maintenance — validate and reload supported desktop components.")
    elif entry.kind == "file":
        target(entry)
        terminal(entry.label, [sys.executable, SCRIPT, "edit", entry.key])
    elif entry.key == "theme-menu":
        # The existing picker validates the target profile and manages its own
        # transaction. Check current sources before handing off (release lock).
        theme = require_session()
        with theme.lock():
            validate_apply("deferred")
        subprocess.Popen([str(SCRIPT.with_name("debian-theme")), "menu"], start_new_session=True)
    elif entry.key == "run-tests":
        terminal("DebianConfigs regression tests", ["bash", ROOT / "installer/tests/run-all.sh"], hold=True)
    elif entry.key == "validate":
        terminal("DebianConfigs sanity check", [sys.executable, SCRIPT, "validate"], hold=True)
    else:
        scope = "all" if entry.key == "apply-all" else entry.key.removeprefix("reload-")
        if scope not in ("all", *RELOADABLE):
            raise ValueError("Unknown maintenance action")
        terminal("DebianConfigs checked reload", [sys.executable, SCRIPT, "apply", scope], hold=True)


def menu():
    require_session()
    entries = available_entries()
    proc = subprocess.run(
        ["rofi", "-dmenu", "-i", "-no-custom", "-markup-rows", "-format", "i",
         "-p", "Configure", "-theme", str(ROOT / "configs/rofi/themes/config-centre.rasi")],
        input="\n".join(map(markup, entries)) + "\n", text=True, capture_output=True)
    if proc.returncode == 1:  # Escape / cancellation
        return
    if proc.returncode:
        raise RuntimeError(f"Rofi failed ({proc.returncode}): {proc.stderr.strip()}")
    open_entry(select_index(proc.stdout.strip(), entries))


def validate_static():
    # The installer owns the canonical Lua, shell, Python and JSON(C) checks.
    run(["bash", "-c", '''
set -Eeuo pipefail
log(){ printf '[INFO] %s\\n' "$*"; }
die(){ printf '[ERROR] %s\\n' "$*" >&2; exit 1; }
MODULE_DIR="$1"
source "$MODULE_DIR/validation.sh"
validation_config_tree "$2"
''', "dc-validation", ROOT / "installer", ROOT / "configs"])
    # Python entry points with no suffix, Waybar helpers and installer helpers.
    paths = [SCRIPT.with_name("debian-theme")]
    for directory in ("configs/waybar/scripts", "installer"):
        paths.extend((ROOT / directory).rglob("*.py"))
    for p in paths:
        compile(p.read_text(encoding="utf-8"), str(p), "exec")
    run(["bash", "-n", ROOT / "install.sh"])
    for p in sorted((ROOT / "installer").rglob("*.sh")):
        run(["bash", "-n", p])
    hardware = CONFIG / "hypr-local/hardware.conf"
    if hardware.exists() or hardware.is_symlink():
        api().safe_parent(hardware)
        if hardware.is_symlink() or not hardware.is_file():
            raise ValueError(f"Unsafe hardware configuration: {hardware}")
        keys = set()
        for line in hardware.read_text().splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            match = re.fullmatch(r"\s*([A-Z_][A-Z_0-9]*)\s*=\s*(.+)", line)
            if not match or match[1] in keys:
                raise ValueError(f"Invalid or duplicate hardware setting: {line}")
            keys.add(match[1])
    run([SCRIPT.with_name("debian-theme"), "validate"])
    print("PASS: Static configuration checks", flush=True)


GTK_CHECK = """
import gi, sys
gi.require_version("Gtk", sys.argv[1])
from gi.repository import Gtk
errors = []
def on_error(provider, section, error):
    if error.domain == "gtk-css-parser-warning":
        return
    if sys.argv[1] == "3.0" and error.code == Gtk.CssProviderError.DEPRECATED:
        return
    errors.append(str(error))
p = Gtk.CssProvider()
p.connect("parsing-error", on_error)
p.load_from_path(sys.argv[2])
for error in errors:
    print(error, file=sys.stderr)
sys.exit(bool(errors))
"""

KITTY_CHECK = """
import sys
from kitty.config import load_config
bad = []
load_config(*sys.argv[1:], accumulate_bad_lines=bad)
for problem in bad:
    print(problem, file=sys.stderr)
sys.exit(bool(bad))
"""


def option_metadata(data):
    """Extract option names from descriptions (colon or dotted spelling)."""
    entries = {}
    pattern = r"[A-Za-z0-9_]+(?:[.:][A-Za-z0-9_]+)+"

    def visit(node):
        if isinstance(node, dict):
            for field in ("name", "key", "option"):
                value = node.get(field)
                if isinstance(value, str) and re.fullmatch(pattern, value):
                    entries[value.replace(":", ".")] = node
            for key, value in node.items():
                if re.fullmatch(pattern, key):
                    entries[key.replace(":", ".")] = value if isinstance(value, dict) else {}
                visit(value)
        elif isinstance(node, list):
            for value in node:
                visit(value)
    visit(data)
    return entries


def lookup_option(name):
    """Read-only fallback for descriptions with a different layout."""
    result = run(["hyprctl", "-j", "getoption", name], captured=True)
    try:
        data = json.loads(result)
    except ValueError as exc:
        raise ValueError(f"Unable to verify Hyprland option {name}: {result[:300]}") from exc
    if not isinstance(data, dict) or data.get("error"):
        raise ValueError(f"Unknown or unreadable Hyprland option: {name}")
    reported = data.get("option", data.get("name", name))
    if not isinstance(reported, str) or reported.replace(":", ".") != name:
        raise ValueError(f"Unexpected Hyprland option response: {name}")
    if not any(k in data for k in ("int", "float", "str", "value", "type", "custom", "vec2", "bool")):
        raise ValueError(f"Cannot verify Hyprland option: {name}")
    return data


def check_option_value(name, kind, raw, meta):
    """Check only unambiguous types/limits supplied by the running build."""
    datatype = str(meta.get("type", "")).lower().removeprefix("config_option_")
    if datatype in ("bool", "boolean") and kind != "boolean":
        raise ValueError(f"{name} requires a boolean")
    if datatype in ("int", "integer", "float", "double") and kind != "number":
        raise ValueError(f"{name} requires a number")
    if datatype in ("int", "integer") and float(raw) % 1:
        raise ValueError(f"{name} requires an integer")
    if datatype in ("str", "string") and kind != "string":
        raise ValueError(f"{name} requires a string")
    if kind == "number":
        n = float(raw)
        if not math.isfinite(n):
            raise ValueError(f"{name} is not finite")
        for key, compare in (("min", lambda v: n < v), ("max", lambda v: n > v)):
            limit = meta.get(key)
            if type(limit) in (int, float) and compare(limit):
                raise ValueError(f"{name} outside advertised {key} value ({limit})")


def validate_hyprland_candidate(path):
    # Do NOT start Hyprland --verify-config: 0.57.2 can emit reload events,
    # spawn real session helpers and crash. Evaluate with a restricted Lua API
    # model instead, then make read-only IPC requests about option metadata.
    result = run(["lua5.4", SCRIPT.with_name("check-hyprland.lua"), path, CONFIG, HOME],
                 timeout=15, captured=True)
    try:
        schema = option_metadata(json.loads(run(["hyprctl", "descriptions"], captured=True)))
    except (ValueError, RuntimeError, subprocess.SubprocessError):
        schema = {}
    checked = {}
    for line in result.splitlines():
        name, kind, *numeric = line.split("\t")
        if not re.fullmatch(r"[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)*", name):
            raise ValueError(f"Unexpected option: {name}")
        if name not in checked:
            checked[name] = schema[name] if name in schema else lookup_option(name)
        check_option_value(name, kind, numeric[0] if numeric else "", checked[name])
    if not checked:
        raise ValueError("No Hyprland options checked")
    print(f"PASS: Restricted Lua evaluation and read-only checks of {len(checked)} Hyprland options", flush=True)


def native_validate(scope, candidate_dir):
    if scope == "hyprland":
        path = candidate_dir / "hyprland.lua"
        env = dict(os.environ, HYPR_CONFIG_DIR=str(ROOT / "configs/hypr"))
        run(["bash", ROOT / "configs/hypr/scripts/consolidate-config.sh", path], env=env)
        validate_hyprland_candidate(path)
        # Hyprland uses its restricted preflight; Rofi also has a read-only
        # preflight because its standalone validator crashes on this build.
        return
    elif scope == "waybar":
        run(["/usr/bin/python3", "-c", GTK_CHECK, "3.0", CONFIG / "waybar/style.css"], captured=True)
    elif scope in ("swaync", "swayosd"):
        run(["/usr/bin/python3", "-c", GTK_CHECK, "4.0", CONFIG / scope / "style.css"], captured=True)
    elif scope in OPTIONAL_SCOPES:
        run(["/usr/bin/python3", "-c", GTK_CHECK, "3.0" if scope == "gtk3" else "4.0",
             target(BY_KEY[scope])], captured=True)
    elif scope == "kitty":
        paths = [Path("/etc/xdg/kitty/kitty.conf"), CONFIG / "kitty/kitty.conf"]
        run(["kitty", "+runpy", KITTY_CHECK, *[p for p in paths if p.is_file()]],
            env=dict(os.environ, KITTY_CONFIG_DIRECTORY=str(CONFIG / "kitty")), captured=True)
    elif scope == "rofi":
        # -rasi-validate exits with SIGSEGV on the installed Debian build.
        # Rofi's normal interactive menu is unchanged. Check the managed
        # subset of RASI without launching any Rofi process.
        theme = api()
        active = theme.selected(theme.ACTIVE)
        if active is None:
            raise ValueError("Select a desktop theme before checking Rofi")
        result = run([sys.executable, SCRIPT.with_name("check-rasi.py"),
                      ROOT / "configs",
                      HOME / ".config/hypr-local/active-theme/rofi-colors.rasi",
                      active], captured=True)
        print(result, flush=True)
        return
    else:
        raise ValueError(f"Unknown validation scope: {scope}")
    print(f"PASS: Native {scope} configuration check", flush=True)


def publish_consolidated(candidate):
    dst = ROOT / "configs/hypr/hyprland.consolidated.lua"
    if dst.is_symlink():
        raise ValueError("Refusing to overwrite a generated-file symlink")
    if dst.read_bytes() == candidate.read_bytes():
        return
    fd, temp = tempfile.mkstemp(prefix=".consolidated-", dir=dst.parent)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(candidate.read_bytes())
        os.chmod(temp, 0o644)
        os.replace(temp, dst)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)


def reload_one(scope, theme):
    if scope == "hyprland":
        run(["hyprctl", "reload"], captured=True)
        errors = run(["hyprctl", "configerrors"], captured=True)
        if errors.strip():
            raise RuntimeError(f"Hyprland reported runtime configuration errors:\n{errors}")
    elif scope in ("waybar", "kitty"):
        pids = theme.session_pids(scope)
        if pids:
            theme.signal_pids(pids, signal.SIGUSR2 if scope == "waybar" else signal.SIGUSR1)
        else:
            print(f"{scope}: no current-session process; applies on next launch.")
    elif scope == "swaync":
        if theme.session_pids("swaync"):
            run(["swaync-client", "--reload-config"], captured=True)
            run(["swaync-client", "--reload-css"], captured=True)
        else:
            print("SwayNC not running in this session; applies on next launch.")
    elif scope == "swayosd":
        # Match the already deployed theme manager's refresh behaviour,
        # without touching other sessions or starting an absent daemon.
        pids = theme.session_pids("swayosd-server")
        if pids:
            theme.signal_pids(pids, signal.SIGTERM)
            for _ in range(20):
                if not theme.session_pids("swayosd-server"):
                    break
                time.sleep(.1)
            else:
                raise RuntimeError("SwayOSD did not stop for stylesheet refresh")
            subprocess.Popen(["swayosd-server"], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
            for _ in range(30):
                if theme.session_pids("swayosd-server"):
                    break
                time.sleep(.1)
            else:
                raise RuntimeError("SwayOSD did not restart")
        else:
            print("SwayOSD not running in this session; applies on next launch.")
    print(f"PASS: {scope} reload requested", flush=True)


def validate_apply(scope, apply=False, theme=None):
    if scope not in ("all", "deferred", *SCOPES, *OPTIONAL_SCOPES):
        raise ValueError("Unknown validation scope")
    scopes = SCOPES if scope == "all" else (() if scope == "deferred" else (scope,))
    # Native checks must inspect the same files the live apps will consume.
    run(["bash", ROOT / "installer/stow-migrate.sh", "--verify"])
    validate_static()
    with tempfile.TemporaryDirectory(prefix="debianconfigs-check-") as temp:
        candidate_dir = Path(temp)
        for group in scopes:
            native_validate(group, candidate_dir)
        if not apply:
            return
        if theme is None:
            raise RuntimeError("No current Hyprland session")
        theme.ensure_unlocked()
        if "hyprland" in scopes:
            publish_consolidated(candidate_dir / "hyprland.lua")
        for group in scopes:
            if group in RELOADABLE:
                reload_one(group, theme)
    if scope == "deferred":
        print("Static checks passed. No running service restarted; this item may require a new launch or login.")
    elif scope == "rofi":
        print("Rofi checks passed; new menus read their configuration on launch.")
    elif scope in OPTIONAL_SCOPES:
        print("GTK stylesheet parsed; restart affected GTK applications if the optional overlay is enabled.")


def digest(p):
    return hashlib.sha256(p.read_bytes()).digest()


def edit(key):
    theme = require_session()
    entry = BY_KEY.get(key)
    if entry is None or entry.kind != "file":
        raise ValueError("Not an allowlisted configuration file")
    with theme.lock():
        p = target(entry)
        before = digest(p)
        print(f"Editing canonical {'local' if entry.local else 'repository'} file: {p}", flush=True)
        run(["nano", "--", p], timeout=None)
        if target(entry) != p:
            raise RuntimeError("Configuration destination changed while editing")
        if digest(p) == before:
            print("No changes to apply.", flush=True)
            return
        validate_apply(entry.scope, apply=True, theme=theme)
    notify("Configuration checks passed. Supported reloads requested; other changes apply on next launch/login.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", choices=("menu", "list", "edit", "validate", "apply"), default="menu")
    parser.add_argument("argument", nargs="?")
    args = parser.parse_args()
    if args.command == "menu":
        if args.argument:
            parser.error("menu takes no argument")
        menu()
    elif args.command == "list":
        if args.argument:
            parser.error("list takes no argument")
        for e in available_entries():
            print(f"{e.icon}  {e.label}")
    elif args.command == "edit":
        edit(args.argument)
    else:
        theme = require_session()
        with theme.lock():
            validate_apply(args.argument or "all", apply=args.command == "apply", theme=theme)
        notify("Configuration checks passed" + ("; supported reloads requested." if args.command == "apply" else "."))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, SyntaxError, subprocess.SubprocessError) as exc:
        notify(f"Configuration centre stopped: {exc}\nFix any saved edits and run validation again.", error=True)
        if len(sys.argv) > 1 and sys.argv[1] == "edit" and sys.stdin.isatty():
            with contextlib.suppress(EOFError, KeyboardInterrupt):
                input("Press Enter to close this editor terminal...")
        sys.exit(1)
