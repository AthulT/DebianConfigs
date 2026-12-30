#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
# Use Debian's Python with the PyGObject package.
exec /usr/bin/python3 "$ROOT/installer/tests/test-centre-panel.py"
