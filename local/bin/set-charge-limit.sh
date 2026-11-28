#!/usr/bin/env bash
# Giới hạn sạc pin (mặc định: sạc lại từ 90%, dừng ở 95%).
#
# Duy trì sau reboot / cắm-rút sạc / resume bằng:
#   - udev rule  : ghi lại ngưỡng mỗi khi kernel báo pin thay đổi
#   - systemd    : áp dụng lúc boot và sau khi máy thức dậy
#
# Dùng:
#   sudo set-charge-limit.sh [95] [90]   # cài rule + service + áp dụng ngay
#   sudo set-charge-limit.sh --apply     # chỉ áp dụng (systemd gọi)
set -euo pipefail

END=95
START=90
RULE=/etc/udev/rules.d/99-battery-charge-limit.rules
UNIT=/etc/systemd/system/battery-charge-limit.service

APPLY_ONLY=0
if [ "${1:-}" = "--apply" ]; then
    APPLY_ONLY=1
    shift
fi
END="${1:-95}"
START="${2:-90}"

die() { echo "$*" >&2; exit 1; }

valid_pct() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 5 ] && [ "$1" -le 100 ]; }
if ! valid_pct "$END" || ! valid_pct "$START" || [ "$START" -ge "$END" ]; then
    die "Ngưỡng không hợp lệ: cần 5 <= start < end <= 100."
fi

[ "$EUID" -eq 0 ] || die "Cần quyền root: sudo $0 ${END} ${START}"

set_threshold() { # file value
    [ -e "$1" ] || return 0
    if ! echo "$2" > "$1" 2>/dev/null; then
        die "Không ghi được $1 = $2"
    fi
}

apply() {
    local bat found=0
    for bat in /sys/class/power_supply/BAT*; do
        [ -e "$bat/charge_control_end_threshold" ] || continue
        found=1
        set_threshold "$bat/charge_control_start_threshold" "$START"
        set_threshold "$bat/charge_control_end_threshold" "$END"
        printf '%s: sạc lại ở %s%%, dừng ở %s%%\n' "$(basename "$bat")" \
            "$(cat "$bat/charge_control_start_threshold" 2>/dev/null || echo '?')" \
            "$(cat "$bat/charge_control_end_threshold")"
    done
    [ "$found" -eq 1 ] || die "Không thấy pin nào hỗ trợ charge_control_*"
}

if [ "$APPLY_ONLY" -eq 0 ]; then
    # 1) udev rule: PHẢI là phép gán (ATTR{...}="95"), không phải so sánh.
    #    Điều kiện != để không ghi lặp vô hạn (ghi sysfs làm kernel phát uevent).
    cat > "$RULE" <<EOF
# Giữ pin trong khoảng ${START}-${END}% (do set-charge-limit.sh tạo)
# Áp dụng lại khi boot, cắm/rút sạc, resume.
ACTION=="add|change", SUBSYSTEM=="power_supply", KERNEL=="BAT*", ATTR{charge_control_start_threshold}!="${START}", ATTR{charge_control_start_threshold}="${START}"
ACTION=="add|change", SUBSYSTEM=="power_supply", KERNEL=="BAT*", ATTR{charge_control_end_threshold}!="${END}", ATTR{charge_control_end_threshold}="${END}"
EOF

    # 2) systemd unit: chắc chắn có tác dụng cả khi udev không phát sự kiện
    cat > "$UNIT" <<EOF
[Unit]
Description=Giới hạn sạc pin ${START}-${END}%
ConditionPathExists=/sys/class/power_supply/BAT0/charge_control_end_threshold
After=suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target

[Service]
Type=oneshot
ExecStart=/home/link/.local/bin/set-charge-limit.sh --apply ${END} ${START}
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
EOF

    udevadm control --reload-rules
    udevadm trigger --subsystem-match=power_supply --action=change
    systemctl daemon-reload
    systemctl enable battery-charge-limit.service >/dev/null
    echo "Đã lưu: $RULE"
    echo "Đã lưu: $UNIT (battery-charge-limit.service)"
fi

apply
