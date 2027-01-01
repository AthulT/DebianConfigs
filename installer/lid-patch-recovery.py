#!/usr/bin/env python3
"""One pre-patch recovery point for the lid/audio/Bluetooth update.

Run the copy extracted from the patch before applying it. Recovery is scoped to
the patch's exact worktree files and fixed system policy paths; it neither
resets git nor changes other system files. The saved copy runs from a TTY.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile

ROOT_POLICY = (
    "bluetooth/main.conf",
    "systemd/logind.conf.d/90-debianconfigs-lid.conf",
    "systemd/system/debianconfigs-bluetooth-ready.service",
)
ROOT_LINK = "systemd/system/multi-user.target.wants/debianconfigs-bluetooth-ready.service"
ROOT_PATHS = ROOT_POLICY + tuple(
    name + suffix for name in ROOT_POLICY
    for suffix in (".debianconfigs-original", ".debianconfigs-new")
) + (ROOT_LINK,)
ROOT_DIRS = ("systemd/logind.conf.d", "systemd/system/multi-user.target.wants")
VERSION = 1


def command(*args, capture=False, cwd=None, privileged=False):
    argv = (["sudo"] if privileged else []) + [str(x) for x in args]
    return subprocess.run(argv, check=True, cwd=cwd,
                          stdout=subprocess.PIPE if capture else None).stdout


def sha(path, privileged=False):
    if privileged:
        data = command("cat", "--", path, capture=True, privileged=True)
        return hashlib.sha256(data).hexdigest()
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def safe_path(path, final_link=False):
    """Refuse symlink traversal, special files, and non-directory ancestors."""
    p = Path(path)
    if not p.is_absolute() or ".." in p.parts:
        raise ValueError(f"Unsafe path: {p}")
    for parent in reversed(p.parents):
        try:
            mode = parent.lstat().st_mode
        except FileNotFoundError:
            continue
        if not stat.S_ISDIR(mode):
            raise ValueError(f"Unsafe ancestor: {parent}")
    try:
        mode = p.lstat().st_mode
    except FileNotFoundError:
        return
    if not (stat.S_ISREG(mode) or (final_link and stat.S_ISLNK(mode))):
        raise ValueError(f"Unexpected filesystem object: {p}")


def directory(path):
    p = Path(path)
    # Check its ancestors and reject a symlink/non-directory at the leaf.
    safe_path(p / ".directory-check")
    return p.is_dir()


def fingerprint(path, privileged=False, link=False):
    safe_path(path, final_link=link)
    try:
        info = path.lstat()
    except FileNotFoundError:
        return {"type": "absent"}
    meta = {"mode": stat.S_IMODE(info.st_mode), "uid": info.st_uid,
            "gid": info.st_gid, "mtime_ns": info.st_mtime_ns}
    if stat.S_ISLNK(info.st_mode):
        return dict(meta, type="symlink", target=os.readlink(path))
    return dict(meta, type="file", sha256=sha(path, privileged))


def same(a, b):
    # Directory metadata is intentionally outside recovery scope; regular file
    # bytes, mode, owner/group, mtime and link target are checked.
    return a == b


def digest_bytes(data):
    return hashlib.sha256(data).hexdigest()


def patch_paths(repo, patch):
    result = command("git", "-C", repo, "apply", "--numstat", "-z", patch, capture=True)
    names = []
    for row in result.split(b"\0"):
        if not row:
            continue
        fields = row.decode("utf-8").split("\t", 2)
        if len(fields) != 3:
            raise ValueError("Renames or unusual patch paths are not supported")
        _, _, name = fields
        if (not re.fullmatch(r"[A-Za-z0-9._/-]+", name)
                or any(x in ("", ".", "..", ".git") for x in name.split("/"))
                or not (name == "install.sh" or name == "docs/HYPRLAND.md"
                        or name.startswith(("configs/hypr/", "installer/")))):
            raise ValueError(f"Unexpected patch path: {name!r}")
        names.append(name)
    if not names or len(set(names)) != len(names):
        raise ValueError("Empty or duplicate patch paths")
    return sorted(names)


def atomic_json(path, value):
    data = (json.dumps(value, indent=2, sort_keys=True) + "\n").encode()
    fd, tmp = tempfile.mkstemp(prefix=".manifest-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    return data


class Checkpoint:
    def __init__(self, repo, point, etc=Path("/etc"), privileged=True):
        self.repo = Path(repo).absolute()
        self.point = Path(point).absolute()
        self.etc = Path(etc).absolute()
        self.privileged = privileged  # False only for isolated unit tests

    def root(self, *args, capture=False):
        return command(*args, capture=capture, privileged=self.privileged)

    def verify_repo(self):
        if not directory(self.repo):
            raise ValueError(f"Repository not present: {self.repo}")
        top = Path(command("git", "-C", self.repo, "rev-parse",
                           "--show-toplevel", capture=True).decode().strip())
        if self.repo != top:
            raise ValueError("Use the original Git repository root, not a symlink")

    def snapshot_object(self, source, item, root, link):
        meta = fingerprint(source, privileged=root and self.privileged, link=link)
        if meta["type"] != "absent":
            copier = self.root if root else command
            copier("cp", "-a", "--", source, item)
            if not same(meta, fingerprint(item, root and self.privileged, link)):
                raise RuntimeError(f"Backup copy differs from original: {source}")
        return meta

    def prepare(self, patch, helper):
        self.verify_repo()
        names = patch_paths(self.repo, patch)
        command("git", "-C", self.repo, "apply", "--check", patch)
        # Ensure no root policy write can traverse a symlink and reject stale
        # staging files before making a checkpoint or applying the patch.
        for n in names:
            safe_path(self.repo / n)
        for n in ROOT_PATHS:
            p = self.etc / n
            safe_path(p, final_link=n == ROOT_LINK)
            if n.endswith(".debianconfigs-new") and os.path.lexists(p):
                raise ValueError(f"Stale policy staging file; review first: {p}")
        for n in ROOT_DIRS:
            directory(self.etc / n)
        # Do not place recovery point below the repository.
        if self.point == self.repo or self.repo in self.point.parents:
            raise ValueError("Recovery point must be outside the Git repository")
        directory(self.point.parent)
        self.point.parent.mkdir(parents=True, exist_ok=True)
        directory(self.point)
        self.point.mkdir(mode=0o700)  # collision refuses to destroy old backup
        (self.point / "repo").mkdir(mode=0o700)
        (self.point / "system").mkdir(mode=0o700)
        shutil.copyfile(patch, self.point / "update.patch")
        shutil.copyfile(helper, self.point / "restore.py")
        (self.point / "restore.py").chmod(0o700)
        data = {"version": VERSION, "repo": str(self.repo),
                "head": command("git", "-C", self.repo, "rev-parse", "HEAD",
                                capture=True).decode().strip(),
                "patch_sha256": sha(self.point / "update.patch"),
                "helper_sha256": sha(self.point / "restore.py"),
                "repo_objects": {}, "system_objects": {},
                "missing_repo_dirs": [], "missing_system_dirs": []}
        missing = set()
        for i, n in enumerate(names):
            p = self.repo / n
            for parent in p.parents:
                if parent == self.repo:
                    break
                if not directory(parent):
                    missing.add(str(parent.relative_to(self.repo)))
            item = self.point / "repo" / f"{i:04d}"
            data["repo_objects"][n] = self.snapshot_object(p, item, False, False)
        data["missing_repo_dirs"] = sorted(missing)
        for i, n in enumerate(ROOT_PATHS):
            data["system_objects"][n] = self.snapshot_object(
                self.etc / n, self.point / "system" / f"{i:04d}", True, n == ROOT_LINK)
        data["missing_system_dirs"] = [n for n in ROOT_DIRS if not directory(self.etc / n)]
        original = atomic_json(self.point / "manifest.json", data)
        (self.point / "manifest.sha256").write_text(digest_bytes(original) + "\n")
        self.verify(require_complete=False)
        (self.point / "COMPLETE").touch(exist_ok=False)
        # Flush the checkpoint filesystem before making the first mutation.
        command("sync", "-f", self.point)
        print(f"Verified single recovery checkpoint: {self.point}", flush=True)
        return data

    def verify(self, require_complete=True):
        if not directory(self.point):
            raise ValueError("Recovery checkpoint not found")
        if require_complete:
            safe_path(self.point / "COMPLETE")
            if not (self.point / "COMPLETE").is_file():
                raise ValueError("Checkpoint is incomplete; no installation was started")
        for name in ("manifest.json", "manifest.sha256", "update.patch", "restore.py"):
            safe_path(self.point / name)
        for name in ("repo", "system"):
            if not directory(self.point / name):
                raise ValueError(f"Missing checkpoint directory: {name}")
        raw = (self.point / "manifest.json").read_bytes()
        if digest_bytes(raw) != (self.point / "manifest.sha256").read_text().strip():
            raise ValueError("Recovery manifest checksum failed")
        data = json.loads(raw)
        if (data["version"] != VERSION or data["repo"] != str(self.repo)
                or sha(self.point / "update.patch") != data["patch_sha256"]
                or sha(self.point / "restore.py") != data["helper_sha256"]):
            raise ValueError("Recovery checkpoint identity or content verification failed")
        names = patch_paths(self.repo, self.point / "update.patch")
        if (set(data["repo_objects"]) != set(names)
                or set(data["system_objects"]) != set(ROOT_PATHS)):
            raise ValueError("Recovery scope does not match the saved patch")
        ancestors = set()
        for n in names:
            ancestors.update(str(p) for p in Path(n).parents if str(p) != ".")
        if (not set(data["missing_repo_dirs"]) <= ancestors
                or not set(data["missing_system_dirs"]) <= set(ROOT_DIRS)):
            raise ValueError("Unexpected recovery directory")
        # Validate all originals and all live destinations before any write.
        for root, mapping, keys, base in (
                (False, data["repo_objects"], names, self.repo),
                (True, data["system_objects"], ROOT_PATHS, self.etc)):
            for i, n in enumerate(keys):
                link = root and n == ROOT_LINK
                item = self.point / ("system" if root else "repo") / f"{i:04d}"
                if not same(mapping[n], fingerprint(item, root and self.privileged, link)):
                    raise ValueError(f"Backup integrity failed: {n}")
                safe_path(base / n, final_link=link)
        return data

    def restore_object(self, dest, item, meta, root, link):
        privileged = root and self.privileged
        execute = self.root if root else command
        now = fingerprint(dest, privileged, link)
        if same(now, meta):
            return
        if meta["type"] == "absent":
            # Never recursively remove anything. Exact patch-created files
            # and the single fixed enablement link only.
            execute("rm", "-f", "--", dest)
            return
        execute("mkdir", "-p", "--", dest.parent)
        safe_path(dest, final_link=link)
        # Stage a metadata-preserving copy in the same filesystem and rename.
        stage = Path(execute("mktemp", "-d", str(dest.parent / ".lid-restore-XXXXXXXX"),
                             capture=True).decode().strip())
        try:
            execute("cp", "-a", "--", item, stage / "item")
            execute("mv", "-T", "--", stage / "item", dest)
        finally:
            execute("rm", "-f", "--", stage / "item")
            execute("rmdir", "--", stage)
        if not same(meta, fingerprint(dest, privileged, link)):
            raise RuntimeError(f"Restoration verification failed: {dest}")

    def restore(self):
        self.verify_repo()
        data = self.verify()
        current_head = command("git", "-C", self.repo, "rev-parse", "HEAD",
                               capture=True).decode().strip()
        if current_head != data["head"]:
            print("WARNING: Git HEAD changed since backup; restoring files only, not commits or index.")
        # Keep a byte-for-byte copy of the pre-restore state in the same
        # checkpoint (including later local edits) before changing any paths.
        rescue = Path(tempfile.mkdtemp(prefix="before-restore-", dir=self.point))
        for root, mapping, keys, base in (
                (False, data["repo_objects"], sorted(data["repo_objects"]), self.repo),
                (True, data["system_objects"], ROOT_PATHS, self.etc)):
            side = rescue / ("system" if root else "repo")
            side.mkdir(mode=0o700)
            saved = {}
            for i, n in enumerate(keys):
                link = root and n == ROOT_LINK
                saved[n] = self.snapshot_object(base / n, side / f"{i:04d}", root, link)
            atomic_json(side / "manifest.json", saved)
        print(f"Pre-restore safety copies: {rescue}", flush=True)
        # Restore the privileged policy first, then repository files. Existing
        # services are not stopped; reboot activates the restored settings.
        for root, mapping, keys, base in (
                (True, data["system_objects"], ROOT_PATHS, self.etc),
                (False, data["repo_objects"], sorted(data["repo_objects"]), self.repo)):
            for i, n in enumerate(keys):
                self.restore_object(base / n, self.point / ("system" if root else "repo") / f"{i:04d}",
                                    mapping[n], root, root and n == ROOT_LINK)
            missing = data["missing_system_dirs" if root else "missing_repo_dirs"]
            execute = self.root if root else command
            for n in sorted(missing, key=lambda x: (-x.count("/"), x)):
                p = base / n
                if directory(p):
                    try:
                        execute("rmdir", "--", p)
                    except subprocess.CalledProcessError:
                        print(f"Preserving nonempty directory: {p}")
        # Verify all restored objects, including absence, before declaring success.
        for root, mapping, base in ((False, data["repo_objects"], self.repo),
                                    (True, data["system_objects"], self.etc)):
            for n, meta in mapping.items():
                if not same(meta, fingerprint(base / n, root and self.privileged,
                                              root and n == ROOT_LINK)):
                    raise RuntimeError(f"Final restoration mismatch: {n}")
        if self.privileged:
            self.root("systemctl", "daemon-reload")
        (self.point / "RESTORED").touch()
        print("PASS: Pre-patch repository files and system policies restored. Reboot to finish.", flush=True)


def checkpoint_path():
    root = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    return root / "debianconfigs/lid-patch-recovery"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    apply = sub.add_parser("apply")
    apply.add_argument("repo", type=Path)
    apply.add_argument("patch", type=Path)
    sub.add_parser("verify")
    sub.add_parser("restore")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Run as your normal user; only specific system-file commands use sudo.")
    if args.action == "apply":
        point = checkpoint_path().absolute()
        if os.path.lexists(point):
            raise ValueError(f"Recovery point already exists. Review it first: {point}")
        repo = args.repo.absolute()
        patch = args.patch.absolute()
        safe_path(patch)
        state = command("hyprctl", "locked", capture=True).decode().strip().lower()
        if state not in ("no", "false", "0", "unlocked"):
            raise ValueError(f"Unexpected Hyprland lock state: {state!r}")
        command("sudo", "-v")
        obj = Checkpoint(repo, point)
        obj.prepare(patch, Path(__file__).absolute())
        with (point / "before-diagnostics.txt").open("w") as report:
            for argv in (("hyprctl", "-j", "monitors", "all"),
                         ("rfkill", "list"), ("bluetoothctl", "show"),
                         ("systemctl", "is-enabled", "debianconfigs-bluetooth-ready.service")):
                print("$ " + shlex.join(argv), file=report)
                try:
                    result = subprocess.run(argv, text=True, capture_output=True, timeout=5)
                    print(result.stdout + result.stderr, file=report)
                except (OSError, subprocess.SubprocessError) as exc:
                    print(f"Diagnostics unavailable: {exc}", file=report)
        recovery = shlex.join(["python3", str(point / "restore.py"), "restore"])
        print(f"Emergency recovery (also from a TTY):\n{recovery}", flush=True)
        # Apply the verified saved copy, not a file that could have changed.
        command("git", "-C", repo, "apply", point / "update.patch")
        command("bash", "installer/tests/run-all.sh", cwd=repo)
        command("bash", "installer/stow-migrate.sh", "--verify", cwd=repo)
        command("git", "-C", repo, "diff", "--check")
        command("bash", "installer/power-policy.sh", "--dry-run", cwd=repo)
        command("bash", "installer/power-policy.sh", "--apply", cwd=repo)
        command("git", "-C", repo, "status", "--short")
        (point / "APPLIED").touch()
        print("ALL PATCH CHECKS PASSED. Recovery point retained. Reboot manually.", flush=True)
    else:
        point = Path(__file__).absolute().parent
        directory(point)
        safe_path(point / "manifest.json")
        raw = (point / "manifest.json").read_bytes()
        safe_path(point / "manifest.sha256")
        if digest_bytes(raw) != (point / "manifest.sha256").read_text().strip():
            raise ValueError("Recovery manifest checksum failed")
        repo = Path(json.loads(raw)["repo"])
        command("sudo", "-v")
        obj = Checkpoint(repo, point)
        obj.verify_repo()
        if args.action == "verify":
            obj.verify()
            print("PASS: Recovery checkpoint and all saved objects verified.")
        else:
            obj.restore()


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, KeyError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        print("Stopped. If a COMPLETE checkpoint exists, use its restore.py restore command; no Git reset is needed.", file=sys.stderr)
        sys.exit(1)
