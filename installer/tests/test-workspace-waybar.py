"""Regression for Waybar's active-but-not-focused output duplication."""
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
config = root / "configs/waybar"
# The repository's config is JSONC (comments and trailing commas).
def load(path):
    text = path.read_text(encoding="utf-8")
    token = re.compile(r'"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/')
    text = token.sub(lambda m: m[0] if m[0].startswith('"') else '', text)
    trailing = re.compile(r'"(?:\\.|[^"\\])*"|,(?=\s*[}\]])')
    return json.loads(trailing.sub(lambda m: m[0] if m[0].startswith('"') else '', text))

bar = load(config / "config.jsonc")
modules = load(config / "modules/workspaces.jsonc")
keys = [f"hyprland/workspaces#ws{i}" for i in range(1, 11)]
assert [x for x in bar["modules-left"] if x.startswith("hyprland/workspaces")] == keys
assert set(modules) == set(keys)
assert all("active-only" not in m and "hide-active" not in m for m in modules.values())
for i, key in enumerate(keys, 1):
    m = modules[key]
    assert m["all-outputs"] is False
    assert m["move-to-monitor"] is False
    assert m["on-click"] == "activate"
    assert m["show-special"] is False
    assert m["format"] == "{icon}"
    assert not m.get("persistent-workspaces")
    pattern = re.compile(m["ignore-workspaces"][0])
    assert not pattern.fullmatch(str(i))
    assert all(pattern.fullmatch(str(j)) for j in range(1, 15) if j != i)
    assert pattern.fullmatch("special:foo")
    icons = m["format-icons"]
    assert icons["active"] == icons["visible"]
    assert icons["default"]
    assert str(i) not in icons  # named icons would override the visible icon
    assert m["tooltips"][str(i)] == icons["active"]

# Model the two-monitor focus hand-off from the report. An occupied workspace
# can match exactly one module, regardless of which output has global focus.
for focused in ("eDP-1", "DP-1"):
    for ws_id, display, icon in [(2, "eDP-1", ""), (3, "DP-1", "")]:
        matched = [
            m for m in modules.values()
            if not any(re.fullmatch(r, str(ws_id)) for r in m["ignore-workspaces"])
        ]
        assert len(matched) == 1
        m = matched[0]
        state = "active" if focused == display else "visible"
        label = m["format-icons"][state]
        assert label.count(icon) == 1
        assert label == m["format-icons"]["active"]
print("PASS: both mouse-focus directions render exactly one native button per workspace")
css = (config / "style.css").read_text()
assert "#workspaces button.visible" in css
assert re.search(r"#workspaces button.empty,[\s\S]*?opacity:\s*0;", css)
assert re.search(r"#workspaces button.empty label\s*\{[^}]*font-size:\s*0px;", css)
print("PASS: visible workspaces use active styling; empty native buttons visually collapse")
