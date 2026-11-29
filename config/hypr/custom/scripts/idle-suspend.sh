#!/usr/bin/env bash
# idle-suspend.sh — hypridle gọi sau 20 phút không thao tác.
# Chỉ ngủ khi đang chạy pin; cắm sạc thì để listener 3 giờ xử lý.
set -u

for a in /sys/class/power_supply/A{C,DP}*; do
    [ -r "$a/online" ] || continue
    [ "$(cat "$a/online" 2>/dev/null)" = "1" ] && exit 0
done

# Đang có tiến trình giữ máy thức (game, video, cuộc gọi...) thì thôi.
if command -v systemd-inhibit >/dev/null && \
   systemd-inhibit --list --no-legend 2>/dev/null | grep -qE '^[[:space:]]*idle'; then
    exit 0
fi

exec systemctl suspend
