#!/usr/bin/env python3
"""Preserve BlueZ's conffile, changing only [Policy] AutoEnable."""
import re
import sys
from pathlib import Path


def configure(text):
    lines = text.splitlines(keepends=True)
    sections = [(i, m.group(1).strip()) for i, line in enumerate(lines)
                if (m := re.match(r"^\s*\[([^]]+)\]\s*(?:[#;].*)?$", line.rstrip("\r\n")))]
    policy = [i for i, name in sections if name == "Policy"]
    if len(policy) > 1:
        raise ValueError("Multiple BlueZ [Policy] sections; inspect manually")
    if not policy:
        return text + ("" if text.endswith("\n") or not text else "\n") + "\n[Policy]\nAutoEnable=false\n"
    start = policy[0]
    end = next((i for i, _ in sections if i > start), len(lines))
    keys = [i for i in range(start + 1, end)
            if re.match(r"^\s*AutoEnable\s*=", lines[i])]
    if len(keys) > 1:
        raise ValueError("Multiple BlueZ AutoEnable settings; inspect manually")
    if keys:
        i = keys[0]
        if re.fullmatch(r"\s*AutoEnable\s*=\s*false\s*", lines[i]):
            return text
        lines[i] = "AutoEnable=false\n"
    else:
        if not lines[start].endswith("\n"):
            lines[start] += "\n"
        lines.insert(start + 1, "AutoEnable=false\n")
    return "".join(lines)


if __name__ == "__main__":
    try:
        # Use bytes to preserve unrelated CRLF and non-ASCII text exactly.
        source = Path(sys.argv[1]).read_bytes().decode("utf-8")
        sys.stdout.write(configure(source))
    except (OSError, UnicodeError, ValueError, IndexError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(1)
