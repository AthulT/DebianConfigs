#!/usr/bin/env bash
# Clean only explicitly scoped DebianConfigs backups. Default: read-only report.
set -Eeuo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/debianconfigs"
BACKUP_DIR="$STATE_DIR/backups"
LEGACY_DIR="$HOME/.config-backups"
MANAGED_CONFIGS=(hypr waybar kitty rofi swaync swayosd themes)
DRY_RUN=1
REVIEW=0

log(){ printf '[INFO] %s\n' "$*"; }
die(){ printf '[ERROR] %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --apply) DRY_RUN=0 ;;
        --review) REVIEW=1 ;;
        --help|-h)
            echo "Usage: $0 [--dry-run|--apply] [--review]"
            echo "Preview by default. Apply deletes verified duplicates after confirmation."
            echo "With --review, explicitly select additional distinct/legacy backups."
            exit 0 ;;
        *) die "Unknown option: $arg" ;;
    esac
done
(( EUID != 0 )) || die "Run as your normal user, not root."

source "$REPO_DIR/installer/backup.sh"
source "$REPO_DIR/installer/rollback.sh"
path_validate_directory "$REPO_DIR"
path_validate_directory "$BACKUP_DIR"
path_validate_directory "$LEGACY_DIR"
path_validate_regular_file "$STATE_DIR/install.lock"

# Protect unusual XDG paths and repositories stored beneath a backup folder.
overlap() { [[ "$1/" == "$2/"* || "$2/" == "$1/"* ]]; }
for protected in "$REPO_DIR" "$CONFIG_HOME" "$DATA_HOME" "$STATE_DIR"; do
    path_validate_absolute "$protected"
    overlap "$LEGACY_DIR" "$protected" &&
        die "Manual backup root overlaps protected path: $protected"
done
for protected in "$REPO_DIR" "$CONFIG_HOME" "$DATA_HOME"; do
    overlap "$BACKUP_DIR" "$protected" &&
        die "Installer backup root overlaps protected path: $protected"
done

# Before destructive work, require a clean checkout and confirm its revision
# actually exists at the intended GitHub remote. No fetch/push is performed.
if (( ! DRY_RUN )); then
    [[ -t 0 ]] || die "Apply requires an interactive terminal."
    [[ "$(git -C "$REPO_DIR" branch --show-current)" == main ]] || die "Switch to main first."
    [[ -z "$(git -C "$REPO_DIR" status --porcelain --untracked-files=normal)" ]] ||
        die "Review, commit and push repository changes first."
    origin=$(git -C "$REPO_DIR" remote get-url origin)
    case "$origin" in
        https://github.com/AthulT/DebianConfigs.git|https://github.com/AthulT/DebianConfigs|git@github.com:AthulT/DebianConfigs.git|ssh://git@github.com/AthulT/DebianConfigs.git) ;;
        *) die "Unexpected repository origin: $origin" ;;
    esac
    remote=$(git -C "$REPO_DIR" ls-remote --exit-code origin refs/heads/main)
    [[ "${remote%%$'\t'*}" == "$(git -C "$REPO_DIR" rev-parse HEAD)" ]] ||
        die "Local HEAD does not match GitHub main. Commit/push or reconcile before cleanup."
    [[ -d "$STATE_DIR" ]] || die "Installer state missing."
    exec 9>>"$STATE_DIR/install.lock"
    flock -n 9 || die "Installer is running."
    bash "$REPO_DIR/installer/stow-migrate.sh" --verify
fi

# Check only exact snapshot directories and reject extra root objects not
# included in the integrity inventory. Do not follow symlinks or mount points.
snapshot_prunable()
{
    local p="$1" f name
    [[ "${p##*/}" =~ ^[0-9]{8}T[0-9]{6}\.[0-9]{9}Z-[A-Za-z0-9]{8}$ ]] || return 1
    [[ -d "$p" && ! -L "$p" ]] || return 1
    for f in "$p"/* "$p"/.[!.]* "$p"/..?*; do
        [[ -e "$f" || -L "$f" ]] || continue
        name="${f##*/}"
        case "$name" in
            format-version|type|created|manifest.tsv|integrity.json|integrity.sha256|COMPLETE|items) ;;
            *) return 1 ;;
        esac
    done
    (rollback_validate "$p") >/dev/null 2>&1 || return 1
    backup_integrity check-tree "$p" >/dev/null 2>&1 || return 1
}

snapshot_signature()
{
    # Exclude timestamps, but compare the exact manifest and the complete
    # inventory of paths, bytes, modes and link targets.
    python3 - "$1" <<'PY'
import hashlib, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
h = hashlib.sha256()
h.update((p / 'manifest.tsv').read_bytes())
data = json.loads((p / 'integrity.json').read_text())
h.update(json.dumps(data['items'], sort_keys=True, separators=(',', ':')).encode())
print(h.hexdigest())
PY
}

declare -a duplicates=() choices=() selected=() valid=()
declare -A newest=() retained=() fingerprint=()
shopt -s nullglob
for p in "$BACKUP_DIR"/*; do
    if ! snapshot_prunable "$p"; then
        printf 'KEEP (unverified/legacy): %q\n' "$p"
        continue
    fi
    valid+=("$p")
done

# First protect the newest verified snapshot of each type, regardless of bytes.
# Sort using the validated timestamp from the metadata, not directory mtime.
while IFS=$'\t' read -r created p; do
    [[ -n "$p" ]] || continue
    kind=$(cat "$p/type")
    if [[ -z "${newest[$kind]:-}" ]]; then
        newest["$kind"]="$p"
        retained["$p"]=1
    fi
    key="$kind:$(snapshot_signature "$p")"
    if [[ -n "${retained[$p]:-}" || -z "${fingerprint[$key]:-}" ]]; then
        if [[ -n "${retained[$p]:-}" ]]; then
            printf 'KEEP (newest %s): %q\n' "$kind" "$p"
        else
            printf 'REVIEW (distinct): %q\n' "$p"
            choices+=("$p")
        fi
        fingerprint["$key"]="$p"
    else
        printf 'DUPLICATE: %q\n' "$p"
        duplicates+=("$p")
    fi
done < <(
    for p in "${valid[@]}"; do printf '%s\t%s\n' "$(cat "$p/created")" "$p"; done |
        LC_ALL=C sort -r
)

# A manual backup folder is never inferred to be redundant just because Git
# exists. Only immediate real directories can be offered for explicit review.
for p in "$LEGACY_DIR"/* "$LEGACY_DIR"/.[!.]* "$LEGACY_DIR"/..?*; do
    if [[ -d "$p" && ! -L "$p" ]] &&
       (path_validate_directory "$p") >/dev/null 2>&1 &&
       backup_integrity check-tree "$p" >/dev/null 2>&1; then
        printf 'REVIEW (manual backup): %q\n' "$p"
        choices+=("$p")
    else
        printf 'KEEP (unrecognized or unsafe): %q\n' "$p"
    fi
done

printf '\nVerified duplicate snapshots: %s\n' "${#duplicates[@]}"
printf 'Distinct/manual folders available for explicit review: %s\n' "${#choices[@]}"
if (( ${#choices[@]} )); then
    printf '\n=== Optional manual selections ===\n'
    for i in "${!choices[@]}"; do
        printf '%d. %q\n' "$((i+1))" "${choices[$i]}"
        du -sh -- "${choices[$i]}"
    done
fi
if (( DRY_RUN )); then
    log "Read-only preview. Nothing deleted."
    exit 0
fi
[[ -n "${newest[installation]:-}" ]] || die "No verified installation recovery point; nothing deleted."

# Optional additional deletion requires deliberate individual numbers.
if (( REVIEW && ${#choices[@]} )); then
    printf '\nInspect any unique folder before removal; local-only history may be lost.\n'
    printf 'Enter space-separated item numbers to DELETE, or Enter to keep all: '
    read -r -a numbers
    declare -A chosen=()
    for n in "${numbers[@]}"; do
        [[ "$n" =~ ^[1-9][0-9]{0,5}$ ]] || die "Invalid selection: $n"
        (( n <= ${#choices[@]} )) || die "Selection out of range: $n"
        [[ -z "${chosen[$n]:-}" ]] || continue
        chosen["$n"]=1
        selected+=("${choices[$((n-1))]}")
    done
fi
targets=("${duplicates[@]}" "${selected[@]}")
(( ${#targets[@]} )) || { log "No backups selected for deletion."; exit 0; }

# If a distinct snapshot was selected, its duplicates are part of the same
# explicitly approved removal. Newest snapshots cannot be selected.
printf '\n=== Exact directories to permanently delete ===\n'
for p in "${targets[@]}"; do printf '%q\n' "$p"; du -sh -- "$p"; done
printf 'Type DELETE to confirm (anything else cancels): '
read -r answer
[[ "$answer" == DELETE ]] || { log "Cancelled; nothing deleted."; exit 0; }

# Recheck scope and safety immediately before deletion. Never delete a parent
# directory, an unknown path, a symlink, mount or special object.
for p in "${targets[@]}"; do
    case "$(dirname -- "$p")" in
        "$BACKUP_DIR")
            [[ -z "${retained[$p]:-}" ]] || die "Protected recovery point: $p"
            snapshot_prunable "$p" || die "Snapshot changed or is unsafe: $p"
            ;;
        "$LEGACY_DIR")
            path_validate_directory "$p"
            [[ -d "$p" ]] || die "Folder disappeared: $p"
            backup_integrity check-tree "$p" || die "Unsafe manual backup: $p"
            ;;
        *) die "Unexpected deletion destination: $p" ;;
    esac
    rm -rf --one-file-system -- "$p"
    printf 'Removed: %q\n' "$p"
done
log "Selected backup cleanup completed. Recovery points and local settings retained."
