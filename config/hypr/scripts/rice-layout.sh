#!/usr/bin/env bash
# Bố cục rice: 6 cửa sổ kitty nổi trên workspace 1.
#   - Chạy tay trong kitty:  link
#   - Tự chạy khi đăng nhập:  rice-layout.sh --boot
#
#   ┌───────────────┬──────────┬──────────┐
#   │ fastfetch     │ cmatrix  │ pipes.sh │
#   ├───────────────┼──────────┼──────────┤
#   │ btop          │ cava     │ lavat    │
#   └───────────────┴──────────┴──────────┘
#
# Vị trí/kích thước tính theo pixel logic của màn hình 1920x1080
# (eDP-1 3840x2160 @ scale 2).

set -u

# (Bo sleep 5 o --boot: vong cho san sang o duoi da retry qua hyprctl version)

# Chờ hyprctl sẵn sàng
for _ in $(seq 1 50); do
    hyprctl version >/dev/null 2>&1 && break
    sleep 0.2
done

# Gửi dispatcher Lua (Hyprland 0.57 chỉ nhận dạng Lua)
dsp() { hyprctl dispatch "$1" >/dev/null 2>&1 || true; }

# --- Cửa sổ đang chạy lệnh này -------------------------------------------
# Nếu nó là một ô rice thì giữ lại, không đóng/mở trùng.
active_json="$(hyprctl activewindow -j 2>/dev/null || true)"
keep_class="$(printf '%s' "$active_json" | jq -r '.class // empty' 2>/dev/null || true)"
keep_addr="$(printf '%s' "$active_json" | jq -r '.address // empty' 2>/dev/null || true)"
case "$keep_class" in
    rice-*) ;;
    *) keep_class=""; keep_addr="" ;;
esac

# --- Đóng các ô rice cũ (trừ ô đang dùng) -------------------------------
hyprctl clients -j 2>/dev/null \
    | jq -r --arg keep "$keep_addr" \
        '.[] | select((.class | startswith("rice-")) and .address != $keep) | .address' \
    | while read -r addr; do
        [ -n "$addr" ] && dsp "hl.dsp.window.close({ window = \"address:$addr\" })"
    done
sleep 0.6

# --- Luôn làm việc trên workspace 1 -------------------------------------
dsp 'hl.dsp.focus({ workspace = 1 })'
sleep 0.3

# --- Danh sách ô: class | lệnh chạy | x y w h ---------------------------
PANE_CLASS=(rice-ff     rice-btop rice-matrix rice-cava rice-pipes  rice-lavat)
PANE_CMD=(  "fish" "btop" "cmatrix" "cava" "pipes.sh -f 30" "lavat -c blue -R 2 -s 2")
PANE_GEOM=( "9 9 947 527" "9 544 947 527" "964 9 486 527" "964 544 486 527" "1458 9 453 527" "1458 544 453 527")

exists() {
    hyprctl clients -j 2>/dev/null | jq -e --arg c "$1" 'any(.[]; .class == $c)' >/dev/null 2>&1
}

wait_for() {
    for _ in $(seq 1 60); do
        exists "$1" && return 0
        sleep 0.1
    done
    return 1
}

apply_geom() {
    local cls="$1" x="$2" y="$3" w="$4" h="$5"
    exists "$cls" || return 0
    dsp "hl.dsp.window.float({ window = \"class:^$cls\$\", action = \"enable\" })"
    dsp "hl.dsp.window.move({ x = $x, y = $y, window = \"class:^$cls\$\" })"
    dsp "hl.dsp.window.resize({ x = $w, y = $h, window = \"class:^$cls\$\" })"
}

# --- Mở từng ô ----------------------------------------------------------
for i in "${!PANE_CLASS[@]}"; do
    cls="${PANE_CLASS[$i]}"
    cmd="${PANE_CMD[$i]}"

    # Ô đang dùng để gõ lệnh thì giữ nguyên
    if [ -n "$keep_class" ] && [ "$cls" = "$keep_class" ]; then
        apply_geom "$cls" ${PANE_GEOM[$i]}
        continue
    fi

    dsp "hl.dsp.exec_cmd(\"kitty --class $cls -e $cmd\")"
    wait_for "$cls" || true
    apply_geom "$cls" ${PANE_GEOM[$i]}
    sleep 0.15
done

# --- Căn lại lần cuối sau khi tất cả đã map xong ------------------------
sleep 0.6
for i in "${!PANE_CLASS[@]}"; do
    apply_geom "${PANE_CLASS[$i]}" ${PANE_GEOM[$i]}
done

# Đưa focus về workspace 1 và ô fastfetch để có sẵn prompt
sleep 0.4
dsp 'hl.dsp.focus({ workspace = 1 })'
dsp 'hl.dsp.focus({ window = "class:^rice-ff$" })'
sleep 0.2
dsp 'hl.dsp.focus({ window = "class:^rice-ff$" })'
