#!/usr/bin/env bash

# ============================================================
# DebianConfigs desktop asset installation
# ============================================================

ASSET_FONTS=()

ASSET_FONT_DIR=""
ASSET_WALLPAPER_DIR=""
ASSET_AVATAR=""

ASSET_JPEG_SOURCE=""
ASSET_PNG_SOURCE=""

ASSET_ACCOUNTS_DIR="${ASSET_ACCOUNTS_DIR:-/var/lib/AccountsService/icons}"

assets_paths()
{
    ASSET_FONT_DIR="$DATA_HOME/fonts/DebianConfigs"
    ASSET_WALLPAPER_DIR="$HOME/Pictures/Wallpapers"
    ASSET_AVATAR="$DATA_HOME/hyprlock/avatar"

    ASSET_JPEG_SOURCE="$REPO_DIR/Picutres/Wallpapers/dune.jpg"
    ASSET_PNG_SOURCE="$REPO_DIR/configs/kitty/Wallpapers/debian_dune.png"
}

assets_image_type()
{
    local image="$1"

    [[ -f "$image" && -r "$image" ]] ||
        return 1

    file -Lb --mime-type -- "$image"
}

assets_image_valid()
{
    local type

    type=$(assets_image_type "$1") ||
        return 1

    case "$type" in
        image/png|image/jpeg)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

assets_collect_fonts()
{
    local font
    local basename
    local -A seen=()

    ASSET_FONTS=()

    [[ -d "$REPO_DIR/fonts" && ! -L "$REPO_DIR/fonts" ]] ||
        die "Repository font directory is missing or invalid."

    while IFS= read -r -d '' font; do
        basename="${font##*/}"

        if [[ -n "${seen[$basename]+present}" ]]; then
            die "Duplicate font filename: $basename"
        fi

        seen["$basename"]=1

        if ! fc-scan --format '%{family}\n' "$font" \
            >/dev/null; then
            die "Invalid font: $font"
        fi

        ASSET_FONTS+=("$font")

    done < <(
        find "$REPO_DIR/fonts" -type f \
            \( -iname '*.ttf' -o -iname '*.otf' \) \
            -print0 | sort -z
    )

    (( ${#ASSET_FONTS[@]} > 0 )) ||
        die "No repository fonts found."

    log "Validated ${#ASSET_FONTS[@]} repository fonts."
}

assets_validate()
{
    local command
    local directory
    local canonical

    assets_paths

    for command in \
        fc-scan fc-cache fc-list file cmp \
        install python3 diff
    do
        command -v "$command" >/dev/null 2>&1 ||
            die "Required asset command missing: $command"
    done

    backup_build_paths
    backup_validate_paths

    # Refuse symlinked destination parent directories.
    # This avoids writing through an unexpected redirection.
    for directory in \
        "$DATA_HOME/fonts" \
        "$DATA_HOME/hyprlock" \
        "$ASSET_WALLPAPER_DIR"
    do
        canonical=$(realpath -m -- "$directory")

        [[ "$canonical" == "$(realpath -ms -- "$directory")" ]] ||
            die "Asset destination has a symlinked parent: $directory"
    done

    [[ ! -L "$ASSET_FONT_DIR" ]] ||
        die "Managed font directory must not be a symlink."

    if [[ -e "$ASSET_FONT_DIR" && ! -d "$ASSET_FONT_DIR" ]]; then
        die "Managed font destination is not a directory."
    fi

    assets_collect_fonts

    [[ ! -L "$ASSET_JPEG_SOURCE" ]] ||
        die "JPEG source must not be a symlink."

    [[ ! -L "$ASSET_PNG_SOURCE" ]] ||
        die "PNG source must not be a symlink."

    [[ "$(assets_image_type "$ASSET_JPEG_SOURCE")" == image/jpeg ]] ||
        die "Invalid JPEG wallpaper source."

    [[ "$(assets_image_type "$ASSET_PNG_SOURCE")" == image/png ]] ||
        die "Invalid PNG wallpaper source."

    if (( ! DRY_RUN )); then
        [[ -n "${CURRENT_BACKUP:-}" ]] ||
            die "Asset installation requires a completed backup."

        [[ "$(cat "$CURRENT_BACKUP/type")" == installation ]] ||
            die "Asset installation requires an installation backup."

        rollback_validate "$CURRENT_BACKUP"
    fi

    log "Asset validation passed."
}

assets_fonts_identical()
{
    local font
    local destination
    local count

    [[ -d "$ASSET_FONT_DIR" ]] ||
        return 1

    count=$(find "$ASSET_FONT_DIR" \
        -mindepth 1 -maxdepth 1 -printf '.' | wc -c)

    [[ "$count" -eq "${#ASSET_FONTS[@]}" ]] ||
        return 1

    for font in "${ASSET_FONTS[@]}"; do
        destination="$ASSET_FONT_DIR/${font##*/}"

        [[ -f "$destination" && ! -L "$destination" ]] ||
            return 1

        cmp -s -- "$font" "$destination" ||
            return 1

        [[ "$(stat -c '%a' "$destination")" == 644 ]] ||
            return 1
    done

    return 0
}

assets_install_fonts()
{
    local font
    local parent
    local staging

    if assets_fonts_identical; then
        log "Managed fonts unchanged."
        return 0
    fi

    if (( DRY_RUN )); then
        printf '[DRY-RUN] Install %d fonts into %s\n' \
            "${#ASSET_FONTS[@]}" "$ASSET_FONT_DIR"

        return 0
    fi

    parent=$(dirname "$ASSET_FONT_DIR")

    mkdir -p -- "$parent"

    staging=$(mktemp -d "$parent/.fonts-XXXXXXXX")

    mkdir -m 755 "$staging/new"

    for font in "${ASSET_FONTS[@]}"; do
        if ! install -m 644 -- "$font" \
            "$staging/new/${font##*/}"; then

            rm -rf -- "$staging"

            die "Could not stage font: $font"
        fi
    done

    if [[ -e "$ASSET_FONT_DIR" ]]; then
        mv -T -- "$ASSET_FONT_DIR" "$staging/previous" ||
            die "Could not stage previous font directory."
    fi

    if ! mv -T -- "$staging/new" "$ASSET_FONT_DIR"; then
        if [[ -d "$staging/previous" ]]; then
            mv -T -- "$staging/previous" "$ASSET_FONT_DIR" ||
                die "Font recovery failed: $staging/previous"
        fi

        die "Could not install managed fonts."
    fi

    rm -rf -- "$staging"

    fc-cache -f "$ASSET_FONT_DIR" ||
        die "Font cache refresh failed."

    log "Installed ${#ASSET_FONTS[@]} repository fonts."
}

assets_install_wallpaper()
{
    local source="$1"
    local destination="$2"
    local temporary

    [[ ! -L "$destination" ]] ||
        die "Wallpaper destination is a symlink: $destination"

    if [[ -e "$destination" && ! -f "$destination" ]]; then
        die "Wallpaper destination is not a regular file."
    fi

    if [[ -f "$destination" ]] &&
       cmp -s -- "$source" "$destination"; then

        log "Wallpaper unchanged: ${destination##*/}"

        return 0
    fi

    if (( DRY_RUN )); then
        printf '[DRY-RUN] Install wallpaper: %s\n' \
            "$destination"

        return 0
    fi

    mkdir -p -- "$(dirname "$destination")"

    temporary=$(mktemp \
        "$(dirname "$destination")/.wallpaper-XXXXXXXX")

    if ! install -m 644 -- "$source" "$temporary"; then
        rm -f -- "$temporary"

        die "Could not stage wallpaper."
    fi

    if ! mv -Tf -- "$temporary" "$destination"; then
        rm -f -- "$temporary"

        die "Could not install wallpaper."
    fi

    log "Installed wallpaper: $destination"
}

assets_install_wallpapers()
{
    assets_install_wallpaper \
        "$ASSET_JPEG_SOURCE" \
        "$ASSET_WALLPAPER_DIR/dune.jpeg"

    assets_install_wallpaper \
        "$ASSET_PNG_SOURCE" \
        "$ASSET_WALLPAPER_DIR/debian_dune.png"
}

assets_generate_avatar()
{
    local destination="$1"

    # Generate a 256x256 Catppuccin Mocha user avatar.
    # Python standard library only: no external dependencies.
    python3 - "$destination" <<'PYTHON'
import math
import struct
import sys
import zlib

size = 256
background = (49, 50, 68)
foreground = (203, 166, 247)

pixels = bytearray()

for y in range(size):
    pixels.append(0)

    for x in range(size):
        head = math.hypot(x - 128, y - 86) <= 38

        body = (
            ((x - 128) / 78) ** 2
            + ((y - 206) / 68) ** 2
        ) <= 1

        color = foreground if head or body else background

        pixels.extend(color)

def chunk(kind, data):
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(
            ">I",
            zlib.crc32(kind + data) & 0xffffffff
        )
    )

header = struct.pack(
    ">IIBBBBB",
    size, size, 8, 2, 0, 0, 0
)

with open(sys.argv[1], "wb") as output:
    output.write(b"\x89PNG\r\n\x1a\n")
    output.write(chunk(b"IHDR", header))
    output.write(chunk(b"IDAT", zlib.compress(pixels, 9)))
    output.write(chunk(b"IEND", b""))
PYTHON
}

assets_install_avatar()
{
    local candidate
    local selected=""
    local staging

    if assets_image_valid "$ASSET_AVATAR"; then
        log "Preserving existing Hyprlock avatar."

        return 0
    fi

    if [[ -e "$ASSET_AVATAR" &&
          ! -f "$ASSET_AVATAR" &&
          ! -L "$ASSET_AVATAR" ]]; then

        die "Invalid avatar destination."
    fi

    for candidate in \
        "$ASSET_ACCOUNTS_DIR/$(id -un)" \
        "$HOME/.face" \
        "$HOME/.face.icon"
    do
        if assets_image_valid "$candidate"; then
            selected=$(realpath -- "$candidate")
            break
        fi
    done

    if (( DRY_RUN )); then
        if [[ -n "$selected" ]]; then
            printf '[DRY-RUN] Link avatar: %s -> %s\n' \
                "$ASSET_AVATAR" "$selected"
        else
            printf '[DRY-RUN] Generate generic avatar: %s\n' \
                "$ASSET_AVATAR"
        fi

        return 0
    fi

    mkdir -p -- "$(dirname "$ASSET_AVATAR")"

    staging=$(mktemp -d \
        "$(dirname "$ASSET_AVATAR")/.avatar-XXXXXXXX")

    if [[ -n "$selected" ]]; then
        ln -s -- "$selected" "$staging/avatar" ||
            die "Could not stage personal avatar."
    else
        assets_generate_avatar "$staging/avatar" ||
            die "Could not generate fallback avatar."

        chmod 644 "$staging/avatar"
    fi

    assets_image_valid "$staging/avatar" ||
        die "Staged avatar is invalid."

    mv -Tf -- "$staging/avatar" "$ASSET_AVATAR" ||
        die "Could not install avatar."

    rmdir -- "$staging"

    log "Hyprlock avatar installed."
}

assets_install()
{
    assets_validate

    assets_install_fonts
    assets_install_wallpapers
    assets_install_avatar

    log "Desktop asset installation completed."
}
