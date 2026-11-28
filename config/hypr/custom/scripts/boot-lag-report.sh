#!/bin/bash
# Tóm tắt dữ liệu boot-lag-profiler.sh
# Dùng: boot-lag-report.sh [thư-mục]   (mặc định: lần đo mới nhất)
set -u
D="${1:-$(ls -dt "$HOME/.local/state/boot-lag"/*/ 2>/dev/null | head -1)}"
[ -n "${D:-}" ] && [ -f "$D/probe.log" ] || { echo "Chưa có dữ liệu đo trong ~/.local/state/boot-lag/"; exit 1; }

echo "=== BÁO CÁO GIẬT UI SAU BOOT ==="
echo "Dữ liệu: $D"
grep -m1 '^# boot-lag' "$D/probe.log" | sed 's/^# /  /'
echo

echo "--- Độ trễ phản hồi của compositor (hyprctl monitors) ---"
awk -F'\t' '!/^#/ { v[++n]=$2; s+=$2 }
END {
  if (!n) { print "  không có mẫu"; exit }
  asort(v)
  printf "  mẫu=%d  trung bình=%.1fms  p50=%dms  p90=%dms  p99=%dms  max=%dms\n", n, s/n, v[int(n*0.5)+0], v[int(n*0.9)+0], v[int(n*0.99)+0], v[n]
  c=0; for (i=1;i<=n;i++) if (v[i]>=40) c++
  printf "  số mẫu >=40ms: %d (%.1f%%)\n", c, c*100/n
}' "$D/probe.log"

echo
echo "--- 15 mẫu tệ nhất (giật nhiều nhất) ---"
( head -2 "$D/probe.log" | tail -1; grep -v '^#' "$D/probe.log" ) |
awk -F'\t' 'NR==1{next} {print}' | sort -t$'\t' -k2,2nr | head -15 |
awk -F'\t' '{
  cmd="date -d @"$1" +%H:%M:%S"; cmd | getline t; close(cmd)
  printf "  %s  compositor=%sms  io_full=%s%%  cpu=%s%%  load=%s  gt=%sMHz  cpu0=%sMHz\n", t, $2, $5, $9, $7, $10, $11
}'

echo
echo "--- Tải tổng hợp cao nhất ---"
awk -F'\t' '!/^#/ {
  if ($5+0 > iof) iof=$5+0
  if ($3+0 > pc) pc=$3+0
  if ($7+0 > l1) l1=$7+0
  if ($9+0 > cb) cb=$9+0
  if ($12+0 > np) np=$12+0
  if ($10 != "-" && (gmin=="" || $10+0 < gmin)) gmin=$10+0
  if ($10 != "-" && $10+0 > gmax) gmax=$10+0
  if ($11 != "-" && (cmin=="" || $11+0 < cmin)) cmin=$11+0
  if ($11 != "-" && $11+0 > cmax) cmax=$11+0
} END {
  printf "  PSI io full cao nhất=%s%%  PSI cpu cao nhất=%s%%  cpu busy cao nhất=%s%%\n", iof, pc, cb
  printf "  load1 cao nhất=%s  số tiến trình cao nhất=%s\n", l1, np
  printf "  iGPU: %s-%s MHz   CPU0: %s-%s MHz\n", (gmin==""?"?":gmin), (gmax==""?"?":gmax), (cmin==""?"?":cmin), (cmax==""?"?":cmax)
}' "$D/probe.log"

echo
echo "--- Tiến trình ngốn CPU nhất (đỉnh) ---"
awk -F'\t' '{ if ($2+0 > m[$3]) m[$3]=$2+0 } END { for (k in m) printf "%s\t%s\n", m[k], k }' "$D/cpu.log" 2>/dev/null |
sort -t$'\t' -k1,1nr | head -12 | awk -F'\t' '{printf "  %6.1f%%  %s\n", $1, $2}'

echo
echo "--- Tiến trình đọc/ghi đĩa nhiều nhất (tổng trong 3 phút) ---"
awk -F'\t' '{ s[$3]+=$2 } END { for (k in s) printf "%s\t%s\n", s[k], k }' "$D/io.log" 2>/dev/null |
sort -t$'\t' -k1,1nr | head -10 | awk -F'\t' '{printf "  %8.1f MB  %s\n", $1/1048576, $2}'

echo
echo "Xong."
