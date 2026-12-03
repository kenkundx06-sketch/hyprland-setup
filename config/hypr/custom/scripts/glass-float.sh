#!/usr/bin/env bash
# glass-float.sh — biến cửa sổ thành "glass float": nổi, bo góc, mờ xuyên thấu
# giống các panel kính của end-4.
#
# Cách dùng:
#   glass-float.sh toggle   # bật/tắt cho cửa sổ đang focus   (SUPER + ALT + G)
#   glass-float.sh on       # bật cho cửa sổ đang focus
#   glass-float.sh off      # tắt, đưa cửa sổ về dạng tile
#   glass-float.sh all      # bật cho mọi cửa sổ trên workspace hiện tại
#   glass-float.sh reset    # tắt cho mọi cửa sổ đã bật bằng script này
#   glass-float.sh status   # xem danh sách cửa sổ đang ở chế độ glass
#
# Có thể chỉnh qua biến môi trường:
#   GLASS_OPACITY_ACTIVE / GLASS_OPACITY_INACTIVE / GLASS_ROUNDING
#   GLASS_WIDTH_RATIO / GLASS_HEIGHT_RATIO

set -uo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-glass"
STATE_FILE="$STATE_DIR/windows"
mkdir -p "$STATE_DIR"
touch "$STATE_FILE"

OPACITY_ACTIVE="${GLASS_OPACITY_ACTIVE:-0.94}"
OPACITY_INACTIVE="${GLASS_OPACITY_INACTIVE:-0.88}"
ROUNDING="${GLASS_ROUNDING:-24}"
WIDTH_RATIO="${GLASS_WIDTH_RATIO:-0.70}"
HEIGHT_RATIO="${GLASS_HEIGHT_RATIO:-0.78}"

notify() {
    command -v notify-send >/dev/null 2>&1 || return 0
    notify-send -a "Hyprland" -t 2200 -i "preferences-desktop-theme" "$@" >/dev/null 2>&1
}

dispatch() {
    hyprctl dispatch "$1" >/dev/null 2>&1
}

set_prop() { # <address> <prop> <lua-value>
    local addr="$1" prop="$2" value="$3"
    dispatch "hl.dsp.window.set_prop({window=\"address:$addr\", prop=\"$prop\", value=$value})"
}

focus_addr() {
    dispatch "hl.dsp.focus({window=\"address:$1\"})"
}

# Trả về "rộng cao" theo pixel logic của màn hình đang focus.
monitor_size() {
    hyprctl monitors -j | jq -r '
        ([.[] | select(.focused == true)][0] // .[0])
        | "\((.width / .scale) | floor) \((.height / .scale) | floor)"'
}

in_state() {
    grep -qxF "$1" "$STATE_FILE" 2>/dev/null
}

add_state() {
    in_state "$1" || echo "$1" >>"$STATE_FILE"
}

del_state() {
    grep -vxF "$1" "$STATE_FILE" >"$STATE_FILE.tmp" 2>/dev/null
    mv "$STATE_FILE.tmp" "$STATE_FILE"
}

apply_glass() { # <address>
    local addr="$1"
    set_prop "$addr" opacity "\"$OPACITY_ACTIVE $OPACITY_INACTIVE\""
    set_prop "$addr" opaque 0
    set_prop "$addr" no_blur 0
    set_prop "$addr" rounding "$ROUNDING"
}

remove_glass() { # <address>
    local addr="$1"
    set_prop "$addr" opacity 1
    set_prop "$addr" opaque 1
    set_prop "$addr" no_blur 1
}

# Bật glass float cho cửa sổ đang focus. $1 = "true"/"false" (đang floating chưa)
enable_active() {
    local floating="$1"
    local fullscreen
    fullscreen=$(hyprctl activewindow -j | jq -r '.fullscreen // 0')

    if [ "$fullscreen" != "0" ]; then
        dispatch 'hl.dsp.window.fullscreen({mode="fullscreen", action="toggle"})'
        sleep 0.15
    fi

    if [ "$floating" != "true" ]; then
        dispatch 'hl.dsp.window.float({action="toggle"})'
        sleep 0.12
    fi

    local lw lh tw th
    read -r lw lh < <(monitor_size)
    tw=$(awk -v w="$lw" -v r="$WIDTH_RATIO" 'BEGIN { printf "%d", w * r }')
    th=$(awk -v h="$lh" -v r="$HEIGHT_RATIO" 'BEGIN { printf "%d", h * r }')
    dispatch "hl.dsp.window.resize({x=$tw, y=$th})"
    dispatch 'hl.dsp.window.center()'

    local addr
    addr=$(hyprctl activewindow -j | jq -r '.address // empty')
    [ -n "$addr" ] && apply_glass "$addr"
    [ -n "$addr" ] && add_state "$addr"
}

disable_active() {
    local addr floating
    addr=$(hyprctl activewindow -j | jq -r '.address // empty')
    [ -z "$addr" ] && return 0
    floating=$(hyprctl activewindow -j | jq -r '.floating')
    remove_glass "$addr"
    del_state "$addr"
    if [ "$floating" = "true" ]; then
        dispatch 'hl.dsp.window.float({action="toggle"})'
    fi
}

active_info() {
    hyprctl activewindow -j | jq -r '[.address // "", .class // "", (.floating | tostring)] | @tsv'
}

mode="${1:-toggle}"

case "$mode" in
    toggle)
        IFS=$'\t' read -r addr class floating <<<"$(active_info)"
        if [ -z "$addr" ]; then
            notify "Glass float" "Không có cửa sổ nào đang focus"
            exit 0
        fi
        if in_state "$addr"; then
            disable_active
            notify "Glass float: tắt" "$class"
        else
            enable_active "$floating"
            notify "Glass float: bật" "$class"
        fi
        ;;
    on)
        IFS=$'\t' read -r addr class floating <<<"$(active_info)"
        if [ -z "$addr" ]; then
            notify "Glass float" "Không có cửa sổ nào đang focus"
            exit 0
        fi
        enable_active "$floating"
        notify "Glass float: bật" "$class"
        ;;
    off)
        IFS=$'\t' read -r addr class floating <<<"$(active_info)"
        [ -z "$addr" ] && exit 0
        disable_active
        notify "Glass float: tắt" "$class"
        ;;
    all)
        ws=$(hyprctl activeworkspace -j | jq -r '.id')
        count=0
        while IFS=$'\t' read -r addr floating class; do
            [ -z "$addr" ] && continue
            focus_addr "$addr"
            sleep 0.05
            enable_active "$floating"
            count=$((count + 1))
        done < <(hyprctl clients -j | jq -r --argjson ws "$ws" \
            '.[] | select(.workspace.id == $ws and (.class | startswith("rice-") | not))
                 | [.address, (.floating | tostring), .class] | @tsv')
        notify "Glass float: bật $count cửa sổ" "Workspace $ws"
        ;;
    reset)
        count=0
        while IFS= read -r addr; do
            [ -z "$addr" ] && continue
            floating=$(hyprctl clients -j | jq -r --arg a "$addr" '.[] | select(.address == $a) | .floating')
            [ -z "$floating" ] && continue
            focus_addr "$addr"
            sleep 0.05
            remove_glass "$addr"
            if [ "$floating" = "true" ]; then
                dispatch 'hl.dsp.window.float({action="toggle"})'
            fi
            count=$((count + 1))
        done <"$STATE_FILE"
        : >"$STATE_FILE"
        notify "Glass float: đã tắt $count cửa sổ" ""
        ;;
    status)
        if [ ! -s "$STATE_FILE" ]; then
            echo "Không có cửa sổ nào ở chế độ glass float."
            exit 0
        fi
        echo "Cửa sổ đang glass float:"
        while IFS= read -r addr; do
            hyprctl clients -j | jq -r --arg a "$addr" \
                '.[] | select(.address == $a) | "  \(.class) — \(.title)"'
        done <"$STATE_FILE"
        ;;
    *)
        echo "Dùng: $0 {toggle|on|off|all|reset|status}" >&2
        exit 2
        ;;
esac
