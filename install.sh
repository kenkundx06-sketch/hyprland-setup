#!/usr/bin/env bash
# Khôi phục setup từ repo này lên máy mới.
#
#   ./install.sh          # xem trước (dry-run)
#   ./install.sh --apply  # ghi thật vào $HOME
#
# Trước khi chạy: cài package theo hướng dẫn in ra ở cuối.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_DIR="${HOME}"
APPLY=0
[[ "${1:-}" == "--apply" ]] && APPLY=1

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

RSYNC_OPTS=(-a --info=progress2)
[[ "$APPLY" == "1" ]] || RSYNC_OPTS+=(--dry-run)

STAMP="$(date +%Y%m%d-%H%M%S)"
CONFIG_BACKUP="$HOME_DIR/.config-backup-$STAMP"

if [[ "$APPLY" == "1" ]]; then
    mkdir -p "$CONFIG_BACKUP"
    say "Config cũ (nếu có) được sao lưu vào: $CONFIG_BACKUP"
fi

restore_dir() {
    local src="$1" dst="$2"
    [[ -d "$src" ]] || return 0
    mkdir -p "$dst"
    if [[ "$APPLY" == "1" && -d "$dst" ]]; then
        rsync -a "$dst/" "$CONFIG_BACKUP/$(basename "$dst")/" 2>/dev/null || true
    fi
    rsync "${RSYNC_OPTS[@]}" "$src/" "$dst/"
}

# ---------------------------------------------------------------------------
say "Khôi phục ~/.config"
for d in "$REPO_DIR"/config/*/; do
    name="$(basename "$d")"
    [[ "$name" == "quickshell" ]] && continue
    restore_dir "$d" "$HOME_DIR/.config/$name"
done
restore_dir "$REPO_DIR/config/quickshell/end4-pC" "$HOME_DIR/.config/quickshell/end4-pC"

say "Khôi phục file lẻ trong ~/.config"
for f in "$REPO_DIR"/config/*; do
    [[ -f "$f" ]] || continue
    if [[ "$APPLY" == "1" ]]; then
        cp -pv "$f" "$HOME_DIR/.config/"
    else
        echo "  (dry-run) cp $f -> $HOME_DIR/.config/"
    fi
done

# ---------------------------------------------------------------------------
say "Khôi phục script ~/.local/bin"
if [[ -d "$REPO_DIR/local/bin" ]]; then
    mkdir -p "$HOME_DIR/.local/bin"
    rsync "${RSYNC_OPTS[@]}" "$REPO_DIR/local/bin/" "$HOME_DIR/.local/bin/"
    [[ "$APPLY" == "1" ]] && chmod +x "$HOME_DIR"/.local/bin/* 2>/dev/null || true
fi

say "Khôi phục desktop entries"
if [[ -d "$REPO_DIR/local/share/applications" ]]; then
    mkdir -p "$HOME_DIR/.local/share/applications"
    rsync "${RSYNC_OPTS[@]}" "$REPO_DIR/local/share/applications/" "$HOME_DIR/.local/share/applications/"
    if [[ "$APPLY" == "1" ]]; then
        update-desktop-database "$HOME_DIR/.local/share/applications" 2>/dev/null || true
    fi
fi

say "Khôi phục source plugin hypr-kinetic-scroll"
if [[ -d "$REPO_DIR/local/share/hypr-plugins/hypr-kinetic-scroll" ]]; then
    restore_dir "$REPO_DIR/local/share/hypr-plugins/hypr-kinetic-scroll" \
        "$HOME_DIR/.local/share/hypr-plugins/hypr-kinetic-scroll"
fi

say "Khôi phục wallpaper"
if [[ -d "$REPO_DIR/wallpapers" ]]; then
    mkdir -p "$HOME_DIR/Pictures/Wallpapers"
    rsync "${RSYNC_OPTS[@]}" "$REPO_DIR/wallpapers/" "$HOME_DIR/Pictures/Wallpapers/"
fi

# ---------------------------------------------------------------------------
say "Package cần cài"
if [[ -f "$REPO_DIR/packages/pacman-explicit.txt" ]]; then
    official=/tmp/hyprland-setup-official.txt
    if [[ -f "$REPO_DIR/packages/pacman-foreign.txt" ]]; then
        comm -23 \
            <(sort -u "$REPO_DIR/packages/pacman-explicit.txt") \
            <(sort -u "$REPO_DIR/packages/pacman-foreign.txt") >"$official"
    else
        cp "$REPO_DIR/packages/pacman-explicit.txt" "$official"
    fi
    echo
    echo "  # Package chính thức:"
    echo "  sudo pacman -S --needed - < $official"
    if [[ -s "$REPO_DIR/packages/pacman-foreign.txt" ]]; then
        echo
        echo "  # Package AUR (cần yay/paru):"
        echo "  yay -S --needed - < $REPO_DIR/packages/pacman-foreign.txt"
    fi
fi

if [[ "$APPLY" == "0" ]]; then
    echo
    say "Đây là dry-run. Chạy lại với --apply để ghi thật."
fi
