#!/usr/bin/env python3
"""Exercise the actual recovery code against isolated Git and mock /etc trees."""
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
HELPER = Path(__file__).resolve().parents[1] / "lid-patch-recovery.py"
spec = importlib.util.spec_from_file_location("lid_recovery", HELPER)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def git(repo, *args):
    return mod.command("git", "-C", repo, *args, capture=True)


class RecoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / "repository"
        self.repo.mkdir()
        (self.repo / "configs/hypr").mkdir(parents=True)
        self.config = self.repo / "configs/hypr/sample.conf"
        self.config.write_text("original tracked config\n")
        self.unrelated = self.repo / "unrelated.txt"
        self.unrelated.write_text("leave this alone\n")
        git(self.repo, "init", "-q")
        git(self.repo, "add", ".")
        git(self.repo, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
            "commit", "-qm", "base")
        # Previous work may already be staged or dirty. The update patch is
        # based on these exact working bytes, not on HEAD.
        self.config.write_text("previous staged changes\n")
        git(self.repo, "add", "configs/hypr/sample.conf")
        self.config.write_text("previous uncommitted changes\n")
        self.config.chmod(0o640)
        self.before_index = git(self.repo, "diff", "--cached", "--binary")
        self.patch = self.root / "update.patch"
        original = self.config.read_bytes()
        self.config.write_text("new update configuration\n")
        (self.repo / "installer/power").mkdir(parents=True)
        self.added = self.repo / "installer/power/new.sh"
        self.added.write_text("#!/bin/sh\necho updated\n")
        self.added.chmod(0o755)
        # Build a real patch from a temporary baseline, including an addition.
        fixture = self.root / "patchbase"
        fixture.mkdir()
        git(fixture, "init", "-q")
        (fixture / "configs/hypr").mkdir(parents=True)
        original_file = fixture / "configs/hypr/sample.conf"
        original_file.write_bytes(original)
        original_file.chmod(0o640)
        git(fixture, "add", ".")
        git(fixture, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
            "commit", "-qm", "pre-patch")
        original_file.write_bytes(self.config.read_bytes())
        (fixture / "installer/power").mkdir(parents=True)
        path = fixture / "installer/power/new.sh"
        path.write_bytes(self.added.read_bytes())
        path.chmod(0o755)
        git(fixture, "add", ".")
        self.patch.write_bytes(git(fixture, "diff", "--cached", "--binary"))
        self.config.write_bytes(original)
        self.added.unlink()
        self.added.parent.rmdir()
        self.added.parent.parent.rmdir()
        self.etc = self.root / "etc"
        (self.etc / "bluetooth").mkdir(parents=True)
        (self.etc / "systemd/system").mkdir(parents=True)
        self.bluez = self.etc / mod.ROOT_POLICY[0]
        self.bluez.write_text("[Policy]\nAutoEnable=false\n")
        self.bluez.chmod(0o600)
        self.lid = self.etc / mod.ROOT_POLICY[1]
        self.unit = self.etc / mod.ROOT_POLICY[2]
        self.link = self.etc / mod.ROOT_LINK
        self.point = self.root / "state/recovery"
        self.obj = mod.Checkpoint(self.repo, self.point, self.etc, privileged=False)

    def prepare(self):
        return self.obj.prepare(self.patch, HELPER)

    def mutate(self):
        git(self.repo, "apply", self.point / "update.patch")
        self.lid.parent.mkdir()
        self.lid.write_text("new lid policy\n")
        self.unit.write_text("new systemd unit\n")
        self.link.parent.mkdir()
        self.link.symlink_to(self.unit)
        self.bluez.with_name(self.bluez.name + ".debianconfigs-original").write_bytes(
            self.bluez.read_bytes())
        self.bluez.write_text("[Policy]\nAutoEnable=true\n")

    def test_exact_restore_dirty_staged_repo_and_system_absence(self):
        self.prepare()
        self.assertTrue((self.point / "COMPLETE").exists())
        self.mutate()
        self.unrelated.write_text("unrelated later modification\n")
        self.config.write_text("later edit to affected config\n")
        self.obj.restore()
        self.assertEqual(self.config.read_text(), "previous uncommitted changes\n")
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o640)
        self.assertEqual(git(self.repo, "diff", "--cached", "--binary"), self.before_index)
        self.assertEqual(self.unrelated.read_text(), "unrelated later modification\n")
        self.assertFalse(self.added.exists())
        self.assertFalse(self.added.parent.parent.exists())
        self.assertFalse(self.lid.exists())
        self.assertFalse(self.unit.exists())
        self.assertFalse(self.link.is_symlink())
        self.assertFalse(self.lid.parent.exists())
        self.assertFalse(self.link.parent.exists())
        self.assertFalse(self.bluez.with_name(self.bluez.name + ".debianconfigs-original").exists())
        self.assertEqual(self.bluez.read_text(), "[Policy]\nAutoEnable=false\n")
        self.assertEqual(self.bluez.stat().st_mode & 0o777, 0o600)
        # Later edits are preserved in the same checkpoint's safety copies.
        rescue = next(self.point.glob("before-restore-*"))
        self.assertEqual((rescue / "repo/0000").read_text(), "later edit to affected config\n")
        self.assertTrue((self.point / "RESTORED").is_file())
        self.obj.restore()  # repeatable; does not discard the original checkpoint

    def test_restore_preexisting_system_files_symlink_and_backup(self):
        self.lid.parent.mkdir()
        self.lid.write_text("original local logind policy\n")
        self.unit.write_text("original custom unit\n")
        self.link.parent.mkdir()
        self.link.symlink_to("../debianconfigs-bluetooth-ready.service")
        original = self.bluez.with_name(self.bluez.name + ".debianconfigs-original")
        original.write_text("existing earlier backup\n")
        self.prepare()
        self.lid.write_text("changed\n")
        self.unit.unlink()
        self.link.unlink()
        original.write_text("changed backup\n")
        self.obj.restore()
        self.assertEqual(self.lid.read_text(), "original local logind policy\n")
        self.assertEqual(self.unit.read_text(), "original custom unit\n")
        self.assertEqual(os.readlink(self.link), "../debianconfigs-bluetooth-ready.service")
        self.assertEqual(original.read_text(), "existing earlier backup\n")

    def test_checkpoint_collision_preserves_original(self):
        self.prepare()
        original = (self.point / "manifest.json").read_bytes()
        with self.assertRaises(FileExistsError):
            self.prepare()
        self.assertEqual((self.point / "manifest.json").read_bytes(), original)

    def test_tampered_backup_rejected_before_any_restore(self):
        self.prepare()
        self.mutate()
        (self.point / "repo/0000").write_text("corrupt backup")
        with self.assertRaisesRegex(ValueError, "Backup integrity failed"):
            self.obj.restore()
        self.assertEqual(self.config.read_text(), "new update configuration\n")
        self.assertTrue(self.lid.exists())

    def test_tampered_manifest_rejected(self):
        self.prepare()
        (self.point / "manifest.json").write_text("{}")
        with self.assertRaisesRegex(ValueError, "manifest checksum"):
            self.obj.restore()

    def test_incomplete_checkpoint_refused(self):
        self.prepare()
        (self.point / "COMPLETE").unlink()
        with self.assertRaisesRegex(ValueError, "incomplete"):
            self.obj.restore()

    def test_symlinked_destination_refused_before_any_restore(self):
        self.prepare()
        self.mutate()
        external = self.root / "protected"
        external.write_text("do not change\n")
        self.lid.unlink()
        self.lid.symlink_to(external)
        with self.assertRaisesRegex(ValueError, "Unexpected filesystem object"):
            self.obj.restore()
        self.assertEqual(external.read_text(), "do not change\n")
        self.assertEqual(self.config.read_text(), "new update configuration\n")

    def test_enabling_new_unit_removes_link_only_and_preserves_unrelated(self):
        self.prepare()
        self.mutate()
        unrelated = self.link.parent / "unrelated.service"
        unrelated.symlink_to("../unrelated.service")
        self.obj.restore()
        self.assertTrue(unrelated.is_symlink())
        self.assertFalse(self.link.is_symlink())
        self.assertTrue(self.link.parent.exists())

    def test_incompatible_patch_refused_before_checkpoint(self):
        self.config.write_text("different pre-patch content\n")
        with self.assertRaises(subprocess.CalledProcessError):
            self.prepare()
        self.assertFalse(self.point.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
