#!/usr/bin/env python3
"""Offline display, lock-boundary and power-edge tests. No real suspend/CTM."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / "configs/hypr/scripts"
sys.path.insert(0, str(SCRIPTS))
spec = importlib.util.spec_from_file_location("lid_session", SCRIPTS / "lid-session.py")
lid = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lid)


def display(name, ident, x, *, disabled=False, mirror="none"):
    return dict(name=name, id=ident, x=x, y=0, width=1920, height=1080,
                refreshRate=60.001 if ident == 0 else 60, scale=1.2 if ident == 0 else 1,
                disabled=disabled, mirrorOf=mirror, transform=0)


laptop = display("eDP-1", 0, 0)
right = display("DP-1", 1, 1600)
left = display("HDMI-A-1", 2, -1920)
extend = [laptop, right]
duplicate = [laptop, dict(right, mirrorOf="0")]
external = [dict(laptop, disabled=True), right]


class LidTests(unittest.TestCase):
    def projection(self, current, previous, closed=False, locked=False, seen=False):
        return lid.plan(lid.snapshot(current), lid.snapshot(previous),
                        lid.internal_name(current), closed, locked, seen)

    def test_suspend_edge_once_and_rearm_on_open(self):
        edge = lid.LidEdge()
        self.assertFalse(edge.observe(False, True))
        self.assertTrue(edge.observe(True, True))
        # Same closed state after an intentional USB wake, including idle sleep.
        for _ in range(10):
            self.assertFalse(edge.observe(True, True))
        self.assertFalse(edge.observe(False, True))
        self.assertTrue(edge.observe(True, True))

    def test_not_owning_active_session_no_suspend(self):
        edge = lid.LidEdge()
        self.assertFalse(edge.observe(False, False))
        self.assertFalse(edge.observe(True, False))
        self.assertFalse(edge.observe(True, True))  # login with lid already closed
        self.assertFalse(edge.observe(False, True))
        self.assertFalse(edge.observe(None, True))
        self.assertFalse(edge.observe(True, True))

    def test_open_lid_extend_and_external_only(self):
        target, primary = self.projection(extend, extend, locked=True)
        self.assertEqual(primary, "eDP-1")
        self.assertEqual(target, lid.snapshot(extend))
        target, primary = self.projection(external, external, locked=True)
        self.assertEqual(primary, "DP-1")
        self.assertTrue(target[0]["disabled"])

    def test_numeric_mirror_and_restore_after_lock(self):
        self.assertEqual(lid.snapshot(duplicate)[1]["mirror"], "eDP-1")
        target, primary = self.projection(duplicate, duplicate, locked=True)
        self.assertEqual(primary, "eDP-1")
        self.assertEqual(target[1]["mirror"], "")
        self.assertEqual(target[1]["position"], "auto-right")
        restored, _ = self.projection(extend, duplicate)
        self.assertEqual(restored, lid.snapshot(duplicate))

    def test_closed_lid_external_then_open_before_authentication(self):
        current = [laptop, right, left]
        closed, primary = self.projection(current, current, True, True, True)
        self.assertTrue(closed[0]["disabled"])
        self.assertEqual(primary, "HDMI-A-1")
        self.assertEqual({m["name"] for m in lid.independent(closed)}, {"DP-1", "HDMI-A-1"})
        # Open while still locked: move presentation to the laptop.
        opened, primary = self.projection(external, duplicate, False, True, True)
        self.assertEqual(primary, "eDP-1")
        self.assertFalse(opened[0]["disabled"])
        self.assertEqual(opened[1]["mirror"], "")
        restored, _ = self.projection(extend, duplicate, False, False, True)
        self.assertEqual(restored, lid.snapshot(duplicate))

    def test_closed_lid_normal_usage_and_reopen_restores_extend(self):
        awake, primary = self.projection(external, extend, True, False, True)
        self.assertTrue(awake[0]["disabled"])
        self.assertEqual(primary, "DP-1")
        self.assertEqual(self.projection(external, extend, False, False, True)[0],
                         lid.snapshot(extend))

    def test_external_only_preference_after_reopen_locked(self):
        target, primary = self.projection(external, external, False, True, True)
        self.assertEqual(primary, "eDP-1")
        self.assertFalse(target[0]["disabled"])
        restored, _ = self.projection(extend, external, False, False, True)
        self.assertTrue(restored[0]["disabled"])

    def test_unplug_while_locked_and_laptop_only(self):
        target, primary = self.projection([dict(laptop, disabled=True)], extend,
                                          True, True, True)
        self.assertEqual(primary, "eDP-1")
        self.assertFalse(target[0]["disabled"])
        target, primary = self.projection([right], duplicate, True, True, True)
        self.assertEqual(primary, "DP-1")
        self.assertEqual(target[0]["mirror"], "")

    def test_new_display_while_locked(self):
        target, primary = self.projection(extend, [laptop], False, True)
        self.assertEqual(primary, "eDP-1")
        self.assertFalse(target[1]["disabled"])
        restored, _ = self.projection([laptop, right, left], duplicate)
        self.assertEqual(restored[2]["mirror"], "eDP-1")

    def test_never_disable_before_primary_verified(self):
        wanted, _ = self.projection(duplicate, duplicate, True, True, True)
        with patch.object(lid, "execute_rules") as call, \
             patch.object(lid, "monitors", return_value=duplicate), \
             patch.object(lid.time, "monotonic", side_effect=[0, 2]):
            with self.assertRaises(RuntimeError):
                lid.apply_layout(lid.snapshot(duplicate), wanted)
            self.assertTrue(all(not m["disabled"] for args in call.call_args_list for m in args.args[0]))

    def test_enable_then_disable_order(self):
        wanted, _ = self.projection(duplicate, duplicate, True, True, True)
        with patch.object(lid, "execute_rules") as call, \
             patch.object(lid, "monitors", return_value=extend):
            lid.apply_layout(lid.snapshot(duplicate), wanted)
            nonempty = [args.args[0] for args in call.call_args_list if args.args[0]]
            self.assertEqual(nonempty[0][0]["name"], "DP-1")
            self.assertFalse(nonempty[0][0]["disabled"])
            self.assertTrue(nonempty[-1][0]["disabled"])

    def test_black_only_secondary_restore_when_unlocked(self):
        with tempfile.TemporaryDirectory() as tmp:
            session = lid.DisplaySession(Path(tmp) / "state.json")
            client = Mock()
            client.refresh.return_value = {"eDP-1": 8, "DP-1": 9}
            client.apply_black.return_value = set()
            with patch.object(lid, "CTMClient", return_value=client), \
                 patch.object(lid, "apply_layout"), patch.object(lid, "monitors", return_value=extend), \
                 patch.object(lid, "locked_state", return_value=True):
                session.step(extend, False, True, "auto")
                client.apply_black.assert_called_once_with({"DP-1"}, "eDP-1")
                session.step(extend, False, True, "auto")
                client.apply_black.assert_called_once()
                session.step(extend, False, False, "auto")
                client.close.assert_called_once()
                self.assertIsNone(session.saved)
                self.assertFalse(session.path.exists())

    def test_primary_change_resets_previously_black_output(self):
        with tempfile.TemporaryDirectory() as tmp:
            session = lid.DisplaySession(Path(tmp) / "state.json")
            first, second = Mock(), Mock()
            for client in (first, second):
                client.refresh.return_value = {"eDP-1": 8, "DP-1": 9}
                client.apply_black.return_value = set()
            with patch.object(lid, "CTMClient", side_effect=[first, second]):
                session.black("eDP-1", lid.snapshot(extend))
                first.apply_black.assert_called_once_with({"DP-1"}, "eDP-1")
                session.black("DP-1", lid.snapshot(extend))
                first.close.assert_called_once()
                second.apply_black.assert_called_once_with({"eDP-1"}, "DP-1")

    def test_blackout_failure_and_missing_primary_fail_open_visually(self):
        with tempfile.TemporaryDirectory() as tmp:
            session = lid.DisplaySession(Path(tmp) / "state.json")
            client = Mock()
            client.refresh.return_value = {"DP-1": 9}
            with patch.object(lid, "CTMClient", return_value=client):
                session.black("eDP-1", lid.snapshot(extend))
                client.apply_black.assert_not_called()
                client.close.assert_called_once()
            client.reset_mock()
            client.refresh.return_value = {"DP-1": 9, "eDP-1": 8}
            client.apply_black.side_effect = RuntimeError("CTM blocked")
            with patch.object(lid, "CTMClient", return_value=client):
                session.black("eDP-1", lid.snapshot(extend))
                client.close.assert_called_once()
                self.assertIsNone(session.mask)

    def test_crash_recovery_retains_original_layout(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "state.json"
            session = lid.DisplaySession(path)
            session.capture(lid.snapshot(duplicate), True)
            recovered = lid.DisplaySession(path)
            self.assertEqual(recovered.saved, lid.snapshot(duplicate))
            self.assertTrue(recovered.closed_seen)

    def test_ctm_zero_matrix_not_all_outputs_and_v2_blocked(self):
        import lock_blackout as wire
        client = object.__new__(wire.CTMClient)
        client.manager = 10
        client.blocked = False
        client.refresh = Mock(return_value={"eDP-1": 8, "DP-1": 9})
        client.send, client.sync = Mock(), Mock()
        self.assertEqual(client.apply_black({"DP-1"}, "eDP-1"), set())
        client.send.assert_any_call(10, 0, wire.uint(9, *([0] * 9)))
        client.send.assert_any_call(10, 1)
        client.send.reset_mock()
        with self.assertRaises(RuntimeError):
            client.apply_black({"eDP-1", "DP-1"}, "eDP-1")
        client.send.assert_not_called()
        client.blocked = True
        with self.assertRaises(RuntimeError):
            client.apply_black({"DP-1"}, "eDP-1")
        client.send.assert_not_called()

    def test_no_suspend_without_confirmed_lock(self):
        with patch.object(lid, "locked_state", return_value=False), \
             patch.object(lid, "lid_state", return_value=True), \
             patch.object(lid.time, "monotonic", side_effect=[0, 5]), \
             patch.object(lid, "run") as call:
            with self.assertRaises(RuntimeError):
                lid.request_suspend()
            call.assert_called_once_with("loginctl", "lock-session")

    def test_confirmed_lock_then_suspend_with_closed_lid(self):
        with patch.object(lid, "locked_state", side_effect=[False, True]), \
             patch.object(lid, "lid_state", return_value=True), \
             patch.object(lid, "run") as call:
            lid.request_suspend()
            self.assertEqual(call.call_args_list[-1].args, ("systemctl", "suspend"))

    def test_unsafe_connectors_rejected(self):
        with self.assertRaises(ValueError):
            lid.snapshot([dict(laptop, name='DP-1"; command')])

    def test_lock_state_unknown_never_treated_as_unlocked_or_locked(self):
        with patch.object(lid, "run", return_value="unknown"):
            with self.assertRaises(RuntimeError):
                lid.locked_state()


if __name__ == "__main__":
    unittest.main(verbosity=2)
