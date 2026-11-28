#!/bin/bash
# Chuyển nhanh bộ gõ Anh <-> Việt (fcitx5).
# Bind ở tầng Hyprland nên vẫn bấm được khi game fullscreen đang giữ bàn phím,
# hoặc khi cửa sổ game không nhận phím tắt của fcitx5.
set -u

command -v fcitx5-remote >/dev/null 2>&1 || exit 0
fcitx5-remote --check >/dev/null 2>&1 || exit 0

cur=$(fcitx5-remote -n 2>/dev/null)
if [ "$cur" = "bamboo" ]; then
  fcitx5-remote -s keyboard-us
else
  fcitx5-remote -o
  fcitx5-remote -s bamboo
fi
