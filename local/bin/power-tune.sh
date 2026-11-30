#!/usr/bin/env bash
# power-tune.sh — tinh chỉnh tiết kiệm pin cần quyền root.
#
#   sudo power-tune.sh            # xem hiện trạng + áp dụng
#   sudo power-tune.sh --revert   # gỡ toàn bộ thay đổi
#
# Chỉ đụng các tham số an toàn, hoàn nguyên được. Không sửa kernel cmdline,
# không đổi display manager, không tắt card đồ hoạ.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Cần root: sudo $0"; exit 1; }

SYSCTL=/etc/sysctl.d/99-power-tune.conf
MODPROBE=/etc/modprobe.d/99-power-tune.conf
UDEV=/etc/udev/rules.d/80-nvidia-pm.rules
UNIT=/etc/systemd/system/power-tune.service
APPLY=/usr/local/bin/power-tune-apply
BACKUP=/root/power-tune-backup

say() { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }

if [ "${1:-}" = "--revert" ]; then
    say "Gỡ cấu hình"
    rm -f "$SYSCTL" "$MODPROBE" "$UDEV" "$UNIT" "$APPLY"
    systemctl daemon-reload
    systemctl disable --now power-tune.service 2>/dev/null || true
    sysctl -w kernel.nmi_watchdog=1 >/dev/null 2>&1 || true
    sysctl -w vm.dirty_writeback_centisecs=500 >/dev/null 2>&1 || true
    sysctl -w vm.dirty_expire_centisecs=3000 >/dev/null 2>&1 || true
    echo "Đã gỡ. Khôi phục mặc định sẽ hoàn tất sau lần đăng nhập/khởi động tới."
    exit 0
fi

say "Hiện trạng"
printf 'pcie_aspm policy : %s\n' "$(cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null || echo '?')"
printf 'workqueue power  : %s\n' "$(cat /sys/module/workqueue/parameters/power_efficient 2>/dev/null || echo '?')"
printf 'audio power_save : %s\n' "$(cat /sys/module/snd_hda_intel/parameters/power_save 2>/dev/null || echo '?')"
printf 'nmi_watchdog     : %s\n' "$(cat /proc/sys/kernel/nmi_watchdog 2>/dev/null || echo '?')"
printf 'dirty writeback  : %s centisec\n' "$(cat /proc/sys/vm/dirty_writeback_centisecs 2>/dev/null || echo '?')"
printf 'dGPU control     : %s (%s)\n' \
    "$(cat /sys/bus/pci/devices/0000:01:00.0/power/control 2>/dev/null || echo '?')" \
    "$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status 2>/dev/null || echo '?')"
echo "--- PSR / FBC (i915) ---"
dmesg 2>/dev/null | grep -iE "psr|fbc|panel replay|self refresh" | tail -6 || echo "(không có dòng nào)"
echo "--- ai đang giữ GPU rời ---"
for f in /dev/nvidia0 /dev/dri/card1; do
    if [ -e "$f" ]; then
        echo "$f:"
        fuser "$f" 2>/dev/null | sed 's/^/  /' || true
    fi
done

say "Sao lưu cấu hình cũ -> $BACKUP"
mkdir -p "$BACKUP"
for f in "$SYSCTL" "$MODPROBE" "$UDEV" "$UNIT" "$APPLY"; do
    if [ -e "$f" ]; then cp -a "$f" "$BACKUP/$(basename "$f")"; fi
done
echo "ok"

say "Ghi cấu hình"

cat > "$APPLY" <<'EOF'
#!/bin/sh
# Áp tham số tiết kiệm pin lúc khởi động (do power-tune.service gọi).
# Một số máy/BIOS khoá sẵn ASPM hoặc workqueue ở chế độ chỉ đọc ->
# bỏ qua lặng lẽ thay vì ghi lỗi vào journal mỗi lần khởi động.
{ echo powersave > /sys/module/pcie_aspm/parameters/policy; } 2>/dev/null || true
{ echo Y > /sys/module/workqueue/parameters/power_efficient; } 2>/dev/null || true
{ echo 1 > /sys/module/snd_hda_intel/parameters/power_save; } 2>/dev/null || true
exit 0
EOF
chmod 755 "$APPLY"

cat > "$SYSCTL" <<'EOF'
# Tiết kiệm pin: tắt NMI watchdog, giãn nhịp ghi đĩa.
kernel.nmi_watchdog = 0
vm.dirty_writeback_centisecs = 6000
vm.dirty_expire_centisecs = 12000
EOF

cat > "$MODPROBE" <<'EOF'
# Âm thanh: cho codec ngủ sau 1 giây không dùng.
options snd_hda_intel power_save=1 power_save_controller=Y
EOF

cat > "$UDEV" <<'EOF'
# Giữ GPU rời bật (cần cho HDMI). Chỉ cho audio HDMI của GPU tự ngủ.
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x040300", TEST=="power/control", ATTR{power/control}="auto"
EOF

cat > "$UNIT" <<'EOF'
[Unit]
Description=Power tuning (ASPM, workqueue, audio)
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/power-tune-apply
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

say "Áp dụng ngay"
sysctl -p "$SYSCTL"
"$APPLY"
echo auto > /sys/bus/pci/devices/0000:01:00.1/power/control 2>/dev/null || true

systemctl daemon-reload
systemctl enable --now power-tune.service >/dev/null
udevadm control --reload-rules

say "Kết quả"
printf 'pcie_aspm policy : %s\n' "$(cat /sys/module/pcie_aspm/parameters/policy)"
printf 'workqueue power  : %s\n' "$(cat /sys/module/workqueue/parameters/power_efficient)"
printf 'audio power_save : %s\n' "$(cat /sys/module/snd_hda_intel/parameters/power_save)"
printf 'nmi_watchdog     : %s\n' "$(cat /proc/sys/kernel/nmi_watchdog)"
printf 'dGPU control     : %s (%s)\n' \
    "$(cat /sys/bus/pci/devices/0000:01:00.0/power/control)" \
    "$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status)"
echo
echo "Hoàn nguyên: sudo $0 --revert"
