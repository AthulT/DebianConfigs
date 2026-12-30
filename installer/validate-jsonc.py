#!/usr/bin/env python3
"""Validate JSONC without stripping comment-looking text inside strings."""
import json
import re
import sys
from pathlib import Path

token = re.compile(r'"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/')
trailing = re.compile(r'"(?:\\.|[^"\\])*"|,(?=\s*[}\]])')
for name in sys.argv[1:]:
    try:
        text = Path(name).read_text(encoding="utf-8")
        text = token.sub(lambda m: m[0] if m[0].startswith('"') else
                         ''.join(c if c in '\r\n' else ' ' for c in m[0]), text)
        text = trailing.sub(lambda m: m[0] if m[0].startswith('"') else '', text)
        json.loads(text)
    except (OSError, ValueError) as exc:
        print(f"{name}: {exc}", file=sys.stderr)
        sys.exit(1)
