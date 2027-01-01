#!/usr/bin/env python3
"""Pure and mocked regressions: no audio server or live files."""
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, ROOT / "configs/hypr/scripts" / file)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


audio = load("audio_routing", "audio-routing.py")


def port(name, availability, typ, priority=100, **props):
    return dict(name=name, availability=availability, type=typ,
                priority=priority, properties=props)


def node(name, index, card, active, **props):
    return dict(name=name, index=index, card=card, active_port=active,
                description=name, state="SUSPENDED", properties=props)


speaker = node("alsa_output.HiFi__Speaker__sink", 62, 49, "[Out] Speaker")
hdmi1 = node("alsa_output.HiFi__HDMI1__sink", 61, 49, "[Out] HDMI1")
hdmi2 = node("alsa_output.HiFi__HDMI2__sink", 60, 49, "[Out] HDMI2")
hdmi3 = node("alsa_output.HiFi__HDMI3__sink", 59, 49, "[Out] HDMI3")
mic = node("alsa_input.HiFi__Mic1__source", 64, 49, "[In] Mic1")
mic2 = node("alsa_input.HiFi__Mic2__source", 63, 49, "[In] Mic2")
bt = node("bluez_output.00_11_22_33_44_55.1", 102, 99, "")
btmic = node("bluez_input.00_11_22_33_44_55.0", 103, 99, "")
btcard = dict(index=99, name="bluez_card.00_11_22_33_44_55",
              active_profile="a2dp-sink", profiles={
                  "a2dp-sink": {"available": "yes", "description": "High fidelity"},
                  "headset-head-unit": {"available": "yes", "description": "Headset"},
                  "headset-head-unit-unavailable": {"available": "no"},
                  "off": {"available": "yes"}})


def state(h1=False, h2=False, headset=False, handsfree=False,
          default=speaker["name"], capture=mic["name"]):
    card = dict(index=49, name="alsa_card.sof", ports=[
        port("[Out] HDMI1", "available" if h1 else "not available", "HDMI", 500,
             **{"device.product.name": "T23C350"}),
        port("[Out] HDMI2", "yes" if h2 else "no", "HDMI", 600),
        port("[Out] HDMI3", "no", "HDMI", 700),
        port("[Out] Speaker", "unknown", "Speaker"),
        port("[In] Mic1", "unknown", "Mic"),
        port("[In] Mic2", "not available", "Mic"),
    ])
    cards = [card] + ([btcard] if headset else [])
    outputs = audio.endpoints([speaker, hdmi1, hdmi2, hdmi3] + ([bt] if headset else []), cards)
    inputs = audio.endpoints([mic, mic2, dict(mic, name="test.monitor")] +
                             ([btmic] if headset and handsfree else []), cards, True)
    return audio.Snapshot(outputs, inputs, cards, default, capture)


class AudioTests(unittest.TestCase):
    def setUp(self):
        self.policy = audio.RoutingPolicy()

    def route(self, snapshot, output, source=mic["name"]):
        sink, micdev = self.policy.choose(snapshot)
        self.assertEqual(sink.name if sink else None, output)
        self.assertEqual(micdev.name if micdev else None, source)
        self.policy.applied(sink, micdev)

    def test_real_intel_ucm_availability(self):
        s = state(h1=True)
        self.assertEqual({e.name for e in s.outputs}, {speaker["name"], hdmi1["name"]})
        self.assertEqual([e.name for e in s.inputs], [mic["name"]])
        self.assertIn("T23C350", s.outputs[0].label)
        self.route(s, hdmi1["name"])

    def test_latest_display_and_disconnect(self):
        self.route(state(), speaker["name"])
        self.route(state(h1=True), hdmi1["name"])
        self.route(state(h1=True, h2=True, default=hdmi1["name"]), hdmi2["name"])
        # WirePlumber already reverted to speaker before our observation.
        self.route(state(h1=True), hdmi1["name"])
        self.route(state(default=hdmi1["name"]), speaker["name"])

    def test_manual_override_respected(self):
        self.route(state(h1=True), hdmi1["name"])
        self.route(state(h1=True), speaker["name"])
        self.route(state(h1=True), speaker["name"])
        self.route(state(h1=True, h2=True), hdmi2["name"])

    def test_bluetooth_a2dp_and_delayed_microphone(self):
        self.route(state(h1=True), hdmi1["name"])
        self.route(state(h1=True, headset=True, default=hdmi1["name"]), bt["name"])
        self.route(state(h1=True, headset=True, handsfree=True,
                         default=bt["name"]), bt["name"], btmic["name"])
        # Manual microphone choice must survive an unrelated volume event.
        self.route(state(h1=True, headset=True, handsfree=True,
                         default=bt["name"]), bt["name"])
        self.route(state(h1=True, headset=True, handsfree=True,
                         default=bt["name"]), bt["name"])
        self.route(state(h1=True, default=bt["name"], capture=btmic["name"]), hdmi1["name"])

    def test_bluetooth_restore_after_disconnect(self):
        self.route(state(), speaker["name"])
        self.route(state(headset=True, handsfree=True), bt["name"], btmic["name"])
        self.route(state(default=bt["name"], capture=btmic["name"]), speaker["name"])

    def test_profile_menu(self):
        s = state(headset=True)
        choices = list(audio.profile_choices(s))
        self.assertEqual({p for _, p, _ in choices}, {"a2dp-sink", "headset-head-unit"})
        self.assertEqual({row[0] for row in audio.menu_entries(s)},
                         {"sink", "source", "profile"})

    def test_single_output_click_toggles_mute(self):
        with patch.object(audio, "locked", side_effect=lambda *a: __import__("contextlib").nullcontext()), \
             patch.object(audio, "snapshot", return_value=state()), \
             patch.object(audio.subprocess, "run") as call:
            audio.choose_menu()
            call.assert_called_once_with(["swayosd-client", "--output-volume", "mute-toggle"],
                                         check=True, timeout=5)

    def test_menu_stale_choice_safe(self):
        s = state(h1=True)
        with patch.object(audio, "locked", side_effect=lambda *a: __import__("contextlib").nullcontext()), \
             patch.object(audio, "snapshot", side_effect=[s, state()]), \
             patch.object(audio.subprocess, "run",
                          return_value=subprocess.CompletedProcess([], 0, "0\n", "")), \
             patch.object(audio, "apply_choice") as apply:
            audio.choose_menu()
            apply.assert_not_called()

    def test_compact_dropdown_and_single_click(self):
        with patch.object(audio, "locked", side_effect=lambda *a: __import__("contextlib").nullcontext()), \
             patch.object(audio, "snapshot", return_value=state(h1=True)), \
             patch.object(audio.subprocess, "run",
                          return_value=subprocess.CompletedProcess([], 1, "")) as call:
            audio.choose_menu()
            args = call.call_args.args[0]
            self.assertIn("-click-to-exit", args)
            self.assertIn("MousePrimary", args)
            self.assertTrue(any(x.endswith("/rofi/themes/mocha-bluetooth.rasi") for x in args))
            self.assertFalse(any("mocha-display.rasi" in x for x in args))

    def test_move_only_old_default_streams(self):
        s = state(h1=True)
        target = audio.find(s.outputs, hdmi1["name"])
        with patch.object(audio, "listing", side_effect=[
                [{"index": 10, "sink": 62}, {"index": 11, "sink": 60}],
                [speaker, hdmi1, hdmi2]]), patch.object(audio, "pactl") as run:
            audio.move_default("sink", target, speaker["name"])
            self.assertEqual([c.args for c in run.call_args_list],
                             [("set-default-sink", hdmi1["name"]),
                              ("move-sink-input", 10, hdmi1["name"])])

    def test_missing_hdmi_availability_excluded(self):
        card = {"index": 49, "name": "alsa_card.sof",
                "ports": {"[Out] HDMI1": {"availability": "unknown", "type": "hdmi"}}}
        self.assertEqual(audio.endpoints([hdmi1], [card]), [])
        card["ports"]["[Out] HDMI1"]["availability"] = "yes"
        self.assertEqual(len(audio.endpoints([dict(hdmi1, active_port=None)], [card])), 1)

    def test_no_endpoints(self):
        self.route(audio.Snapshot([], [], [], "", ""), None, None)



if __name__ == "__main__":
    unittest.main(verbosity=2)
