#!/usr/bin/env python3
"""Active Hyprland session: edge-triggered lid suspend and secure display handoff.

Hyprlock/PAM remain the actual lock, and hypridle waits for that lock before
sleep. The temporary color transform merely obscures secondary lock surfaces.
No unlock command, locker termination, firmware or backlight control.
"""
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time

sys.dont_write_bytecode = True  # Stow points at the Git checkout
from lock_blackout import CTMClient

NAME = re.compile(r"[A-Za-z0-9_.-]+\Z")
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def run(*args, timeout=4):
    return subprocess.run(args, check=True, text=True, capture_output=True,
                          timeout=timeout).stdout.strip()


def log(message):
    print("Display/lid:", message, file=sys.stderr, flush=True)


def internal_name(monitors, configured="auto"):
    names = {m["name"] for m in monitors}
    if configured in names:
        return configured
    return next((name for name in sorted(names)
                 if re.match(r"^(edp|lvds|dsi)(-|$)", name, re.I)), None)


def hardware_override():
    try:
        for line in (CONFIG / "hypr-local/hardware.conf").read_text().splitlines():
            match = re.fullmatch(r"\s*INTERNAL_OUTPUT\s*=\s*(.*?)\s*", line)
            if match:
                return match[1]
    except OSError:
        pass
    return "auto"


def mirror_name(m, monitors):
    value = m.get("mirrorOf")
    if value in ("none", "", None, -1, "-1"):
        return ""
    return next((x["name"] for x in monitors
                 if x["name"] == str(value) or str(x.get("id")) == str(value)), "")


def snapshot(monitors):
    """Only copy validated geometry, not arbitrary compositor text into Lua."""
    result = []
    for m in monitors:
        name = m["name"]
        if not NAME.fullmatch(name):
            raise ValueError("Invalid connector name")
        width, height = int(m.get("width", 0)), int(m.get("height", 0))
        rate, scale = float(m.get("refreshRate", 60)), float(m.get("scale", 1))
        if not math.isfinite(rate) or not math.isfinite(scale):
            raise ValueError("Invalid mode")
        transform = int(m.get("transform", 0))
        result.append(dict(name=name, disabled=bool(m.get("disabled", False)),
                           mirror=mirror_name(m, monitors),
                           mode=f"{width}x{height}@{rate:.5f}" if width > 0 and height > 0 and rate > 0 else "preferred",
                           scale=scale if 0.5 <= scale <= 4 else 1,
                           x=int(m.get("x", 0)), y=int(m.get("y", 0)),
                           position=f'{int(m.get("x", 0))}x{int(m.get("y", 0))}',
                           transform=transform if 0 <= transform <= 7 else 0))
    return result


def ordered(items):
    return sorted(items, key=lambda x: (x["x"], x["y"], x["name"]))


def independent(items):
    return [m for m in items if not m["disabled"] and not m["mirror"]]


def plan(current, saved, internal, lid_closed, locked, closed_during_override):
    """Return a temporary layout and preferred lock output.

    current/saved are normalized snapshots. Only existing connectors can be
    targeted. An explicit external-only mode is restored after authentication.
    """
    before = {m["name"]: m for m in saved}
    target = [dict(before.get(m["name"], m)) for m in current]
    names = {m["name"] for m in target}
    original_internal = before.get(internal, {})
    original_mirror = any(m["mirror"] for m in saved)
    laptop_only = bool(internal and original_internal and not original_internal["disabled"]
                       and any(m["name"] != internal for m in saved)
                       and all(m["disabled"] for m in saved if m["name"] != internal))
    for m in target:
        if m["name"] not in before and m["name"] != internal:
            if original_mirror and internal in names:
                m.update(disabled=False, mirror=internal)
            elif laptop_only:
                m.update(disabled=True, mirror="")
        if m["mirror"] not in names:
            m["mirror"] = ""
    others = ordered([m for m in target if m["name"] != internal])
    laptop = next((m for m in target if m["name"] == internal), None)

    if lid_closed and others:
        # All attached external screens become independently usable while
        # docked with the lid shut. Retain the saved geometry where possible.
        for m in others:
            if m["disabled"] or m["mirror"]:
                m["position"] = "auto-right"
            m.update(disabled=False, mirror="")
        if laptop:
            laptop.update(disabled=True, mirror="")
    elif locked:
        if laptop and closed_during_override:
            # Lid reopened before authentication, irrespective of the
            # original external-only preference. Restore it after unlocking.
            if laptop["disabled"]:
                laptop["position"] = "auto-left"
            laptop.update(disabled=False, mirror="")
        # A mirror destination has no separate Wayland lock surface. Break the
        # mirror only while the compositor is already securely locked.
        for m in target:
            if not m["disabled"] and m["mirror"]:
                m.update(mirror="", position="auto-right")
    if not independent(target) and target:
        fallback = laptop or ordered(target)[0]
        fallback.update(disabled=False, mirror="", position="auto-right")
    visible = independent(target)
    primary = next((m["name"] for m in visible if m["name"] == internal), None)
    if lid_closed and others:
        primary = next((m["name"] for m in ordered(visible) if m["name"] != internal), primary)
    if primary is None and visible:
        primary = ordered(visible)[0]["name"]
    return target, primary


def layout_key(m):
    # Modes/geometry matter for restoration; auto positions are requests, so
    # compare the desired position to the actual position only if explicit.
    return (m["name"], m["disabled"], m["mirror"], m["mode"], m["scale"],
            m["transform"], m["position"])


def needs_change(actual, wanted):
    if actual["disabled"] != wanted["disabled"]:
        return True
    if wanted["disabled"]:
        return False
    if actual["mirror"] != wanted["mirror"]:
        return True
    if wanted["mirror"]:
        return False
    if wanted["mode"] != "preferred" and actual["mode"] != wanted["mode"]:
        return True
    if actual["scale"] != wanted["scale"] or actual["transform"] != wanted["transform"]:
        return True
    return not wanted["position"].startswith("auto") and actual["position"] != wanted["position"]


def rule(m):
    if not NAME.fullmatch(m["name"]) or (m["mirror"] and not NAME.fullmatch(m["mirror"])):
        raise ValueError("Invalid connector")
    out = json.dumps(m["name"])
    if m["disabled"]:
        return f"hl.monitor({{ output={out}, disabled=true }})"
    mode, position, mirror = (json.dumps(m[k]) for k in ("mode", "position", "mirror"))
    return (f"hl.monitor({{ output={out}, disabled=false, mode={mode}, "
            f"position={position}, scale={float(m['scale'])}, transform={int(m['transform'])}, mirror={mirror} }})")


def monitors():
    return json.loads(run("hyprctl", "-j", "monitors", "all"))


def execute_rules(items):
    if not items:
        return
    code = "\n".join(rule(m) for m in items)
    code += "\nhl.exec_scheduled_prop_refresh_immediately()"
    if run("hyprctl", "eval", code) != "ok":
        raise RuntimeError("Monitor configuration rejected")


def apply_layout(current, wanted):
    old = {m["name"]: m for m in current}
    changed = [m for m in wanted if needs_change(old[m["name"]], m)]
    if not changed:
        return
    # Never remove the last usable output. Establish independent sources
    # before mirrors and verify one exists before disabling other outputs.
    execute_rules([m for m in changed if not m["disabled"] and not m["mirror"]])
    keep = {m["name"] for m in independent(wanted)}
    deadline = time.monotonic() + 1.5
    while not keep <= {m["name"] for m in independent(snapshot(monitors()))}:
        if time.monotonic() >= deadline:
            raise RuntimeError("Desired display not ready; refusing to disable outputs")
        time.sleep(0.1)
    execute_rules([m for m in changed if not m["disabled"] and m["mirror"]])
    enabled_sources = {m["name"] for m in independent(snapshot(monitors()))}
    if not keep & enabled_sources:
        raise RuntimeError("Desired primary not ready; refusing to disable outputs")
    execute_rules([m for m in changed if m["disabled"]])


def lid_state():
    try:
        states = [p.read_text().split()[-1].lower()
                  for p in Path("/proc/acpi/button/lid").glob("*/state")]
    except (OSError, IndexError):
        return None
    if "closed" in states:
        return True
    if states and all(s == "open" for s in states):
        return False
    return None


def locked_state():
    value = run("hyprctl", "locked").lower()
    if value in ("yes", "true", "1", "locked"):
        return True
    if value in ("no", "false", "0", "unlocked"):
        return False
    raise RuntimeError(f"Unrecognized compositor lock state: {value!r}")


class LidEdge:
    """Only a genuine open→closed transition is a suspend request."""
    def __init__(self):
        self.previous = None

    def observe(self, closed, owns_switch):
        if not owns_switch or closed is None:
            self.previous = None
            return False
        suspend = self.previous is False and closed is True
        self.previous = closed
        return suspend


class Login:
    """Own only the low-level lid switch while our local session is active.

    The returned inhibitor is an FD owned by this process, automatically
    released on a crash. It does NOT inhibit manual/idle sleep.
    """
    def __init__(self):
        from gi.repository import Gio, GLib
        self.Gio, self.GLib = Gio, GLib
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self.fd = None
        self.session = os.environ.get("XDG_SESSION_ID") or "self"

    def active(self):
        try:
            values = run("loginctl", "show-session", self.session,
                         "-p", "Active", "-p", "Type", "-p", "Remote")
            return set(("Active=yes", "Type=wayland", "Remote=no")) <= set(values.splitlines())
        except (OSError, subprocess.SubprocessError):
            return False

    def acquire(self):
        if self.fd is not None:
            return True
        try:
            G, L = self.Gio, self.GLib
            result, fds = self.bus.call_with_unix_fd_list_sync(
                "org.freedesktop.login1", "/org/freedesktop/login1",
                "org.freedesktop.login1.Manager", "Inhibit",
                L.Variant("(ssss)", ("handle-lid-switch", "DebianConfigs Hyprland",
                                      "Suspend once on lid closure; allow deliberate closed-lid wake",
                                      "block")),
                L.VariantType.new("(h)"), G.DBusCallFlags.NONE, 2000, None, None)
            self.fd = fds.get(result.unpack()[0])
            return True
        except Exception as exc:
            log(f"Cannot acquire lid switch; leaving logind in control: {exc}")
            return False

    def release(self):
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None


def request_suspend():
    # Hypridle's genuine lock notification remains the sleep gate; here also
    # verify the session has locked before requesting our edge-triggered sleep.
    if not locked_state():
        run("loginctl", "lock-session")
        deadline = time.monotonic() + 4
        while not locked_state():
            if lid_state() is not True:
                return
            if time.monotonic() >= deadline:
                raise RuntimeError("Lock not confirmed; lid suspend not requested")
            time.sleep(0.1)
    if lid_state() is True:
        run("systemctl", "suspend", timeout=10)


class DisplaySession:
    def __init__(self, path):
        self.path = path
        self.saved = None
        self.closed_seen = False
        self.mask = None
        self.mask_key = None
        self.retry_after = 0.0
        self.last_plan_key = None
        self.plan_attempts = 0
        self.plan_retry_after = 0.0
        if path.is_file():
            state = json.loads(path.read_text())
            self.saved = state["saved"]
            self.closed_seen = bool(state["closed_seen"])

    def persist(self):
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(dict(saved=self.saved, closed_seen=self.closed_seen)))
        os.replace(tmp, self.path)

    def unmask(self):
        if self.mask:
            self.mask.close()
        self.mask = None
        self.mask_key = None

    def black(self, primary, current):
        visible = {m["name"] for m in independent(current)}
        names = visible - {primary}
        # Never black every available output, including when a monitor is
        # disconnected between deciding the layout and querying Wayland.
        if primary not in visible or not names:
            self.unmask()
            return
        if time.monotonic() < self.retry_after:
            return
        try:
            if self.mask is None:
                self.mask = CTMClient()
            advertised = self.mask.refresh()
            if primary not in advertised or not names <= set(advertised):
                self.unmask()
                return
            key = (primary, tuple(sorted(advertised.items())))
            if self.mask_key != key:
                if self.mask_key is not None:
                    # Previously masked output may now be the primary. Reset
                    # the old matrices before applying the new mask.
                    self.unmask()
                    self.mask = CTMClient()
                    advertised = self.mask.refresh()
                    if primary not in advertised or not names <= set(advertised):
                        self.unmask()
                        return
                    key = (primary, tuple(sorted(advertised.items())))
                if self.mask.apply_black(names, primary):
                    raise RuntimeError("Wayland output changed during blackout")
                self.mask_key = key
                log(f"Lock visible on {primary}; black secondary outputs: {', '.join(sorted(names))}")
        except (OSError, RuntimeError, ValueError) as exc:
            self.unmask()
            self.retry_after = time.monotonic() + 15
            log(f"Secondary blackout unavailable; native secure lock remains visible: {exc}")

    def capture(self, current, closed):
        if self.saved is None:
            self.saved = current
            self.closed_seen = bool(closed)
            self.persist()

    def step(self, raw, closed, locked, configured):
        current = snapshot(raw)
        if not current:
            self.last_plan_key = None
            self.unmask()
            return
        internal = internal_name(raw, configured)
        if not locked:
            self.unmask()
        if self.saved is None:
            if not locked and not (closed and internal):
                return
            self.capture(current, closed)
        if closed and not self.closed_seen:
            self.closed_seen = True
            self.persist()

        desired, primary = plan(current, self.saved, internal,
                                closed, locked, self.closed_seen)
        # A disappearing display/changed mode invalidates the plan. Avoid
        # repeatedly fighting hardware that rejected an identical change.
        key = (tuple(layout_key(m) for m in current),
               tuple(layout_key(m) for m in desired))
        if key != self.last_plan_key:
            self.last_plan_key = key
            self.plan_attempts = 0
            self.plan_retry_after = 0.0
        if any(needs_change(m, wanted) for m, wanted in zip(current, desired)):
            if self.plan_attempts < 3 and time.monotonic() >= self.plan_retry_after:
                self.plan_attempts += 1
                self.plan_retry_after = time.monotonic() + 2
                try:
                    apply_layout(current, desired)
                except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
                    self.unmask()
                    log(f"Display handoff deferred: {exc}")
                    return

        actual = snapshot(monitors())
        if locked:
            # Recheck the real compositor lock before any temporary masking.
            if locked_state():
                self.black(primary, actual)
            else:
                self.unmask()
        elif not closed:
            by_name = {m["name"]: m for m in actual}
            if all(m["name"] in by_name and not needs_change(by_name[m["name"]], m)
                   for m in desired):
                self.saved = None
                self.closed_seen = False
                self.last_plan_key = None
                self.path.unlink(missing_ok=True)

    def close(self):
        self.unmask()


def runtime():
    signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    root = Path(os.environ["XDG_RUNTIME_DIR"])
    token = hashlib.sha256(signature.encode()).hexdigest()[:20]
    return root / ("debianconfigs-lid-" + token), root / "hypr" / signature / ".socket.sock"


def watch():
    base, socket = runtime()
    with base.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        edge = LidEdge()
        display = DisplaySession(base.with_suffix(".json"))
        login = Login()
        configured = hardware_override()
        active = False
        last_open = None
        next_open_snapshot = 0.0
        next_session_check = 0.0
        next_inhibit = 0.0
        try:
            while socket.is_socket():
                now = time.monotonic()
                if now >= next_session_check:
                    active = login.active()
                    next_session_check = now + 2
                closed = lid_state()
                if not active or closed is None:
                    login.release()
                    edge.observe(None, False)
                    display.unmask()
                    if not active:
                        last_open = None
                else:
                    if login.fd is None and now >= next_inhibit:
                        login.acquire()
                        next_inhibit = now + 15
                    if edge.observe(closed, login.fd is not None):
                        try:
                            # Save topology before the lock/sleep and any
                            # compositor output reconfiguration on resume.
                            raw = monitors()
                            current = snapshot(raw)
                            internal = internal_name(raw, configured) or internal_name(last_open or [], configured)
                            actual_laptop = next((m for m in current if m["name"] == internal), None)
                            prior_laptop = next((m for m in (last_open or [])
                                                 if m["name"] == internal), None)
                            if (prior_laptop and not prior_laptop["disabled"]
                                    and (not actual_laptop or actual_laptop["disabled"])):
                                current = last_open
                            if current:
                                display.capture(current, True)
                            request_suspend()
                            closed = lid_state()
                        except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
                            log(exc)
                if active:
                    try:
                        locked = locked_state()
                        if locked or closed or display.saved is not None:
                            display.step(monitors(), bool(closed), locked, configured)
                        elif now >= next_open_snapshot:
                            # A lid event can precede the compositor's monitor
                            # event; keep the most recent normal open layout.
                            last_open = snapshot(monitors())
                            next_open_snapshot = now + 1
                    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
                        display.unmask()
                        log(exc)
                time.sleep(0.5)
        finally:
            display.close()
            login.release()


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("watch", "status"):
        print("Usage: lid-session.py watch|status", file=sys.stderr)
        return 2
    try:
        if sys.argv[1] == "status":
            base, _ = runtime()
            print(json.dumps(dict(lid=lid_state(), locked=locked_state(),
                                  monitors=snapshot(monitors()),
                                  saved=(json.loads(base.with_suffix(".json").read_text())
                                         if base.with_suffix(".json").is_file() else None)), indent=2))
        else:
            def stop(_signal, _frame):
                raise SystemExit(0)
            signal.signal(signal.SIGTERM, stop)
            watch()
    except BlockingIOError:
        pass
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError, ImportError) as exc:
        log(exc)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
