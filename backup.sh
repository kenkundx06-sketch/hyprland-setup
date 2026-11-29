#!/usr/bin/env bash
# Chụp lại toàn bộ setup Hyprland đang chạy vào repo này.
#
#   ./backup.sh          # chỉ copy config vào repo
#   ./backup.sh --push   # copy + commit + push lên GitHub
#
# Chạy lại bất cứ lúc nào sau khi chỉnh config.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_DIR="${HOME}"
PUSH=0
[[ "${1:-}" == "--push" ]] && PUSH=1

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
skip() { printf '\033[1;33m  - bỏ qua:\033[0m %s\n' "$*"; }

copy_dir() {
    local src="$1" dst="$2"
    shift 2
    if [[ ! -d "$src" ]]; then
        skip "$src (không tồn tại)"
        return 0
    fi
    mkdir -p "$dst"
    rsync -a --delete "$@" "$src/" "$dst/"
}

# ---------------------------------------------------------------------------
# 1. ~/.config — các thư mục thuộc setup giao diện
# ---------------------------------------------------------------------------
say "Backup ~/.config"

CONFIG_DIRS=(
    hypr
    illogical-impulse
    kitty
    fish
    fcitx5
    Kvantum
    gtk-3.0
    gtk-4.0
    xsettingsd
    fontconfig
    matugen
    btop
    cava
    fastfetch
    foot
    fuzzel
    mpv
    nwg-look
    wlogout
    Thunar
    tide-island
    kde-material-you-colors
    macbar
    macdock
    maclock
    macwidgets
    macshell
    hypr-macshell
    autostart
    systemd
)

for d in "${CONFIG_DIRS[@]}"; do
    copy_dir "$HOME_DIR/.config/$d" "$REPO_DIR/config/$d"
done

# Quickshell end4-pC: bỏ .git (repo upstream) và screenshots cho nhẹ
copy_dir "$HOME_DIR/.config/quickshell/end4-pC" "$REPO_DIR/config/quickshell/end4-pC" \
    --exclude '.git/' --exclude 'screenshots/'

CONFIG_FILES=(
    kdeglobals
    mimeapps.list
    darklyrc
    dolphinrc
    konsolerc
    pavucontrol.ini
    xsettingsd
    user-dirs.dirs
    starship.toml
    brave-flags.conf
    chrome-flags.conf
    code-flags.conf
    thorium-flags.conf
    kiorc
    trashrc
)

mkdir -p "$REPO_DIR/config"
for f in "${CONFIG_FILES[@]}"; do
    if [[ -f "$HOME_DIR/.config/$f" ]]; then
        cp -p "$HOME_DIR/.config/$f" "$REPO_DIR/config/$f"
    else
        skip "$HOME_DIR/.config/$f"
    fi
done

# ---------------------------------------------------------------------------
# 2. Script trong ~/.local/bin (chỉ file text, bỏ binary/symlink)
# ---------------------------------------------------------------------------
say "Backup ~/.local/bin (script text)"

mkdir -p "$REPO_DIR/local/bin"
rsync -a --delete --no-links --max-size=2m \
    --exclude 'agy*' --exclude 'yt-dlp' --exclude '*.bak*' \
    "$HOME_DIR/.local/bin/" "$REPO_DIR/local/bin/"

# ---------------------------------------------------------------------------
# 3. Plugin Hyprland (source, không kèm .so)
# ---------------------------------------------------------------------------
say "Backup plugin hypr-kinetic-scroll (source)"

if [[ -d "$HOME_DIR/.local/share/hypr-plugins/hypr-kinetic-scroll" ]]; then
    copy_dir "$HOME_DIR/.local/share/hypr-plugins/hypr-kinetic-scroll" \
        "$REPO_DIR/local/share/hypr-plugins/hypr-kinetic-scroll" \
        --exclude '.git/' --exclude '*.so' --exclude '*.o'
else
    skip "plugin hypr-kinetic-scroll"
fi

# ---------------------------------------------------------------------------
# 3b. Desktop entries tuỳ chỉnh (~/.local/share/applications)
# ---------------------------------------------------------------------------
say "Backup desktop entries"

copy_dir "$HOME_DIR/.local/share/applications" "$REPO_DIR/local/share/applications" \
    --exclude 'intent.cache' --exclude 'mimeinfo.cache'

# ---------------------------------------------------------------------------
# 4. Wallpaper tĩnh (bỏ video live cho nhẹ repo)
# ---------------------------------------------------------------------------
say "Backup wallpaper tĩnh"

if [[ -d "$HOME_DIR/Pictures/Wallpapers" ]]; then
    copy_dir "$HOME_DIR/Pictures/Wallpapers" "$REPO_DIR/wallpapers" \
        --exclude 'live/'
else
    skip "Pictures/Wallpapers"
fi

# ---------------------------------------------------------------------------
# 5. Danh sách package + phiên bản Hyprland
# ---------------------------------------------------------------------------
say "Lưu danh sách package"

mkdir -p "$REPO_DIR/packages" "$REPO_DIR/system"
if command -v pacman >/dev/null 2>&1; then
    pacman -Qqe >"$REPO_DIR/packages/pacman-explicit.txt"
    pacman -Qqm >"$REPO_DIR/packages/pacman-foreign.txt" || true
    pacman -Q >"$REPO_DIR/packages/pacman-all.txt"
fi
if command -v flatpak >/dev/null 2>&1; then
    flatpak list --app --columns=application >"$REPO_DIR/packages/flatpak.txt" || true
fi
if command -v hyprctl >/dev/null 2>&1; then
    hyprctl version >"$REPO_DIR/system/hyprland-version.txt" 2>/dev/null || true
fi
uname -a >"$REPO_DIR/system/uname.txt"

# ---------------------------------------------------------------------------
# 6. Commit & push (tùy chọn)
# ---------------------------------------------------------------------------
if [[ "$PUSH" == "1" ]]; then
    say "Commit & push"
    cd "$REPO_DIR"
    git add -A
    if git diff --cached --quiet; then
        echo "  Không có thay đổi nào để commit."
    else
        git commit -m "backup: $(date '+%Y-%m-%d %H:%M:%S')"
        git push
    fi
fi

say "Xong. Repo: $REPO_DIR"
if [[ "$PUSH" == "0" ]]; then
    echo "  Kiểm tra:  cd $REPO_DIR && git status"
    echo "  Đẩy lên:   ./backup.sh --push"
fi
