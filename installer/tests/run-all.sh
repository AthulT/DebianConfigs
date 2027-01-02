#!/usr/bin/env bash
# One command for the entire installer regression suite.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

printf '\n=== Syntax checks ===\n'
bash -n install.sh
while IFS= read -r -d '' script; do
    bash -n "$script"
done < <(find installer -type f -name '*.sh' -print0)
python3 - <<'PY'
from pathlib import Path
for p in Path("installer").glob("*.py"):
    compile(p.read_text(encoding="utf-8"), str(p), "exec")
    print(f"PASS: {p}")
PY
echo "PASS: All installer shell syntax checks"

suites=(
    test-path-safety
    test-path-integration
    test-backup-safety
    test-backup-integrity
    test-prune-backups
    test-deploy
    test-stow-migration
    test-centre-panel
    test-workspaces
    test-themes
    test-optional-themes
    test-config-centre
    test-display-menu
    test-audio-routing
    test-lid-session
    test-power-policy
    test-lid-recovery
    test-assets
    test-services
    test-display-manager
    test-installer
)
passed=0
failed=0
logs=$(mktemp -d)
trap 'rm -rf -- "$logs"' EXIT

for suite in "${suites[@]}"; do
    printf '\n=== %s ===\n' "$suite"
    if bash "installer/tests/$suite.sh" > "$logs/$suite.log" 2>&1; then
        tail -n 4 "$logs/$suite.log"
        passed=$((passed + 1))
        printf 'PASS: %s\n' "$suite"
    else
        cat "$logs/$suite.log"
        failed=$((failed + 1))
        printf 'FAIL: %s\n' "$suite" >&2
    fi
done

printf '\n=== Regression suite summary ===\n'
printf 'Suites passed: %d/%d\n' "$passed" "${#suites[@]}"
printf 'Suites failed: %d\n' "$failed"
(( failed == 0 )) || exit 1
echo "ALL REGRESSION SUITES PASSED"
