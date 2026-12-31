"""Check the read-only verifier against valid and intentionally bad IPC JSON."""
import contextlib
import copy
import importlib.util
import io
from pathlib import Path
import sys
sys.dont_write_bytecode = True

root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("verify_workspaces", root / "installer/tests/verify-workspaces.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# Based on the supplied 0.57.2 JSON fields (identifying details omitted).
monitors = [
    dict(name="DP-1", x=1600, y=0, disabled=False, mirrorOf="none", dpmsStatus=False,
         activeWorkspace={"id": 9}),
    dict(name="eDP-1", x=0, y=0, disabled=False, mirrorOf="none", dpmsStatus=True,
         activeWorkspace={"id": 3}),
    dict(name="HDMI-A-1", x=-1920, y=0, disabled=False, mirrorOf="eDP-1"),
    dict(name="DP-2", x=-3840, y=0, disabled=True, mirrorOf="none"),
]
workspaces = [
    {"id": 9, "monitor": "DP-1", "windows": 1},
    {"id": 2, "monitor": "eDP-1", "windows": 1},
    {"id": 3, "monitor": "eDP-1", "windows": 1},
    {"id": 11, "monitor": "DP-1", "windows": 1},
]
rules = [{"workspaceString": str(i), "monitor": "eDP-1" if i <= 5 else "DP-1",
          "persistent": False} for i in range(1,11)]
rules.append({"workspaceString": "9", "monitor": "eDP-1", "enabled": False})

def check(ms, ws, rs, expected):
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        assert mod.verify(ms, ws, rs) is expected

check(monitors, workspaces, rules, True)
bad = copy.deepcopy(workspaces)
bad[0]["monitor"] = "eDP-1"
check(monitors, bad, rules, False)
bad = copy.deepcopy(rules)
bad[0]["monitor"] = "DP-1"
check(monitors, workspaces, bad, False)
check(monitors, workspaces, rules[:-2], False)
bad = copy.deepcopy(rules)
bad[-1]["enabled"] = True
check(monitors, workspaces, bad, False)
bad = copy.deepcopy(monitors)
bad[0]["activeWorkspace"]["id"] = 2
check(bad, workspaces, rules, False)
print("PASS: live verifier accepts correct IPC state; rejects wrong/missing/duplicate rules and wrong placement")
