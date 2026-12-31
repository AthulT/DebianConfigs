#!/usr/bin/env python3
"""Read-only live verification of the ten numbered workspace assignments.

Uses the compositor's JSON rather than loading or changing its Lua config.
Also usable on captured JSON with --fixture, for offline regression.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def allocation(monitors, internal):
    names = {m["name"] for m in monitors}
    if internal not in names:
        internal = "auto"

    def primary(m):
        return (
            m["name"] == internal if internal != "auto"
            else bool(re.match(r"^(edp|lvds|dsi)(-|$)", m["name"], re.I))
        )

    displays = sorted(
        (m for m in monitors
         if not m.get("disabled", False) and m.get("mirrorOf", "none") in ("none", "", None)),
        key=lambda m: (not primary(m), m["x"], m["y"], m["name"]),
    )
    if not displays:
        raise ValueError("No independent enabled monitor; retry after display detection.")
    count, remainder = divmod(10, len(displays))
    expected = {}
    ranges = {}
    ws = 1
    for i, m in enumerate(displays):
        ids = list(range(ws, ws + count + (i < remainder)))
        ranges[m["name"]] = ids
        expected.update({id_: m["name"] for id_ in ids})
        ws += len(ids)
    return expected, ranges


def verify(monitors, workspaces, rules, internal="auto"):
    expected, ranges = allocation(monitors, internal)
    for name, ids in ranges.items():
        print(f"{name:16s} {' '.join(map(str, ids)) or '(unmanaged)'}")
    errors = []

    for ws in workspaces:
        id_ = ws.get("id")
        if id_ in expected and ws.get("monitor") != expected[id_]:
            errors.append(f"workspace {id_}: on {ws.get('monitor')}, expected {expected[id_]}")
    for m in monitors:
        if m["name"] not in ranges:
            continue
        id_ = (m.get("activeWorkspace") or {}).get("id")
        if id_ in expected and expected[id_] != m["name"]:
            errors.append(f"visible workspace {id_} on {m['name']} belongs on {expected[id_]}")

    # The workspacerules JSON historically names the selector workspaceString.
    # Accept the newer generic selector spelling too. Disabled rules, if
    # returned by the compositor, are not active bindings.
    bindings = {id_: [] for id_ in expected}
    for rule in rules:
        if rule.get("enabled") is False:
            continue
        selector = rule.get("workspaceString", rule.get("workspace", rule.get("selector", "")))
        if not re.fullmatch(r"[1-9]|10", str(selector)) or not rule.get("monitor"):
            continue
        id_ = int(selector)
        bindings[id_].append(rule["monitor"])
        if rule.get("persistent") is True:
            errors.append(f"workspace {id_}: unexpectedly persistent")
    for id_, target in expected.items():
        if bindings[id_] != [target]:
            errors.append(f"workspace {id_}: enabled monitor bindings {bindings[id_]}, expected [{target!r}]")

    if errors:
        for error in errors:
            print(f"FAIL: {error}", file=sys.stderr)
        return False

    print("PASS: All ten workspace rules and existing/visible workspace placements agree.")
    return True


def hardware_override():
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    path = config / "hypr-local/hardware.conf"
    if path.is_file():
        value = "auto"
        for line in path.read_text().splitlines():
            match = re.fullmatch(r"\s*INTERNAL_OUTPUT\s*=\s*(.*?)\s*", line)
            if match and match[1]:
                value = match[1]
        return value
    return "auto"


def query(*args):
    return json.loads(subprocess.check_output(["hyprctl", "-j", *args], text=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path, help="read captured monitor/workspace/rule JSON instead of IPC")
    args = parser.parse_args()
    try:
        if args.fixture:
            data = json.loads(args.fixture.read_text())
            ok = verify(data["monitors"], data["workspaces"], data["rules"], data.get("internal", "auto"))
        else:
            ok = verify(query("monitors", "all"), query("workspaces"), query("workspacerules"), hardware_override())
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as exc:
        print(f"Cannot verify workspace allocation: {exc}", file=sys.stderr)
        return 1
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
