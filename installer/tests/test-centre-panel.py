#!/usr/bin/python3
"""State, layout and real D-Bus transport regression (no Wayland display required)."""
import importlib.util
import json
from pathlib import Path
import selectors
import subprocess
import sys
import unittest

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "configs/waybar/scripts/centre-panel.py"
spec = importlib.util.spec_from_file_location("centre_panel", SCRIPT)
panel = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = panel
spec.loader.exec_module(panel)


class StateTests(unittest.TestCase):
    def test_notification_lifecycle(self):
        bell = panel.Bell()
        def step(count, opened, icon, **kw):
            bell.update(count, False, opened, False, **kw)
            self.assertEqual(bell.payload()["text"], icon)
        step(0, False, "", event=False)
        step(1, False, panel.BELL_DOT)
        step(1, True, panel.BELL)
        step(1, False, panel.BELL)
        step(2, False, panel.BELL_DOT)
        step(2, True, panel.BELL)
        step(3, True, panel.BELL)
        step(3, False, panel.BELL)
        step(0, False, "")
        step(1, False, panel.BELL_DOT)

    def test_same_count_replacement(self):
        bell = panel.Bell()
        bell.update(1, False, True, False)
        bell.update(1, False, False, False)
        bell.update(1, False, False, False)
        self.assertTrue(bell.unread)

    def test_dismissal_and_quiet_state(self):
        bell = panel.Bell()
        bell.update(2, False, True, False)
        bell.update(2, False, False, False)
        bell.update(1, False, False, False)
        self.assertFalse(bell.unread)
        bell.update(1, False, False, False, dismissed=True)
        self.assertFalse(bell.unread)
        bell.update(1, True, False, False)
        self.assertFalse(bell.unread)
        self.assertIn("quiet", bell.payload()["class"])
        bell.update(2, True, False, False)
        self.assertTrue(bell.unread)
        bell.update(0, True, False, False)
        self.assertEqual(bell.payload()["text"], "")

    def test_layout(self):
        cfg = json.loads((ROOT / "configs/swaync/config.json").read_text())
        self.assertEqual(cfg["widgets"][0], "calendar")
        self.assertEqual(cfg["widgets"][-1], "notifications")
        self.assertEqual(cfg["positionX"], "right")  # popups remain at the right
        self.assertEqual(cfg["control-center-positionX"], "center")
        self.assertEqual(cfg["control-center-margin-left"], cfg["control-center-margin-right"])
        self.assertTrue(cfg["control-center-exclusive-zone"])
        self.assertTrue(cfg["widget-config"]["calendar"]["show-heading"])

    def test_reconnect_existing_history(self):
        bell = panel.Bell()
        bell.update(3, False, False, False, event=False)
        self.assertTrue(bell.unread)
        bell = panel.Bell()
        bell.update(3, False, True, False, event=False)
        self.assertFalse(bell.unread)


XML = """
<node><interface name="org.erikreider.swaync.cc">
 <method name="GetSubscribeData"><arg type="(bbub)" direction="out"/></method>
 <method name="GetVisibility"><arg type="b" direction="out"/></method>
 <method name="SetVisibility"><arg type="b" direction="in"/></method>
 <method name="SetCcMonitor"><arg type="s" direction="in"/><arg type="b" direction="out"/></method>
 <method name="TestState"><arg type="u" direction="in"/><arg type="b" direction="in"/><arg type="b" direction="in"/><arg type="b" direction="in"/></method>
 <signal name="SubscribeV2"><arg type="u"/><arg type="b"/><arg type="b"/><arg type="b"/></signal>
</interface></node>
"""


def fake_service():
    from gi.repository import Gio, GLib
    loop = GLib.MainLoop()
    connection = Gio.bus_get_sync(Gio.BusType.SESSION)
    state = [0, False, False, False]
    node = Gio.DBusNodeInfo.new_for_xml(XML)

    def emit():
        connection.emit_signal(None, panel.OBJECT, panel.BUS,
                               "SubscribeV2", GLib.Variant("(ubbb)", tuple(state)))

    def method(_conn, _sender, _path, _iface, name, args, invocation):
        if name == "GetSubscribeData":
            count, dnd, opened, inhibited = state
            invocation.return_value(GLib.Variant("((bbub))", ((dnd, opened, count, inhibited),)))
        elif name == "GetVisibility":
            invocation.return_value(GLib.Variant("(b)", (state[2],)))
        elif name == "SetVisibility":
            state[2], = args.unpack()
            emit()
            invocation.return_value(None)
        elif name == "SetCcMonitor":
            invocation.return_value(GLib.Variant("(b)", (True,)))
        elif name == "TestState":
            state[:] = args.unpack()
            emit()
            invocation.return_value(None)

    connection.register_object(panel.OBJECT, node.interfaces[0], method, None, None)
    handle = Gio.bus_own_name_on_connection(connection, panel.BUS, Gio.BusNameOwnerFlags.NONE,
                                            lambda *_: print("READY", flush=True), None)
    try:
        loop.run()
    finally:
        Gio.bus_unown_name(handle)


def read_line(process):
    with selectors.DefaultSelector() as selector:
        selector.register(process.stdout, selectors.EVENT_READ)
        if not selector.select(5):
            raise AssertionError("Timed out waiting for D-Bus test output")
        line = process.stdout.readline()
        if not line:
            raise AssertionError("Unexpected process exit")
        return line


def transport_test():
    from gi.repository import GLib
    service = subprocess.Popen([sys.executable, __file__, "--fake-service"], stdout=subprocess.PIPE,
                               text=True, bufsize=1)
    watcher = None
    try:
        assert read_line(service).strip() == "READY"
        watcher = subprocess.Popen([sys.executable, str(SCRIPT), "watch"],
                                   stdout=subprocess.PIPE, text=True, bufsize=1)
        def expect(icon):
            data = json.loads(read_line(watcher))
            assert data["text"] == icon, data
        def step(count, opened=False, dnd=False, inhibited=False):
            panel.proxy_call(panel.make_proxy(), "TestState",
                             GLib.Variant("(ubbb)", (count, dnd, opened, inhibited)))
        expect("")
        step(1)
        expect(panel.BELL_DOT)
        # Native SwayNC panel opening: emit the same D-Bus visibility update.
        panel.proxy_call(panel.make_proxy(), "SetVisibility", GLib.Variant("(b)", (True,)))
        expect(panel.BELL)
        step(2, True)
        expect(panel.BELL)
        panel.proxy_call(panel.make_proxy(), "SetVisibility", GLib.Variant("(b)", (False,)))
        # Closing changes no visible bell payload; no redundant output expected.
        step(3)
        expect(panel.BELL_DOT)
        step(0)
        expect("")
        step(1)
        expect(panel.BELL_DOT)
        service.terminate()
        service.wait(timeout=5)
        expect("")  # Daemon disappeared: no stale bell
        service = subprocess.Popen([sys.executable, __file__, "--fake-service"],
                                   stdout=subprocess.PIPE, text=True, bufsize=1)
        assert read_line(service).strip() == "READY"
        step(1)
        expect(panel.BELL_DOT)
        print("PASS: Real D-Bus signal, visibility, clear and service reconnection")
    finally:
        for proc in (watcher, service):
            if proc is not None and proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)


if __name__ == "__main__":
    if "--fake-service" in sys.argv:
        fake_service()
    elif "--transport" in sys.argv:
        transport_test()
    else:
        suite = unittest.defaultTestLoader.loadTestsFromTestCase(StateTests)
        if not unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful():
            sys.exit(1)
        if "--state-only" not in sys.argv:
            subprocess.run(["dbus-run-session", "--", sys.executable, __file__, "--transport"],
                           check=True)
