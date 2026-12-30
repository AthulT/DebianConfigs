#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_ROOT=$(
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
    pwd
)

SANDBOX=$(mktemp -d)

trap 'rm -rf -- "$SANDBOX"' EXIT

die()
{
    printf '[ERROR] %s\n' "$*" >&2
    exit 1
}

source "$PROJECT_ROOT/installer/path-safety.sh"

PASSED=0

pass()
{
    PASSED=$((PASSED + 1))
    printf 'PASS: %s\n' "$*"
}

expect_failure()
{
    if ( "$@" ); then
        die "Unsafe path unexpectedly accepted: $*"
    fi
}

mkdir -p \
    "$SANDBOX/home/.config/hypr" \
    "$SANDBOX/external"

printf 'Protected content\n' \
    > "$SANDBOX/external/protected.conf"

printf 'Regular file\n' \
    > "$SANDBOX/home/regular-file"

ln -s "$SANDBOX/external" \
    "$SANDBOX/home/.config/redirected"

ln -s "$SANDBOX/external/protected.conf" \
    "$SANDBOX/home/final-link"

ln -s "$SANDBOX/nonexistent" \
    "$SANDBOX/home/dangling-link"

printf '\n=== TEST 1: Valid absolute path ===\n'

path_validate_absolute "$SANDBOX/home"

pass "Absolute path accepted"

printf '\n=== TEST 2: Relative path ===\n'

expect_failure path_validate_absolute "relative/path"

pass "Relative path rejected"

printf '\n=== TEST 3: Root directory ===\n'

expect_failure path_validate_absolute "/"

pass "Root directory rejected"

printf '\n=== TEST 4: Path traversal ===\n'

expect_failure path_validate_absolute \
    "$SANDBOX/home/../external"

pass "Noncanonical traversal rejected"

printf '\n=== TEST 5: Unsupported characters ===\n'

expect_failure path_validate_absolute \
    "$SANDBOX/"$'invalid\tpath'

expect_failure path_validate_absolute \
    "$SANDBOX/"$'invalid\npath'

expect_failure path_validate_absolute \
    "$SANDBOX/"$'invalid\rpath'

pass "Unsupported characters rejected"

printf '\n=== TEST 6: Existing directory ===\n'

path_validate_directory "$SANDBOX/home/.config/hypr"

pass "Existing directory accepted"

printf '\n=== TEST 7: Missing directory ===\n'

path_validate_directory \
    "$SANDBOX/home/new/nested/directory"

[[ ! -e "$SANDBOX/home/new" ]]

pass "Missing directory accepted without creation"

printf '\n=== TEST 8: Symlinked parent ===\n'

expect_failure path_validate_parent \
    "$SANDBOX/home/.config/redirected/protected.conf"

pass "Symlinked parent rejected"

printf '\n=== TEST 9: Nested symlink ===\n'

expect_failure path_validate_directory \
    "$SANDBOX/home/.config/redirected/new/directory"

pass "Nested symlink traversal rejected"

printf '\n=== TEST 10: Final symlink preservation ===\n'

path_validate_parent "$SANDBOX/home/final-link"

[[ -L "$SANDBOX/home/final-link" ]]

pass "Final symlink allowed for backup"

printf '\n=== TEST 11: Dangling final symlink ===\n'

path_validate_parent "$SANDBOX/home/dangling-link"

[[ -L "$SANDBOX/home/dangling-link" ]]

pass "Dangling final symlink allowed for backup"

printf '\n=== TEST 12: Symlinked regular file ===\n'

expect_failure path_validate_regular_file \
    "$SANDBOX/home/final-link"

pass "Symlink rejected for regular-file deployment"

printf '\n=== TEST 13: Non-directory ancestor ===\n'

expect_failure path_validate_parent \
    "$SANDBOX/home/regular-file/child.conf"

pass "Non-directory ancestor rejected"

printf '\n=== TEST 14: Incorrect object type ===\n'

expect_failure path_validate_directory \
    "$SANDBOX/home/regular-file"

expect_failure path_validate_regular_file \
    "$SANDBOX/home/.config"

pass "Incorrect filesystem object types rejected"

printf '\n=== TEST 15: Protected content ===\n'

grep -qx 'Protected content' \
    "$SANDBOX/external/protected.conf"

[[ -L "$SANDBOX/home/.config/redirected" ]]
[[ -L "$SANDBOX/home/final-link" ]]
[[ -L "$SANDBOX/home/dangling-link" ]]

pass "External content and symbolic links preserved"

printf '\n=== Path safety regression summary ===\n'
printf 'Passed: %s/15\n' "$PASSED"

[[ "$PASSED" -eq 15 ]]

echo "ALL PATH SAFETY TESTS PASSED"
