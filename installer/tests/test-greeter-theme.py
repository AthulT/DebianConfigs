#!/usr/bin/env python3
"""Isolate the privileged updater from the actual system."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("greeter_theme", ROOT / "installer/greetd/theme.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
BASE = (ROOT / "installer/greetd/config.toml").read_text()


class GreeterTests(unittest.TestCase):
    def test_all_profiles_and_roundtrip(self):
        for name, colour in m.THEMES.items():
            result = m.render(BASE, name)
            self.assertIn(colour, result)
            self.assertEqual(m.render(result, "mocha"), BASE)
            self.assertEqual(m.render(result, name), result)

    def test_custom_configuration_refused(self):
        for text in (BASE.replace("tty7", "tty8").replace("vt = 7", "vt = 8"),
                     BASE.replace("Welcome to Debian", "Custom"),
                     BASE + '\n[initial_session]\nuser = "root"\ncommand = "sh"\n',
                     BASE.replace(m.MARKER, "# custom")):
            with self.assertRaises(ValueError):
                m.render(text, "dune")

    def test_apply_only_selected_managed_greetd(self):
        with tempfile.TemporaryDirectory() as d:
            dest = Path(d) / "greetd/config.toml"
            default = Path(d) / "X11/default-display-manager"
            original = dest.with_name(dest.name + ".debianconfigs-original")
            dest.parent.mkdir()
            default.parent.mkdir()
            dest.write_text(BASE)
            dest.chmod(0o644)
            original.write_text("original vendor data")
            mapping = {"/etc/greetd/config.toml": dest, "/etc/X11/default-display-manager": default}
            def mapped(path):
                return mapping.get(str(path), Path(path))
            def protected(path, is_dir=False):
                self.assertTrue(path.is_relative_to(Path(d)))
                if path.is_symlink():
                    raise ValueError("symlink refused")
                return path.stat()
            def unit(unit, prop):
                return "loaded" if prop == "LoadState" else "/usr/lib/systemd/system/greetd.service"
            with patch.object(m.os, "geteuid", return_value=0), patch.object(m, "Path", side_effect=mapped), patch.object(m, "protected", side_effect=protected), patch.object(m, "unit_property", side_effect=unit):
                default.write_text("/usr/sbin/lightdm\n")
                with self.assertRaises(ValueError):
                    m.apply_system("dune")
                self.assertEqual(dest.read_text(), BASE)
                default.write_text("/usr/sbin/greetd\n")
                m.apply_system("dune")
                self.assertEqual(dest.read_text(), m.render(BASE, "dune"))
                self.assertEqual(dest.stat().st_mode & 0o777, 0o644)
                self.assertEqual(original.read_text(), "original vendor data")
                m.apply_system("mocha")
                self.assertEqual(dest.read_text(), BASE)
                dest.write_text(BASE + '\n[initial_session]\n')
                with self.assertRaises(ValueError):
                    m.apply_system("dune")
                self.assertIn("initial_session", dest.read_text())
                dest.unlink()
                dest.symlink_to(original)
                with self.assertRaises(ValueError):
                    m.apply_system("dune")
                self.assertEqual(original.read_text(), "original vendor data")


if __name__ == "__main__":
    unittest.main()
