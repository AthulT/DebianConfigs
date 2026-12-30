#!/usr/bin/env python3
"""Version 1 snapshot integrity and staged filesystem restoration."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import stat
import subprocess
import sys
import tempfile

META = ("format-version", "type", "created", "manifest.tsv")
INVENTORY = "integrity.json"
DIGEST = "integrity.sha256"


def file_hash(path):
    h = hashlib.sha256()
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            raise ValueError(f"Not a regular file: {path}")
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def regular(path):
    if not stat.S_ISREG(path.lstat().st_mode):
        raise ValueError(f"Expected regular file: {path}")


def directory(path):
    if not stat.S_ISDIR(path.lstat().st_mode):
        raise ValueError(f"Expected directory: {path}")


def tree(root, hashes=True):
    """Do not follow symlinks; reject special objects and mount boundaries."""
    result = []
    device = root.lstat().st_dev

    def visit(path, name):
        s = path.lstat()
        entry = {"path": name, "mode": stat.S_IMODE(s.st_mode)}
        if stat.S_ISLNK(s.st_mode):
            entry.update(type="symlink", target=os.readlink(path))
        elif stat.S_ISREG(s.st_mode):
            entry.update(type="file", size=s.st_size)
            if hashes:
                entry["sha256"] = file_hash(path)
        elif stat.S_ISDIR(s.st_mode):
            if s.st_dev != device or os.path.ismount(path):
                raise ValueError(f"Mounted directory is not supported: {path}")
            entry["type"] = "directory"
        else:
            raise ValueError(f"Unsupported filesystem object: {path}")
        result.append(entry)
        if entry["type"] == "directory":
            with os.scandir(path) as children:
                names = sorted(child.name for child in children)
            for child in names:
                visit(path / child, child if name == "." else name + "/" + child)

    visit(root, ".")
    return result


def snapshot_inventory(root):
    directory(root)
    for name in META:
        regular(root / name)
    directory(root / "items")
    items = tree(root / "items")
    metadata = {name: tree(root / name)[0] for name in META}
    return (json.dumps({"version": 1, "metadata": metadata, "items": items},
                       sort_keys=True, ensure_ascii=True, indent=2) + "\n").encode()


def seal(root):
    data = snapshot_inventory(root)
    with (root / INVENTORY).open("xb") as f:
        f.write(data)
    with (root / DIGEST).open("x", encoding="ascii") as f:
        f.write(hashlib.sha256(data).hexdigest() + "\n")


def verify(root):
    directory(root)
    for name in ("COMPLETE", INVENTORY, DIGEST):
        regular(root / name)
    expected = (root / INVENTORY).read_bytes()
    if (root / DIGEST).read_text(encoding="ascii") != hashlib.sha256(expected).hexdigest() + "\n":
        raise ValueError("Inventory checksum mismatch")
    if snapshot_inventory(root) != expected:
        raise ValueError("Snapshot contents or metadata do not match the SHA-256 inventory")


def safe_parent(path):
    """Reject symlinked ancestors immediately before every operation."""
    if not path.is_absolute() or path == Path("/") or os.path.normpath(path) != str(path):
        raise ValueError(f"Invalid restore destination: {path}")
    for parent in reversed(path.parents):
        if os.path.lexists(parent) and not stat.S_ISDIR(parent.lstat().st_mode):
            raise ValueError(f"Unsafe restore ancestor: {parent}")


def exists(path):
    return os.path.lexists(path)


def restore(root):
    """Stage every replacement before touching live objects, then rename in place."""
    verify(root)
    records = []
    created = []
    committed = False

    def ensure_parent(parent):
        for part in reversed((parent, *parent.parents)):
            if not exists(part):
                part.mkdir(mode=0o755)
                created.append(part)
            else:
                directory(part)

    try:
        # The Bash caller has already checked the complete manifest against its allowlist.
        for line in (root / "manifest.tsv").read_text(
                encoding="utf-8", errors="surrogateescape").splitlines():
            item, state, dest = line.split("\t")
            path = Path(dest)
            safe_parent(path)
            present = exists(path)
            if present:
                tree(path, hashes=False)
            if state == "absent" and not present:
                continue
            ensure_parent(path.parent)
            stage = Path(tempfile.mkdtemp(prefix=".restore-", dir=path.parent))
            record = {"path": path, "stage": stage, "state": state,
                      "present": present, "moved": False, "installed": False}
            records.append(record)
            if state == "present":
                source = root / "items" / item
                record["expected"] = tree(source)
                subprocess.run(["cp", "-a", "--", str(source), str(stage / "new")],
                               check=True)
                if tree(stage / "new") != record["expected"]:
                    raise ValueError(f"Staged object failed verification: {path}")

        for record in records:
            path, stage = record["path"], record["stage"]
            safe_parent(path)
            if exists(path) != record["present"]:
                raise ValueError(f"Destination changed during restoration: {path}")
            if record["present"]:
                os.rename(path, stage / "previous")
                record["moved"] = True
            if record["state"] == "present":
                os.rename(stage / "new", path)
                record["installed"] = True

        for record in records:
            path = record["path"]
            if record["state"] == "present":
                if tree(path) != record["expected"]:
                    raise ValueError(f"Restored object failed verification: {path}")
            elif exists(path):
                raise ValueError(f"Original absence not restored: {path}")
        committed = True
    except BaseException:
        # Preserve stage directories if any undo operation fails.
        recovery_failed = False
        for record in reversed(records):
            path, stage = record["path"], record["stage"]
            try:
                safe_parent(path)
                if record["installed"]:
                    os.rename(path, stage / "returned")
                if record["moved"]:
                    if exists(path):
                        raise ValueError(f"Unexpected destination during undo: {path}")
                    os.rename(stage / "previous", path)
            except BaseException as exc:
                recovery_failed = True
                print(f"RESTORE RECOVERY FAILED: {exc}; retained {stage}", file=sys.stderr)
        if not recovery_failed:
            for record in records:
                shutil.rmtree(record["stage"], ignore_errors=True)
            for parent in reversed(created):
                try:
                    parent.rmdir()
                except OSError:
                    pass
        raise
    finally:
        if committed:
            for record in records:
                try:
                    shutil.rmtree(record["stage"])
                except OSError as exc:
                    print(f"WARNING: retained restore staging directory: {exc}", file=sys.stderr)
                print(f"Restored: {record['path']}")


def interrupted(signum, _frame):
    raise InterruptedError(f"Received signal {signum}")


def main():
    if len(sys.argv) != 3:
        raise ValueError("Usage: backup-integrity.py check-tree|seal|verify|restore PATH")
    action, path = sys.argv[1], Path(sys.argv[2])
    if action == "check-tree":
        tree(path, hashes=False)
    elif action == "seal":
        seal(path)
    elif action == "verify":
        verify(path)
    elif action == "restore":
        signal.signal(signal.SIGTERM, interrupted)
        signal.signal(signal.SIGINT, interrupted)
        restore(path)
    else:
        raise ValueError(f"Unknown action: {action}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, UnicodeError, subprocess.SubprocessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
