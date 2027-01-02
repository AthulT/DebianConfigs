#!/usr/bin/python3 -I
"""Render a fresh DebianConfigs greetd template or alter only its ANSI palette.

The installed root-owned copy supports apply NAME against fixed system paths.
No external configuration path can be passed to apply.
"""
import argparse
import fcntl
import os
from pathlib import Path
import shlex
import stat
import subprocess
import sys
import tempfile
import tomllib

THEMES = {
    "mocha": "border=magenta;text=white;time=cyan;container=black;title=magenta;greet=white;prompt=cyan;input=white;action=cyan;button=yellow",
    "dune": "border=yellow;text=white;time=yellow;container=black;title=yellow;greet=white;prompt=cyan;input=white;action=cyan;button=yellow",
    "hyprland": "border=cyan;text=white;time=green;container=black;title=cyan;greet=white;prompt=green;input=white;action=cyan;button=yellow",
}
MARKER = "# DebianConfigs: fresh-install login manager."
COMMAND_PREFIX = (
    "/usr/bin/tuigreet --cmd /usr/bin/start-hyprland --time "
    "--time-format '%A, %d %B %Y  %H:%M' --greeting 'Welcome to Debian' "
    "--width 60 --container-padding 2 --prompt-padding 1 "
    "--remember --remember-user-session --theme "
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def render(text, name):
    require(name in THEMES, "Unknown theme")
    require(text.splitlines() and text.splitlines()[0] == MARKER,
            "Not a DebianConfigs-managed greetd configuration")
    data = tomllib.loads(text)
    require(set(data) == {"terminal", "default_session"} and data["terminal"] == {"vt": 7},
            "Custom greetd configuration; not overwriting")
    session = data["default_session"]
    require(set(session) == {"user", "command"} and session["user"] == "_greetd",
            "Custom greetd session; not overwriting")
    valid = [COMMAND_PREFIX + "'" + value + "'" for value in THEMES.values()]
    require(session["command"] in valid, "Custom tuigreet command; not overwriting")
    argv = shlex.split(session["command"])
    old = argv[-1]
    require(text.count("'" + old + "'") == 1, "Ambiguous theme entry")
    result = text.replace("'" + old + "'", "'" + THEMES[name] + "'", 1)
    updated = tomllib.loads(result)
    require(updated["default_session"]["command"] == COMMAND_PREFIX + "'" + THEMES[name] + "'",
            "Unexpected generated command")
    return result


def protected(path, is_dir=False, uid=0):
    """Require non-symlink, privileged, non-writable-by-others paths."""
    for parent in reversed(path.parents):
        st = parent.lstat()
        require(stat.S_ISDIR(st.st_mode) and st.st_uid == uid and not st.st_mode & 0o022,
                f"Unsafe privileged ancestor: {parent}")
    st = path.lstat()
    expected = stat.S_ISDIR if is_dir else stat.S_ISREG
    require(expected(st.st_mode) and st.st_uid == uid and not st.st_mode & 0o022,
            f"Unsafe privileged object: {path}")
    return st


def unit_property(unit, prop):
    return subprocess.run(
        ["/usr/bin/systemctl", "show", unit, "-p", prop, "--value"],
        check=True, text=True, capture_output=True, timeout=10
    ).stdout.strip()


def apply_system(name):
    require(os.geteuid() == 0, "System greeter changes require sudo")
    default = Path("/etc/X11/default-display-manager")
    dest = Path("/etc/greetd/config.toml")
    original = dest.with_name(dest.name + ".debianconfigs-original")
    protected(default)
    require(default.read_text().strip() in {"greetd", "/usr/sbin/greetd", "/usr/bin/greetd"},
            "greetd is not the selected display manager; leaving it unchanged")
    require(unit_property("display-manager.service", "LoadState") == "loaded" and
            Path(unit_property("display-manager.service", "FragmentPath")).name == "greetd.service" and
            unit_property("greetd.service", "LoadState") == "loaded",
            "Active display-manager selection is uncertain; refusing change")
    protected(dest.parent, is_dir=True)
    # Lock the directory inode (not the config inode that is atomically replaced).
    fd = os.open(dest.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        st = protected(dest)
        protected(original)
        require(st.st_nlink == 1, "Unexpected hard-linked greetd configuration")
        before = dest.read_text()
        after = render(before, name)
        if before == after:
            print("Tuigreet already uses the requested theme; no changes.")
            return
        with tempfile.NamedTemporaryFile(mode="w", dir=dest.parent, prefix=".debianconfigs-theme-",
                                         delete=False, encoding="utf-8") as tmp:
            staged = Path(tmp.name)
            try:
                tmp.write(after)
                tmp.flush()
                os.fchmod(tmp.fileno(), stat.S_IMODE(st.st_mode))
                os.fchown(tmp.fileno(), st.st_uid, st.st_gid)
                os.fsync(tmp.fileno())
                # Detect modifications before replacing the file.
                require(dest.read_text() == before and protected(dest).st_ino == st.st_ino,
                        "greetd configuration changed concurrently")
                os.replace(staged, dest)
                os.fsync(fd)
            finally:
                staged.unlink(missing_ok=True)
        print(f"Tuigreet theme: {name}. No service restarted; reboot when convenient.")
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("render", "apply"))
    parser.add_argument("theme", choices=THEMES)
    parser.add_argument("template", nargs="?")
    args = parser.parse_args()
    if args.action == "render":
        require(args.template is not None, "Template required for render")
        print(render(Path(args.template).read_text(), args.theme), end="")
    else:
        require(args.template is None, "apply does not accept arbitrary paths")
        apply_system(args.theme)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(f"Tuigreet theme refused: {exc}", file=sys.stderr)
        sys.exit(1)
