#!/usr/bin/env python3
"""Exercise routing and apply boundaries without touching a running desktop."""
import contextlib
import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "configs/hypr/scripts/config-centre.py"
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("dc_centre", SCRIPT)
centre = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = centre
spec.loader.exec_module(centre)


class MenuTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        home = Path(self.temp.name)
        config = home / ".config"
        (config / "hypr-local").mkdir(parents=True)
        (config / "hypr-local/hardware.conf").write_text("INTERNAL_OUTPUT=auto\n")
        self.addCleanup(patch.stopall)
        patch.object(centre, "CONFIG", config).start()
        theme = Mock()
        theme.selected.return_value = "dune"
        theme.safe_parent.return_value = None
        theme.ACTIVE = config / "hypr-local/active-theme"
        theme.lock.side_effect = contextlib.nullcontext
        patch.object(centre, "api", return_value=theme).start()
        self.theme = theme

    def test_inventory(self):
        self.assertEqual(len(centre.ENTRIES), len(centre.BY_KEY))
        self.assertGreater(len(centre.ENTRIES), 50)
        for e in centre.ENTRIES:
            self.assertTrue(e.icon and e.label)
            self.assertNotIn("/i3", e.path)
            self.assertNotIn("/sway/", e.path)
            self.assertFalse(e.path.startswith("/etc"))
            if e.kind != "action":
                p = centre.target(e)
                self.assertEqual(p.is_file(), e.kind == "file")
                self.assertTrue(p.is_file() or p.is_dir(), p)
        self.assertEqual(centre.target(centre.BY_KEY["active-theme"]), ROOT / "configs/themes/catalog/dune")
        self.assertNotIn("hyprland.consolidated.lua", [e.path for e in centre.ENTRIES])
        print("PASS: Every menu path exists; unique icon-and-name entries, no i3 or root files")

    def test_menu_cancel_and_selection(self):
        with patch.object(centre, "require_session"), patch.object(centre, "open_entry") as opened:
            with patch.object(centre.subprocess, "run",
                              return_value=subprocess.CompletedProcess([], 1, "", "")) as run:
                centre.menu()
                opened.assert_not_called()
                self.assertIn("-no-custom", run.call_args.args[0])
                self.assertIn("-markup-rows", run.call_args.args[0])
                self.assertIn("Symbols Nerd Font", run.call_args.kwargs["input"])
            with patch.object(centre.subprocess, "run",
                              return_value=subprocess.CompletedProcess([], 0, "0\n", "")):
                centre.menu()
                opened.assert_called_once_with(centre.ENTRIES[0])
            for output in ("-1", "99; rm -rf /", "999999", "", "2.5"):
                with self.assertRaises(ValueError):
                    centre.select_index(output, centre.ENTRIES)

    def test_route_files_and_folders(self):
        with patch.object(centre, "terminal") as terminal, patch.object(centre.subprocess, "Popen") as popen, patch.object(centre, "notify"):
            centre.open_entry(centre.BY_KEY["keys"])
            terminal.assert_called_once_with(centre.BY_KEY["keys"].label,
                                             [sys.executable, SCRIPT, "edit", "keys"])
            centre.open_entry(centre.BY_KEY["waybar"])
            popen.assert_called_once_with(["nemo", str(ROOT / "configs/waybar")], start_new_session=True)
            terminal.reset_mock()
            centre.open_entry(centre.BY_KEY["reload-waybar"])
            terminal.assert_called_once_with("DebianConfigs checked reload",
                                             [sys.executable, SCRIPT, "apply", "waybar"], hold=True)

    def test_refuse_traversal_and_symlinks(self):
        for path in ("../../etc/passwd", "/etc/passwd"):
            with self.assertRaises(ValueError):
                centre.target(centre.file("fake", "Fake", "X", path))
        p = centre.CONFIG / "hypr-local/hardware.conf"
        p.unlink()
        p.symlink_to("/etc/passwd")
        with self.assertRaises(ValueError):
            centre.target(centre.BY_KEY["local-hardware"])
        self.assertNotIn(centre.BY_KEY["local-hardware"], centre.available_entries())

    def test_editor_no_change_and_changed(self):
        p = centre.CONFIG / "hypr-local/hardware.conf"
        with patch.object(centre, "require_session", return_value=self.theme), patch.object(centre, "notify"), patch.object(centre, "validate_apply") as validate:
            with patch.object(centre, "run") as run:
                centre.edit("local-hardware")
                run.assert_called_once_with(["nano", "--", p], timeout=None)
                validate.assert_not_called()
            def save(*args, **kwargs):
                p.write_text("INTERNAL_OUTPUT=eDP-1\n")
            with patch.object(centre, "run", side_effect=save):
                centre.edit("local-hardware")
                validate.assert_called_once_with("hyprland", apply=True, theme=self.theme)
            validate.reset_mock()
            with patch.object(centre, "run", side_effect=RuntimeError("editor failed")):
                with self.assertRaises(RuntimeError):
                    centre.edit("local-hardware")
                validate.assert_not_called()


class ValidationTests(unittest.TestCase):
    def test_all_checks_before_any_reload(self):
        order = []
        theme = Mock()
        with patch.object(centre, "run", side_effect=lambda *a, **k: order.append("stow")), \
             patch.object(centre, "validate_static", side_effect=lambda: order.append("static")), \
             patch.object(centre, "native_validate", side_effect=lambda scope, path: order.append(f"check:{scope}")), \
             patch.object(centre, "publish_consolidated", side_effect=lambda path: order.append("generate")), \
             patch.object(centre, "reload_one", side_effect=lambda scope, t: order.append(f"reload:{scope}")):
            centre.validate_apply("all", apply=True, theme=theme)
        self.assertEqual(order, ["stow", "static", *[f"check:{s}" for s in centre.SCOPES], "generate", *[f"reload:{s}" for s in centre.RELOADABLE]])

    def test_invalid_changes_never_reload_or_publish(self):
        for stage in ("run", "validate_static", "native_validate"):
            with patch.object(centre, "run"), patch.object(centre, "validate_static"), patch.object(centre, "native_validate"), \
                 patch.object(centre, stage, side_effect=RuntimeError("failed verification")), \
                 patch.object(centre, "publish_consolidated") as publish, patch.object(centre, "reload_one") as reload:
                with self.assertRaises(RuntimeError):
                    centre.validate_apply("all", apply=True, theme=Mock())
                publish.assert_not_called()
                reload.assert_not_called()

    def test_readonly_and_deferred(self):
        with patch.object(centre, "run"), patch.object(centre, "validate_static"), patch.object(centre, "native_validate") as native, \
             patch.object(centre, "publish_consolidated") as publish, patch.object(centre, "reload_one") as reload:
            centre.validate_apply("all", apply=False)
            self.assertEqual(native.call_count, len(centre.SCOPES))
            publish.assert_not_called()
            reload.assert_not_called()
            native.reset_mock()
            centre.validate_apply("deferred", apply=True, theme=Mock())
            native.assert_not_called()
            reload.assert_not_called()
            publish.assert_not_called()

    def test_locked_session_blocks_publication(self):
        theme = Mock()
        theme.ensure_unlocked.side_effect = RuntimeError("locked")
        with patch.object(centre, "run"), patch.object(centre, "validate_static"), patch.object(centre, "native_validate"), \
             patch.object(centre, "publish_consolidated") as publish, patch.object(centre, "reload_one") as reload:
            with self.assertRaises(RuntimeError):
                centre.validate_apply("hyprland", apply=True, theme=theme)
            publish.assert_not_called()
            reload.assert_not_called()

    def test_hyprland_preflight_never_launches_compositor(self):
        with tempfile.TemporaryDirectory() as d:
            with patch.object(centre, "run") as run, \
                 patch.object(centre, "validate_hyprland_candidate", side_effect=RuntimeError("evaluation failed")) as check:
                with self.assertRaises(RuntimeError):
                    centre.native_validate("hyprland", Path(d))
                self.assertEqual(run.call_count, 1)
                self.assertEqual(run.call_args.args[0][0], "bash")
                check.assert_called_once_with(Path(d) / "hyprland.lua")

    def test_readonly_option_metadata(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "hyprland.lua"
            output = "decoration.rounding\tnumber\t10\n"
            valid = '[{"name":"decoration:rounding","type":"int","min":0,"max":20}]'
            with patch.object(centre, "run", side_effect=[output, valid]) as run:
                centre.validate_hyprland_candidate(path)
                self.assertEqual([c.args[0][0] for c in run.call_args_list], ["lua5.4", "hyprctl"])
                self.assertEqual(run.call_args.args[0], ["hyprctl", "descriptions"])
            with patch.object(centre, "run", side_effect=[output, '[]', '{"option":"decoration.rounding","int":10}']) as run:
                centre.validate_hyprland_candidate(path)
                self.assertEqual(run.call_args.args[0], ["hyprctl", "-j", "getoption", "decoration.rounding"])
            for schema, response in [
                ('[]', '{"error":"unknown option"}'),
                ('[]', 'no such option'),
                ('[{"name":"decoration.rounding","type":"bool"}]', None),
                ('[{"name":"decoration.rounding","type":"int","max":5}]', None),
            ]:
                with patch.object(centre, "run", side_effect=[output, schema, response]):
                    with self.assertRaises(ValueError):
                        centre.validate_hyprland_candidate(path)

    def test_restricted_lua_real_candidate_and_no_commands(self):
        helper = SCRIPT.with_name("check-hyprland.lua")
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            config = root / "config"
            (config / "hypr-local/active-theme").mkdir(parents=True)
            candidate = root / "candidate.lua"
            env = dict(__import__("os").environ, HYPR_CONFIG_DIR=str(ROOT / "configs/hypr"))
            subprocess.run(["bash", ROOT / "configs/hypr/scripts/consolidate-config.sh", candidate],
                           env=env, check=True, stdout=subprocess.DEVNULL)
            command = ["lua5.4", helper, candidate, config, root]
            for theme in ("mocha", "dune", "hyprland"):
                (config / "hypr-local/active-theme/name").write_text(theme+"\n")
                result = subprocess.run(command, capture_output=True, text=True, check=True)
                self.assertIn("decoration.rounding\tnumber\t10", result.stdout)
                self.assertIn("general.border_size\tnumber", result.stdout)
                self.assertIn("misc.disable_autoreload\tboolean", result.stdout)
            # Even callbacks which would fail must never be invoked in a check.
            candidate.write_text('hl.config({general={border_size=2}})\n'
                                 'hl.on("config.reloaded", function() error("event ran") end)\n'
                                 'hl.timer(function() error("timer ran") end, {timeout=100})\n')
            subprocess.run(command, check=True, capture_output=True)
            marker = root / "must-not-exist"
            for bad in (f'os.execute("touch {marker}")',
                        f'io.open("{marker}","w")',
                        'hl.exec_cmd("sleep 100")', 'hl.dispatch(function() end)',
                        'hl.nonexistent()', 'require("os")',
                        'hl.config({general={border_size=function() end}})'):
                candidate.write_text('hl.config({general={border_size=2}})\n'+bad)
                result = subprocess.run(command, capture_output=True)
                self.assertNotEqual(result.returncode, 0, bad)
                self.assertFalse(marker.exists())

    def test_rofi_preflight_never_launches_rofi(self):
        theme = Mock()
        theme.selected.return_value = "dune"
        with patch.object(centre, "api", return_value=theme), patch.object(centre, "run", return_value="PASS") as run:
            centre.native_validate("rofi", Path("/unused"))
            run.assert_called_once_with([sys.executable, SCRIPT.with_name("check-rasi.py"),
                ROOT / "configs", centre.HOME / ".config/hypr-local/active-theme/rofi-colors.rasi",
                "dune"], captured=True)

    def test_rofi_managed_files_and_invalid_rasi(self):
        helper = SCRIPT.with_name("check-rasi.py")
        spec = importlib.util.spec_from_file_location("dc_rasi", helper)
        rasi = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(rasi)
        for profile in rasi.PROFILES:
            palette = ROOT / "configs/themes/catalog" / profile / "rofi-colors.rasi"
            rasi.validate(ROOT / "configs", palette, profile)
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            rofi = root / "rofi"
            rofi.mkdir()
            palette = root / "palette.rasi"
            palette.write_text("* { base: #14110f; }")
            theme = rofi / "theme.rasi"
            theme.write_text('@import "' + rasi.ACTIVE_IMPORT + '"\n'
                'window { background-color: @base; font: "literal // { ; }"; }\n'
                '/* comment : { */ element { padding: 1px 2px; children: [element-text]; }')
            rasi.Parser(theme, rofi, palette).check()
            outside = root / "outside.rasi"
            outside.write_text("* { base: #112233; }")
            (rofi / "outside-link.rasi").symlink_to(outside)
            bad = [
                "window { width: 610px padding: 14px; }",
                "window { width: ; }",
                "window { width 610px; }",
                "window { width: 610px;",
                "window { font: \"unterminated; }",
                "window { children: [entry); }",
                "window { text-color: @missing; }",
                "window { text-color: #xyzxyz; }",
                '@import "missing.rasi"',
                '@import "theme.rasi"',
                '@import "outside-link.rasi"',
                '@import "/etc/passwd"',
                '@media (something) { window { width: 10px; } }',
            ]
            for content in bad:
                with self.subTest(content=content):
                    theme.write_text(content)
                    with self.assertRaises((ValueError, OSError)):
                        rasi.Parser(theme, rofi, palette).check()
            with self.assertRaises(ValueError):
                rasi.validate(ROOT / "configs",
                    ROOT / "configs/themes/catalog/mocha/rofi-colors.rasi", "dune")

    def test_notification_summary_removes_terminal_control_codes(self):
        with patch.object(centre.subprocess, "run") as run, patch.dict(centre.os.environ, {"WAYLAND_DISPLAY":"test"}):
            centre.notify("\x1b[31merror <config>\x1b[0m\nlong diagnostic", error=True)
            body = run.call_args.args[0][-1]
            self.assertNotIn("\x1b", body)
            self.assertNotIn("long diagnostic", body)
            self.assertIn("&lt;config&gt;", body)

    def test_reload_targets_only_the_current_session(self):
        theme = Mock()
        theme.session_pids.side_effect = lambda name: [101] if name == "waybar" else []
        with patch.object(centre, "run") as run:
            centre.reload_one("waybar", theme)
            theme.signal_pids.assert_called_once()
            self.assertEqual(theme.signal_pids.call_args.args[0], [101])
            centre.reload_one("kitty", theme)
            centre.reload_one("swaync", theme)
            self.assertEqual(theme.signal_pids.call_count, 1)
            run.assert_not_called()

    def test_osd_restart_current_session_only(self):
        theme = Mock()
        theme.session_pids.side_effect = [[101], [], [202]]
        with patch.object(centre.subprocess, "Popen") as start:
            centre.reload_one("swayosd", theme)
            theme.signal_pids.assert_called_once_with([101], centre.signal.SIGTERM)
            start.assert_called_once()
            self.assertEqual(start.call_args.args[0], ["swayosd-server"])
        theme.reset_mock()
        theme.session_pids.side_effect = None
        theme.session_pids.return_value = []
        with patch.object(centre.subprocess, "Popen") as start:
            centre.reload_one("swayosd", theme)
            start.assert_not_called()
            theme.signal_pids.assert_not_called()

    def test_runtime_hyprland_error_detected(self):
        with patch.object(centre, "run", side_effect=["ok", "invalid setting"]):
            with self.assertRaises(RuntimeError):
                centre.reload_one("hyprland", Mock())


if __name__ == "__main__":
    unittest.main(verbosity=2)
