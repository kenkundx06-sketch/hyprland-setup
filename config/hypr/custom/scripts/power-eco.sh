#!/usr/bin/env bash
# power-eco.sh — chế độ tiết kiệm pin cho Hyprland, điều khiển bằng
# power profile của hệ thống (power-profiles-daemon).
#
#   profile = power-saver            -> bật eco: tắt blur, giảm fps cửa sổ
#                                       không focus, hạ trần độ sáng, tắt BT
#                                       (nếu không có thiết bị kết nối), tắt
#                                       magnify của dock (nền/kính giữ nguyên).
#   profile = balanced / performance -> trả lại toàn bộ như cũ.
#
# Không còn tự đổi theo việc cắm/rút sạc: profile là nguồn duy nhất quyết định,
# nên bạn chủ động chuyển bằng widget profile hoặc phím tắt.
#
# Dùng:
#   power-eco.sh --profile <tên>  # áp theo profile (watcher gọi)
#   power-eco.sh --toggle         # đảo tay: eco <-> balanced (đổi cả profile)
#   power-eco.sh --reapply        # áp lại trạng thái đang lưu (sau hyprctl reload)
#   power-eco.sh --status         # in trạng thái
#
# Chỉnh nhanh: sửa mấy biến dưới đây rồi lưu.
ECO_DISABLE_BLUR=1
ECO_DISABLE_BT=1
# Khi chạy eco, hạ độ sáng xuống tối đa mức này (%). Đặt 0 để tắt.
# Đo thực tế: 100% -> 21.2 W, 50% -> 19.5 W, 30% -> 18.4 W.
ECO_MAX_BRIGHTNESS_PCT=30

set -u

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/power-eco"
MODE_FILE="$STATE_DIR/mode"       # "eco" | "normal"
BRI_FILE="$STATE_DIR/brightness"  # độ sáng đã lưu trước khi hạ (nếu có)
# Cờ cho quickshell (Dock): 1 = tắt phóng to icon (giữ nguyên nền/kính của dock).
LOWFX_FILE="$STATE_DIR/low-effects"
mkdir -p "$STATE_DIR"

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$STATE_DIR/log"; }

hypr_ready() { command -v hyprctl >/dev/null && hyprctl version >/dev/null 2>&1; }

bt_connected() {
    command -v bluetoothctl >/dev/null || return 1
    bluetoothctl devices Connected 2>/dev/null | grep -q '^Device '
}

profile_now() { powerprofilesctl get 2>/dev/null || echo ""; }

# Đặt profile và xác nhận lại (có thể bị bỏ qua khi daemon vừa khởi động).
set_profile() {
    local want="$1" i=0
    command -v powerprofilesctl >/dev/null || return 0
    while [ "$i" -lt 3 ]; do
        powerprofilesctl set "$want" >/dev/null 2>&1
        [ "$(profile_now)" = "$want" ] && return 0
        i=$((i + 1))
        sleep 0.4
    done
    log "profile=$want thất bại (đang là $(profile_now))"
    return 1
}

apply_eco() {
    local on="$1"
    if hypr_ready; then
        if [ "$on" = "1" ] && [ "$ECO_DISABLE_BLUR" = "1" ]; then
            hyprctl eval 'hl.config({ decoration = { blur = { enabled = false } } })' >/dev/null 2>&1
        elif [ "$on" = "0" ]; then
            hyprctl eval 'hl.config({ decoration = { blur = { enabled = true } } })' >/dev/null 2>&1
        fi
        if [ "$on" = "1" ]; then
            hyprctl eval 'hl.config({ misc = { render_unfocused_fps = 5 } })' >/dev/null 2>&1
        else
            hyprctl eval 'hl.config({ misc = { render_unfocused_fps = 15 } })' >/dev/null 2>&1
        fi
    fi

    if [ "$on" = "1" ]; then
        # Hạ độ sáng về mức trần cho phép. Chỉ lưu/đổi khi đang sáng hơn trần,
        # và chỉ một lần mỗi lần vào eco -> người dùng tự chỉnh sau đó thì
        # script không kéo lại, tránh cảm giác "bị giành" độ sáng.
        if [ "$ECO_MAX_BRIGHTNESS_PCT" -gt 0 ] && command -v brightnessctl >/dev/null; then
            local max cur cap
            max=$(brightnessctl max 2>/dev/null)
            cur=$(brightnessctl get 2>/dev/null)
            if [ -n "${max:-}" ] && [ -n "${cur:-}" ] && [ "$max" -gt 0 ]; then
                cap=$((max * ECO_MAX_BRIGHTNESS_PCT / 100))
                if [ "$cur" -gt "$cap" ] && [ ! -e "$BRI_FILE" ]; then
                    echo "$cur" > "$BRI_FILE"
                    brightnessctl set "$cap" >/dev/null 2>&1
                fi
            fi
        fi
        # Dock: tắt phóng to icon; nền/kính của dock vẫn giữ nguyên.
        echo 1 > "$LOWFX_FILE"
        if [ "$ECO_DISABLE_BT" = "1" ] \
            && ! rfkill list bluetooth 2>/dev/null | grep -q "Soft blocked: yes" \
            && ! bt_connected; then
            rfkill block bluetooth >/dev/null 2>&1
        fi
    else
        if [ -e "$BRI_FILE" ] && command -v brightnessctl >/dev/null; then
            local b
            b=$(cat "$BRI_FILE" 2>/dev/null)
            [ -n "${b:-}" ] && brightnessctl set "$b" >/dev/null 2>&1
            rm -f "$BRI_FILE"
        fi
        # Trả hiệu ứng dock về bình thường.
        echo 0 > "$LOWFX_FILE"
        rfkill unblock bluetooth >/dev/null 2>&1
    fi
}

current_mode() { cat "$MODE_FILE" 2>/dev/null || echo ""; }

set_mode() {
    local mode="$1" on
    [ "$mode" = "eco" ] && on=1 || on=0
    apply_eco "$on"
    echo "$mode" > "$MODE_FILE"
    log "mode=$mode profile=$(profile_now)"
}

# Áp theo tên profile hiện tại của hệ thống.
sync_profile() {
    local p="${1:-$(profile_now)}"
    local want=normal
    [ "$p" = "power-saver" ] && want=eco
    [ "$(current_mode)" = "$want" ] || set_mode "$want"
}

case "${1:-}" in
    --status)
        printf 'mode=%s profile=%s blur=%s dock=%s ac=%s\n' \
            "$(current_mode)" \
            "$(profile_now || echo '?')" \
            "$(hyprctl getoption decoration:blur:enabled 2>/dev/null | awk '/^bool:/{print $2}')" \
            "$([ "$(cat "$LOWFX_FILE" 2>/dev/null)" = "1" ] && echo simple || echo full)" \
            "$(cat /sys/class/power_supply/A{C,DP}*/online 2>/dev/null | grep -q 1 && echo yes || echo no)"
        ;;
    --toggle)
        if [ "$(current_mode)" = "eco" ]; then
            set_profile balanced
            set_mode normal
            notify-send -a Power -u low -i battery-full "Chế độ thường" "Đã chuyển profile balanced, bật lại blur và hiệu ứng." 2>/dev/null
        else
            set_profile power-saver
            set_mode eco
            notify-send -a Power -u low -i battery-caution "Chế độ tiết kiệm pin" "Đã chuyển profile power-saver, tắt blur và giảm xung nhịp." 2>/dev/null
        fi
        ;;
    --reapply)
        # Hyprland nạp lại config (đổi shell, hyprctl reload) sẽ trả blur về mặc
        # định -> áp lại trạng thái đang lưu, không đổi mode.
        m="$(current_mode)"
        [ -n "$m" ] || exit 0
        [ "$m" = "eco" ] && apply_eco 1 || apply_eco 0
        ;;
    --profile)
        sync_profile "${2:-}"
        ;;
    ""|--auto)
        # Tương thích cũ: áp theo profile hiện tại.
        sync_profile
        ;;
    *)
        echo "Dùng: $0 [--profile <tên>|--toggle|--reapply|--status]" >&2
        exit 2
        ;;
esac
