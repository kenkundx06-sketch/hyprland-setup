#!/usr/bin/env bash
# Tăng/giảm kích thước cửa sổ đang focus.
#   resize-window.sh up   [step]   -> to hơn
#   resize-window.sh down [step]   -> nhỏ hơn
#
# - Cửa sổ floating: resize đều 2 chiều quanh tâm (bước mặc định 60px).
# - Cửa sổ tile: chỉnh splitratio của cặp đang chia, có tự nhận biết
#   cửa sổ đang focus là con thứ nhất hay thứ hai trong split.
set -u

dir="${1:-}"
step="${2:-60}"

case "$dir" in
    up)   sign=1  ;;
    down) sign=-1 ;;
    *) echo "usage: $0 up|down [step]" >&2; exit 2 ;;
esac

win="$(hyprctl activewindow -j 2>/dev/null)" || exit 0
addr="$(jq -r '.address // empty' <<<"$win")"
[ -n "$addr" ] || exit 0

if [ "$(jq -r '.floating // false' <<<"$win")" = "true" ]; then
    d=$((sign * step))
    hyprctl dispatch \
        "hl.dsp.window.resize({ x = $d, y = $d, relative = true, window = \"address:$addr\" })" \
        >/dev/null 2>&1
    exit 0
fi

# --- Cửa sổ tile ---
read -r ax ay wid < <(jq -r '"\(.at[0]) \(.at[1]) \(.workspace.id)"' <<<"$win")

# Xác định cửa sổ focus có phải "con thứ hai" (dưới/phải) của split không.
# Nếu đúng thì phải đảo dấu splitratio mới làm nó to ra.
is_second=false
while IFS=$'\t' read -r sx sy; do
    if [ "$sx" -eq "$ax" ] && [ "$sy" -lt "$ay" ]; then
        is_second=true   # có cửa sổ phía trên -> mình là con dưới
    elif [ "$sy" -eq "$ay" ] && [ "$sx" -lt "$ax" ]; then
        is_second=true   # có cửa sổ bên trái -> mình là con phải
    fi
done < <(hyprctl clients -j 2>/dev/null | jq -r --arg a "$addr" --argjson w "$wid" \
    '.[] | select(.address != $a and (.floating|not) and .workspace.id == $w)
         | "\(.at[0])\t\(.at[1])"')

mult=1
[ "$is_second" = "true" ] && mult=-1

delta=$(awk -v s="$sign" -v m="$mult" 'BEGIN{printf "%.3f", s*m*0.05}')
hyprctl dispatch "hl.dsp.layout(\"splitratio $delta\")" >/dev/null 2>&1
