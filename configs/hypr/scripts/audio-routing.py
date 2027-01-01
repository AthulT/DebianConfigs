#!/usr/bin/env python3
"""Session-local audio routing for PipeWire's PulseAudio compatibility server."""
import contextlib
import copy
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import select
import signal
import subprocess
import sys
import time
from dataclasses import dataclass


def pactl(*args):
    return subprocess.run(["pactl", *map(str, args)], check=True,
                          capture_output=True, text=True, timeout=5).stdout.strip()


def listing(kind):
    return json.loads(pactl("--format=json", "list", kind))


def named(items):
    if isinstance(items, dict):
        return {key: dict(value, name=key) for key, value in items.items()}
    return {entry["name"]: entry for entry in (items or [])}


def available(item):
    value = item.get("availability", item.get("available", "unknown"))
    if value is True or str(value).lower() in ("yes", "available"):
        return "yes"
    if value is False or str(value).lower() in ("no", "not available", "unavailable"):
        return "no"
    return "unknown"


def active_name(value):
    return value.get("name", "") if isinstance(value, dict) else value or ""


def bluetooth(properties, name):
    return (properties.get("device.api") == "bluez5"
            or properties.get("device.bus") == "bluetooth"
            or name.startswith(("bluez_output.", "bluez_input.", "bluez_card.")))


@dataclass(frozen=True)
class Endpoint:
    name: str
    index: int
    card: str
    port: str
    kind: str
    label: str
    priority: int

    @property
    def key(self):
        return self.name, self.port

    @property
    def external(self):
        return self.kind in ("display", "bluetooth", "headphones", "usb")


def endpoints(nodes, cards, capture=False):
    result = []
    by_card = {str(c["index"]): c for c in cards}
    for node in nodes:
        name = node["name"]
        props = node.get("properties") or {}
        card = by_card.get(str(node.get("card")), {})
        card_props = card.get("properties") or {}
        if capture and (name.endswith(".monitor") or props.get("device.class") == "monitor"
                        or str(node.get("monitor_of_sink", "4294967295"))
                        not in ("4294967295", "None", "-1", "null", "n/a", "")):
            continue
        port_name = active_name(node.get("active_port"))
        card_ports = named(card.get("ports"))
        node_ports = named(node.get("ports"))
        # UCM exposes separate HDMI nodes even without a plugged-in screen.
        # If Pulse omitted active_port, require an exact matching UCM port.
        if not port_name:
            match = re.search(r"__(HDMI\d+)__", name, re.I)
            if match:
                candidates = [p for p in card_ports
                              if re.sub(r"^\[out\]\s*", "", p, flags=re.I).lower()
                              == match.group(1).lower()]
                if len(candidates) == 1:
                    port_name = candidates[0]
        card_port = card_ports.get(port_name, {})
        node_port = node_ports.get(port_name, {})
        port_props = {**(card_port.get("properties") or {}),
                      **(node_port.get("properties") or {})}
        typ = str(port_props.get("port.type") or node_port.get("type")
                  or card_port.get("type") or "").lower()
        digital = ("hdmi" in name.lower() or "displayport" in name.lower()
                   or "hdmi" in port_name.lower() or typ in ("hdmi", "displayport"))
        states = {available(card_port), available(node_port)}
        if "no" in states or (digital and "yes" not in states):
            continue
        # A portless Bluetooth node is a valid connected endpoint;
        # arbitrary virtual sinks are not automatic routing targets.
        if bluetooth({**card_props, **props}, name):
            kind = "bluetooth"
        elif digital:
            kind = "display"
        elif typ in ("headphones", "headset", "headphone") or "headphone" in port_name.lower():
            kind = "headphones"
        elif props.get("device.bus", card_props.get("device.bus")) == "usb":
            kind = "usb"
        elif typ == "speaker" or "speaker" in port_name.lower() or "__Speaker__" in name:
            kind = "speaker"
        else:
            kind = "other"
        label = (port_props.get("device.product.name") if digital else None)
        label = label or node.get("description") or port_name or name
        if capture and port_name and not bluetooth({**card_props, **props}, name):
            label = node_port.get("description") or card_port.get("description") or label
        if digital and port_name:
            label += " (" + port_name + ")"
        label = " ".join(str(label).split())
        priority = int(node_port.get("priority") or card_port.get("priority") or 0)
        result.append(Endpoint(name, int(node["index"]), str(card.get("name", "")),
                               port_name, kind, label, priority))
    return sorted(result, key=lambda e: (-e.priority, e.name, e.port))


@dataclass
class Snapshot:
    outputs: list
    inputs: list
    cards: list
    output: str
    input: str


def snapshot():
    cards = listing("cards")
    outputs = endpoints(listing("sinks"), cards)
    inputs = endpoints(listing("sources"), cards, True)
    def default(kind, items):
        try:
            return pactl("get-default-" + kind)
        except subprocess.CalledProcessError:
            if items:
                raise
            return ""
    return Snapshot(outputs, inputs, cards, default("sink", outputs),
                    default("source", inputs))


def find(items, name):
    return next((e for e in items if e.name == name), None)


def same_headset(source, sink):
    return (source.kind == sink.kind == "bluetooth" and bool(sink.card)
            and source.card == sink.card)


class RoutingPolicy:
    """Track eligibility transitions, not sink state, volume or object IDs."""
    def __init__(self):
        self.seen = None
        self.recency = []
        self.last_output = None
        self.last_input = None
        self.pre_headset_input = None
        self.seen_inputs = set()

    def choose(self, state):
        external = [e for e in state.outputs if e.external]
        keys = {e.key for e in external}
        new = [e for e in reversed(external)
               if self.seen is None or e.key not in self.seen]
        self.recency = [k for k in self.recency if k in keys] + [e.key for e in new]
        current = find(state.outputs, state.output)
        previous_lost = self.last_output is not None and not any(
            e.key == self.last_output for e in state.outputs)
        # When first starting, honour an already-selected external endpoint;
        # connection history before this process existed is not knowable.
        switch = bool(new and (self.seen is not None or not current or not current.external))
        if switch or not current or previous_lost:
            eligible = {e.key: e for e in external}
            fallback = next((e for e in state.outputs if e.kind == "speaker"),
                            next(iter(state.outputs), None))
            current = eligible.get(self.recency[-1], fallback) if self.recency else fallback

        active_input = find(state.inputs, state.input)
        old_input = self.last_input
        input_lost = old_input is not None and not find(state.inputs, old_input)
        changed_output = current is not None and current.key != self.last_output
        if current and current.kind == "bluetooth":
            matching = next((e for e in state.inputs if same_headset(e, current)), None)
            if matching and (changed_output or matching.key not in self.seen_inputs):
                if active_input and active_input.kind != "bluetooth":
                    self.pre_headset_input = active_input.name
                active_input = matching
        if not active_input or input_lost:
            remembered = find(state.inputs, self.pre_headset_input)
            if not active_input or (active_input.kind != "bluetooth" and input_lost):
                active_input = remembered or next(
                    (e for e in state.inputs if e.kind != "bluetooth"),
                    next(iter(state.inputs), None))
        self.seen = keys
        self.seen_inputs = {e.key for e in state.inputs}
        return current, active_input

    def applied(self, output, source):
        self.last_output = output.key if output else None
        self.last_input = source.name if source else None


def move_default(kind, endpoint, prior):
    if not endpoint or endpoint.name == prior:
        return
    capture = kind == "source"
    streams = listing("source-outputs" if capture else "sink-inputs")
    old_nodes = listing("sources" if capture else "sinks")
    old_index = next((int(e["index"]) for e in old_nodes if e["name"] == prior), None)
    pactl("set-default-" + kind, endpoint.name)
    # Move only streams using the former default, not streams on other devices.
    for stream in streams:
        if old_index is not None and str(stream.get(kind)) == str(old_index):
            try:
                pactl("move-" + ("source-output" if capture else "sink-input"),
                      stream["index"], endpoint.name)
            except subprocess.SubprocessError:
                pass  # Streaming application disappeared or refuses relocation.


def apply_choice(state, output, source):
    move_default("sink", output, state.output)
    move_default("source", source, state.input)


def profile_choices(state):
    for card in state.cards:
        if not bluetooth(card.get("properties") or {}, card["name"]):
            continue
        active = active_name(card.get("active_profile"))
        for name, profile in named(card.get("profiles")).items():
            if name.startswith(("a2dp-sink", "headset-head-unit", "handsfree-head-unit")):
                if available(profile) != "no":
                    label = (card.get("properties") or {}).get("device.description", card["name"])
                    label = " ".join(str(label).split())
                    desc = " ".join(str(profile.get("description", name)).split())
                    yield (card["name"], name, ("✓ " if name == active else "  ") +
                           f"Headset mode: {label} — {desc}")


def menu_entries(state, inputs_only=False):
    rows = []
    if not inputs_only:
        for e in state.outputs:
            rows.append(("sink", e.key, ("✓ " if e.name == state.output else "  ") +
                         "Output: " + e.label))
    for e in state.inputs:
        rows.append(("source", e.key, ("✓ " if e.name == state.input else "  ") +
                     "Microphone: " + e.label))
    for card, profile, label in profile_choices(state):
        rows.append(("profile", (card, profile), label))
    return rows


def session_path():
    root = Path(os.environ["XDG_RUNTIME_DIR"])
    signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    token = hashlib.sha256(signature.encode()).hexdigest()[:20]
    return root / ("debianconfigs-audio-" + token)


@contextlib.contextmanager
def locked(suffix, nonblocking=False):
    with Path(str(session_path()) + suffix).open("a") as file:
        fcntl.flock(file, fcntl.LOCK_EX | (fcntl.LOCK_NB if nonblocking else 0))
        yield


def choose_menu(inputs_only=False):
    with locked(".menu", True):
        state = snapshot()
        if not inputs_only and len(state.outputs) <= 1:
            subprocess.run(["swayosd-client", "--output-volume", "mute-toggle"],
                           check=True, timeout=5)
            return
        rows = menu_entries(state, inputs_only)
        if not rows:
            return
        # Reuse the compact top-right Bluetooth dropdown, not the
        # centred display-projection dialog. Rofi opens on the focused output.
        cmd = ["rofi", "-dmenu", "-i", "-no-custom", "-format", "i",
               "-click-to-exit", "-me-select-entry", "",
               "-me-accept-entry", "MousePrimary", "-p", "Audio devices"]
        config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
        theme = config / "rofi/themes/mocha-bluetooth.rasi"
        cmd += ["-theme", str(theme), "-theme-str", "window { width: 440px; }"]
        choice = subprocess.run(cmd, input="\n".join(row[2] for row in rows) + "\n",
                                text=True, capture_output=True)
        if choice.returncode != 0:
            return
        try:
            index = int(choice.stdout.strip())
            if not 0 <= index < len(rows):
                return
            kind, key, _ = rows[index]
        except ValueError:
            return
        with locked(".route"):
            state = snapshot()
            if kind == "profile":
                if any((card, profile) == key for card, profile, _ in profile_choices(state)):
                    pactl("set-card-profile", *key)
                    # A profile change can keep the same sink name. Explicitly
                    # choose that headset even if no new output key appears.
                    deadline = time.monotonic() + 3
                    while time.monotonic() < deadline:
                        updated = snapshot()
                        selected_card = next((c for c in updated.cards
                                              if c["name"] == key[0]), None)
                        if not selected_card:
                            break
                        target = next((e for e in updated.outputs
                                       if e.card == key[0]), None)
                        if target and active_name(selected_card.get("active_profile")) == key[1]:
                            mic = next((e for e in updated.inputs
                                        if same_headset(e, target)), None)
                            apply_choice(updated, target, mic)
                            break
                        time.sleep(0.25)
                return
            candidates = state.outputs if kind == "sink" else state.inputs
            target = next((e for e in candidates if e.key == key), None)
            if not target:
                return  # Device unplugged while the menu was open.
            if kind == "sink":
                mic = next((e for e in state.inputs if same_headset(e, target)), None)
                apply_choice(state, target, mic)
            else:
                move_default("source", target, state.input)


def watch():
    # A compositor reload can launch the helper again; only one survives.
    with locked(".watch", True):
        signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
        socket = Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" / signature / ".socket.sock"
        policy = RoutingPolicy()
        while socket.is_socket():
            child = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL)
            try:
                while socket.is_socket() and child.poll() is None:
                    try:
                        with locked(".route"):
                            state = snapshot()
                            # Commit observation history only after successful
                            # routing so a temporary server failure is retried.
                            next_policy = copy.deepcopy(policy)
                            output, source = next_policy.choose(state)
                            apply_choice(state, output, source)
                            next_policy.applied(output, source)
                            policy = next_policy
                    except (OSError, ValueError, subprocess.SubprocessError) as error:
                        print("Audio routing:", error, file=sys.stderr, flush=True)
                    # Coalesce card/node changes and also periodically reconcile
                    # after a PipeWire restart or missed event.
                    ready, _, _ = select.select([child.stdout], [], [], 5)
                    if ready:
                        data = os.read(child.stdout.fileno(), 65536)
                        if not data:
                            break
                        time.sleep(0.35)
                        # Bounded drain of additional events, including self-events.
                        for _ in range(8):
                            if not select.select([child.stdout], [], [], 0)[0]:
                                break
                            if not os.read(child.stdout.fileno(), 65536):
                                break
            finally:
                child.terminate()
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
                child.stdout.close()
            if socket.is_socket():
                time.sleep(2)


def main():
    mode = sys.argv[1] if len(sys.argv) == 2 else ""
    if mode not in ("watch", "menu", "inputs", "status"):
        print("Usage: audio-routing.py watch|menu|inputs|status", file=sys.stderr)
        return 2
    try:
        if mode == "watch":
            def stop(_signal, _frame):
                raise SystemExit(0)
            signal.signal(signal.SIGTERM, stop)
            watch()
        elif mode == "status":
            state = snapshot()
            for title, items, default in (("Playback", state.outputs, state.output),
                                          ("Capture", state.inputs, state.input)):
                print(title + ":")
                for e in items:
                    print((" * " if e.name == default else "   ") + e.label + " [" + e.name + "]")
        else:
            choose_menu(mode == "inputs")
    except BlockingIOError:
        pass
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print("Audio routing:", error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
