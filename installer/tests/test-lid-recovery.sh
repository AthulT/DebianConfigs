#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
PYTHONDONTWRITEBYTECODE=1 python3 "$ROOT/installer/tests/test-lid-recovery.py"
echo "ALL LID PATCH RECOVERY TESTS PASSED"
