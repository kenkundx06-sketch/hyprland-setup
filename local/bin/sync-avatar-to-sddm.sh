#!/usr/bin/env bash
# Dong bo avatar cua rice end4-pC (Config.options.profile.avatarPicture)
# sang man hinh dang nhap SDDM (theme "silent").
#
# SDDM 0.21 tim avatar cua user theo thu tu:
#   1. /usr/share/sddm/faces/<user>.face.icon   -> can root
#   2. $HOME/.face.icon                          -> KHONG doc duoc vi $HOME la 700
#   3. /var/lib/AccountsService/icons/<user>     -> dung cai nay
# Ghi qua AccountsService (D-Bus SetIconFile) => KHONG can sudo:
# polkit cho phep user dang dang nhap tu doi avatar cua chinh minh.
#
# Dung tay:  sync-avatar-to-sddm.sh              (lay avatar dang chon trong rice)
#            sync-avatar-to-sddm.sh /path/img    (ep 1 file bat ky, de test)

set -uo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/sddm-avatar-sync"
STAMP="$CACHE_DIR/source"
TMP_PNG="$CACHE_DIR/avatar.png"
LOG="$CACHE_DIR/sync.log"

mkdir -p "$CACHE_DIR"

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG"; }

src=""
if [[ $# -ge 1 && -f "$1" ]]; then
    src="$1"
elif [[ -r "$CONFIG" ]]; then
    src=$(jq -r '.profile.avatarPicture // empty' "$CONFIG" 2>/dev/null)
    if [[ -z "$src" || ! -f "$src" ]]; then
        # avatarPicture trong/khong ton tai -> lay anh moi nhat trong avatarPath
        dir=$(jq -r '.profile.avatarPath // empty' "$CONFIG" 2>/dev/null)
        if [[ -n "$dir" && -d "$dir" ]]; then
            src=$(find "$dir" -maxdepth 1 -type f \
                    \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
                       -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \) \
                    -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)
        fi
    fi
fi

if [[ -z "$src" || ! -f "$src" ]]; then
    log "khong tim thay avatar nguon (config: $CONFIG)"
    exit 0
fi

sig=$(sha256sum "$src" | cut -d' ' -f1)
if [[ -f "$STAMP" ]] && [[ "$(cat "$STAMP" 2>/dev/null)" == "$sig" ]] \
        && [[ -s "/var/lib/AccountsService/icons/$USER" ]]; then
    exit 0 # avatar khong doi, khong lam gi
fi

# Cat vuong giua anh + resize 512x512 (man hinh login hien ~120px @2x)
if ! magick "$src" -auto-orient -background none -gravity center \
        -resize 512x512^ -extent 512x512 -strip "PNG32:$TMP_PNG" 2>>"$LOG"; then
    log "magick loi voi $src"
    exit 1
fi

# accounts-daemon se copy file nay vao /var/lib/AccountsService/icons/$USER
if busctl call org.freedesktop.Accounts "/org/freedesktop/Accounts/User$(id -u)" \
        org.freedesktop.Accounts.User SetIconFile s "$TMP_PNG" >>"$LOG" 2>&1; then
    printf '%s\n' "$sig" >"$STAMP"
    log "da dong bo: $src"
else
    log "SetIconFile that bai (polkit tu choi?) - avatar nguon: $src"
    exit 1
fi
