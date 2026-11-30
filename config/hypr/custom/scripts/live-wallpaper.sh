#!/bin/bash
# Quản lý video wallpaper bằng mpvpaper, đọc video từ config.json của quickshell.
# Tự tạm dừng video khi workspace đang xem có cửa sổ (giống Wallpaper Engine),
# và tự chạy lại khi về desktop trống.
# Dùng: live-wallpaper.sh {watch|start|stop|status}
set -u

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

# Khi chạy từ systemd (không có sẵn env của Hyprland) thì tự dò
if [ -z "${WAYLAND_DISPLAY:-}" ]; then
  for s in "$XDG_RUNTIME_DIR"/wayland-*; do
    [ -S "$s" ] || continue
    export WAYLAND_DISPLAY="$(basename "$s")"
    break
  done
fi
if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  export HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)"
fi

CFG="$HOME/.config/illogical-impulse/config.json"
SOCKDIR="$XDG_RUNTIME_DIR"
# Giao diện đang dùng: MacShell = ảnh tĩnh (awww), end4 = video (mpvpaper)
STATE_FILE="$HOME/.config/hypr/current-shell"
using_macshell() {
  [ "$(tr -d '[:space:]' < "$STATE_FILE" 2>/dev/null)" = "macshell" ]
}
# fps=24: giam tan so cap nhat hinh nen (30 -> 24) de bot tai GPU/compositor
VIDEO_OPTS="no-audio loop hwdec=auto video-sync=desync vf=lavfi=[fps=24] panscan=1.0 load-scripts=no terminal=no"

# Nhật ký để lần sau khởi động còn biết vì sao mpvpaper không chạy
LOGDIR="$HOME/.local/state/live-wallpaper"
LOG="$LOGDIR/supervisor.log"
mkdir -p "$LOGDIR" 2>/dev/null
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG" 2>/dev/null; }

# Trạng thái tự tạm dừng theo từng màn hình (1 = do script này tạm dừng)
declare -A AUTO_PAUSED=()
# Màn hình đã được script cho chạy lại vì đang khóa máy (1 = do khóa máy)
declare -A LOCK_RESUMED=()
# Thời điểm desktop bắt đầu trống / lần khởi động lại mpvpaper gần nhất
declare -A EMPTY_SINCE=()
declare -A REMAP_AT=()
# Mốc (ms) bắt đầu thấy desktop trống -> dùng để hoãn resume video wallpaper.
# Resume đúng lúc đang trượt workspace làm compositor rớt frame (video 1440p
# chiếm GPU), nên đợi animation chuyển workspace chạy xong rồi mới bật lại.
declare -A EMPTY_AT=()
RESUME_DELAY_MS=600

SESSION_ID="${XDG_SESSION_ID:-}"
# Chọn socket Wayland đang sống. Lúc service khởi động cùng lúc với Hyprland,
# WAYLAND_DISPLAY có thể chưa có (socket tạo sau vài trăm ms) nên phải dò lại.
detect_wayland() {
  local s
  if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]; then
    return 0
  fi
  for s in $(ls -t "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null); do
    case "$s" in *.lock) continue ;; esac
    [ -S "$s" ] || continue
    export WAYLAND_DISPLAY="$(basename "$s")"
    return 0
  done
  unset WAYLAND_DISPLAY
  return 1
}

detect_session_id() {
  [ -n "${SESSION_ID:-}" ] && return 0
  SESSION_ID=$(loginctl list-sessions --no-legend 2>/dev/null \
    | awk -v u="$USER" '$3 == u && $5 == "seat0" {print $1; exit}')
  [ -n "${SESSION_ID:-}" ] \
    || SESSION_ID=$(loginctl list-sessions --no-legend 2>/dev/null \
      | awk -v u="$USER" '$3 == u {print $1; exit}')
}

# Màn hình đang khóa?
# end4 dùng quickshell lock (WlSessionLock) nên logind LockedHint KHÔNG được đặt;
# hỏi trực tiếp quickshell qua IPC trước, logind chỉ là phương án dự phòng.
is_locked() {
  local qs_locked
  qs_locked=$(timeout 2 qs -c "${QS_CONFIG_NAME:-end4-pC}" ipc prop get lock isLocked 2>/dev/null \
    | tr -d '[:space:]')
  [ "$qs_locked" = "true" ] && return 0
  [ "$qs_locked" = "false" ] && return 1

  # Dự phòng: hyprlock hoặc locker khác có set LockedHint
  [ -n "${SESSION_ID:-}" ] || detect_session_id
  [ -n "${SESSION_ID:-}" ] || return 1
  [ "$(loginctl show-session "$SESSION_ID" -p LockedHint --value 2>/dev/null)" = "yes" ]
}

get_video() { jq -r '.background.wallpaperPath // ""' "$CFG" 2>/dev/null; }
is_video() { case "${1##*.}" in mp4|webm|mkv|avi|mov) return 0 ;; *) return 1 ;; esac; }

send_mpv() { # $1 = monitor, $2 = json
  local mon="$1" json="$2"
  [ -S "$SOCKDIR/mpvpaper-$mon.sock" ] || return 1
  printf '%s\n' "$json" | socat -T1 - UNIX-CONNECT:"$SOCKDIR/mpvpaper-$mon.sock" >/dev/null 2>&1
}

get_prop() { # $1 = monitor, $2 = property
  local mon="$1" prop="$2"
  [ -S "$SOCKDIR/mpvpaper-$mon.sock" ] || return 1
  printf '{"command":["get_property","%s"]}\n' "$prop" \
    | socat -T1 - UNIX-CONNECT:"$SOCKDIR/mpvpaper-$mon.sock" 2>/dev/null \
    | jq -r '.data' 2>/dev/null
}

layer_alpha() { # $1 = monitor, $2 = namespace
  hyprctl layers -j 2>/dev/null \
    | jq -r --arg m "$1" --arg ns "$2" \
      '.[$m].levels | to_entries[] | .value[] | select(.namespace==$ns) | .alpha' 2>/dev/null \
    | head -1
}

# Tạm dừng video khi workspace đang hiển thị trên màn hình có >= 1 cửa sổ.
# Chỉ tự resume nếu chính script này đã tạm dừng (tôn trọng nút pause thủ công).
# Khi khóa màn hình thì luôn cho video chạy để hình nền động hiện trên lock screen.
sync_pause() {
  local monjson wsjson mon aws sws n cur locked=0
  is_locked && locked=1
  monjson=$(hyprctl monitors -j 2>/dev/null) || return 0
  wsjson=$(hyprctl workspaces -j 2>/dev/null) || return 0

  while IFS=$'\t' read -r mon aws sws; do
    [ -n "${mon:-}" ] || continue

    if [ "$locked" -eq 1 ]; then
      # Đang khóa: bỏ qua tiêu chí cửa sổ, chạy video cho lock wallpaper động
      cur=$(get_prop "$mon" pause)
      if [ "$cur" = "true" ]; then
        send_mpv "$mon" '{"command":["set_property","pause",false]}'
        LOCK_RESUMED[$mon]=1
        log "[$mon] khóa máy: resume video"
      fi
      AUTO_PAUSED[$mon]=0
      continue
    fi

    # Vừa mở khóa: xét lại theo cửa sổ đang có (vòng dưới sẽ pause nếu cần)
    if [ "${LOCK_RESUMED[$mon]:-0}" -eq 1 ]; then
      LOCK_RESUMED[$mon]=0
      AUTO_PAUSED[$mon]=0
    fi

    n=$(jq -r --argjson a "${aws:-0}" --argjson s "${sws:-0}" \
      '[.[] | select(.id == $a or ($s != 0 and .id == $s)) | .windows] | add // 0' \
      <<<"$wsjson" 2>/dev/null)
    [ -n "${n:-}" ] || n=0

    if [ "$n" -gt 0 ]; then
      unset "EMPTY_AT[$mon]"
      if [ "${AUTO_PAUSED[$mon]:-0}" -eq 0 ]; then
        # Nếu mpv đã pause sẵn (do người dùng bấm nút pause trên bar)
        # thì không nhận là do mình, để lúc đóng cửa sổ không tự resume.
        cur=$(get_prop "$mon" pause)
        if [ "$cur" = "false" ]; then
          send_mpv "$mon" '{"command":["set_property","pause",true]}'
          AUTO_PAUSED[$mon]=1
          log "[$mon] pause (có $n cửa sổ)"
        fi
      fi
    else
      if [ "${AUTO_PAUSED[$mon]:-0}" -eq 1 ]; then
        # Hoãn resume một nhịp: animation chuyển workspace chỉ ~300ms, nếu bật
        # video đúng lúc đang trượt thì compositor rớt frame -> "giật một phát".
        nowms=$(date +%s%3N)
        [ -n "${EMPTY_AT[$mon]:-}" ] || EMPTY_AT[$mon]=$nowms
        if [ $((nowms - EMPTY_AT[$mon])) -ge "$RESUME_DELAY_MS" ]; then
          send_mpv "$mon" '{"command":["set_property","pause",false]}'
          AUTO_PAUSED[$mon]=0
          unset "EMPTY_AT[$mon]"
          log "[$mon] resume (desktop trống)"
        fi
      fi
    fi
  done < <(jq -r '.[] | [.name, (.activeWorkspace.id // 0), (.specialWorkspace.id // 0)] | @tsv' <<<"$monjson" 2>/dev/null)
}

# mpvpaper có thể map surface ở alpha 0 nếu nó khởi động đúng lúc có cửa sổ
# toàn màn hình đang che (ví dụ đổi wallpaper khi đang chơi game fullscreen).
# Khi desktop đã trống ổn định mà alpha vẫn 0 thì khởi động lại mpvpaper.
# Trả về 2 nếu đã kill mpvpaper để vòng watch khởi động lại.
fix_stuck_wallpaper() {
  local monjson wsjson mon aws sws n now
  now=$(date +%s)
  is_locked && return 0
  monjson=$(hyprctl monitors -j 2>/dev/null) || return 0
  wsjson=$(hyprctl workspaces -j 2>/dev/null) || return 0

  while IFS=$'\t' read -r mon aws sws; do
    [ -n "${mon:-}" ] || continue
    n=$(jq -r --argjson a "${aws:-0}" --argjson s "${sws:-0}" \
      '[.[] | select(.id == $a or ($s != 0 and .id == $s)) | .windows] | add // 0' \
      <<<"$wsjson" 2>/dev/null)
    [ -n "${n:-}" ] || n=0

    if [ "$n" -eq 0 ]; then
      [ -n "${EMPTY_SINCE[$mon]:-}" ] || EMPTY_SINCE[$mon]=$now
      if [ $((now - EMPTY_SINCE[$mon])) -ge 3 ] \
        && [ $((now - ${REMAP_AT[$mon]:-0})) -ge 30 ] \
        && [ "$(layer_alpha "$mon" mpvpaper)" = "0" ]; then
        REMAP_AT[$mon]=$now
        EMPTY_SINCE[$mon]=$now
        log "[$mon] surface kẹt alpha 0 -> khởi động lại mpvpaper"
        pkill -x mpvpaper 2>/dev/null
        sleep 0.2
        rm -f "$SOCKDIR"/mpvpaper-*.sock 2>/dev/null
        return 2
      fi
    else
      unset "EMPTY_SINCE[$mon]"
    fi
  done < <(jq -r '.[] | [.name, (.activeWorkspace.id // 0), (.specialWorkspace.id // 0)] | @tsv' <<<"$monjson" 2>/dev/null)
  return 0
}

start_for() {
  local video="$1" m mons started=0
  if ! detect_wayland; then
    log "start_for: THẤT BẠI - chưa có socket Wayland trong $XDG_RUNTIME_DIR"
    return 1
  fi
  log "start_for: $video (display=$WAYLAND_DISPLAY)"
  pkill -x mpvpaper 2>/dev/null
  sleep 0.3
  rm -f "$SOCKDIR"/mpvpaper-*.sock 2>/dev/null
  mons=$(hyprctl monitors -j 2>/dev/null | jq -r '.[].name' 2>/dev/null)
  if [ -z "${mons:-}" ]; then
    log "start_for: THẤT BẠI - hyprctl chưa trả về màn hình nào"
    return 1
  fi
  for m in $mons; do
    # KHÔNG dùng -p/-a của mpvpaper: nó tự pause khi cửa sổ che hình nền nhưng
    # không tự resume đúng trên Hyprland, làm desktop trống bị đen. Script này
    # tự quản lý pause/resume theo workspace nên mpvpaper chỉ cần phát video.
    mpvpaper -o "$VIDEO_OPTS input-ipc-server=$SOCKDIR/mpvpaper-$m.sock" "$m" "$video" >>"$LOG" 2>&1 &
    sleep 0.1
  done
  sleep 0.4
  if pgrep -x mpvpaper >/dev/null 2>&1; then
    started=1
    log "start_for: OK ($(pgrep -xc mpvpaper) tiến trình mpvpaper)"
  else
    log "start_for: THẤT BẠI - mpvpaper thoát ngay sau khi chạy"
  fi
  AUTO_PAUSED=()
  LOCK_RESUMED=()
  EMPTY_SINCE=()
  EMPTY_AT=()
  [ "$started" -eq 1 ]
}

case "${1:-watch}" in
  start)
    if using_macshell; then
      log "start: bỏ qua vì đang ở MacShell (dùng awww)"
      echo "Đang ở MacShell: không phát video wallpaper."
      exit 0
    fi
    v=$(get_video); is_video "$v" && { start_for "$v"; sleep 2; sync_pause; } || echo "Hiện không phải video wallpaper: $v"
    ;;
  stop)
    pkill -x mpvpaper 2>/dev/null; rm -f "$SOCKDIR"/mpvpaper-*.sock 2>/dev/null; echo "Đã dừng."
    ;;
  status)
    pgrep -ax mpvpaper || echo "mpvpaper chưa chạy"
    echo "wallpaperPath: $(get_video)"
    echo "khóa màn hình: $(is_locked && echo yes || echo no) (session=${SESSION_ID:-?})"
    ;;
  watch)
    # Chỉ một supervisor duy nhất được chạy
    exec 9>"$SOCKDIR/live-wallpaper.lock"
    flock -n 9 || exit 0
    # Giữ log gọn: xoay vòng khi vượt 512 KB
    if [ -f "$LOG" ] && [ "$(stat -c%s "$LOG" 2>/dev/null || echo 0)" -gt 524288 ]; then
      mv -f "$LOG" "$LOG.1" 2>/dev/null
    fi
    log "=== watch start (pid $$) ==="
    # Service có thể được start trước khi Hyprland tạo xong socket (vài giây).
    # Chờ compositor trả lời IPC VÀ đã có màn hình rồi mới phát video, tránh
    # tranh GPU đúng lúc quickshell/browser khởi động và tránh map surface quá sớm.
    tries=0
    for _ in $(seq 1 300); do
      tries=$((tries + 1))
      sig="$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)"
      [ -n "$sig" ] && export HYPRLAND_INSTANCE_SIGNATURE="$sig"
      detect_wayland
      if [ -n "${WAYLAND_DISPLAY:-}" ] \
        && hyprctl version >/dev/null 2>&1 \
        && [ -n "$(hyprctl monitors -j 2>/dev/null | jq -r '.[0].name' 2>/dev/null)" ]; then
        break
      fi
      sleep 0.2
    done
    log "watch: compositor sẵn sàng sau ~$((tries / 5))s (sig=${HYPRLAND_INSTANCE_SIGNATURE:-?}, display=${WAYLAND_DISPLAY:-?})"
    sleep 2
    cur=""
    AUTO_PAUSED=()
    LOCK_RESUMED=()
    trap 'log "watch: nhận TERM/INT, dừng mpvpaper"; pkill -x mpvpaper 2>/dev/null; exit 0' TERM INT
    last_video_check=0
    last_shell_check=0
    is_mac=0
    while :; do
      # $SECONDS là biến dựng sẵn của bash: khỏi spawn `date` mỗi vòng.
      now=$SECONDS
      # Chỉ đọc file trạng thái shell mỗi 5 giây (trước đây spawn `tr` mỗi giây).
      if [ $((now - last_shell_check)) -ge 5 ]; then
        last_shell_check=$now
        if using_macshell; then is_mac=1; else is_mac=0; fi
      fi
      # MacShell dùng ảnh tĩnh (awww): không phát video để khỏi ngốn GPU / gây giật
      if [ "$is_mac" -eq 1 ]; then
        if pgrep -x mpvpaper >/dev/null 2>&1; then
          log "watch: đang ở MacShell -> dừng mpvpaper"
          pkill -x mpvpaper 2>/dev/null
          rm -f "$SOCKDIR"/mpvpaper-*.sock 2>/dev/null
        fi
        cur=""; AUTO_PAUSED=(); LOCK_RESUMED=(); EMPTY_AT=(); EMPTY_SINCE=()
        sleep 2
        continue
      fi
      # Kiểm tra đổi video mỗi 5 giây; trạng thái pause kiểm tra mỗi giây
      if [ -z "$cur" ] || [ $((now - last_video_check)) -ge 5 ]; then
        last_video_check=$now
        v=$(get_video)
        if is_video "$v" && [ -f "$v" ]; then
          if [ "$v" != "$cur" ] || ! pgrep -x mpvpaper >/dev/null 2>&1; then
            if start_for "$v"; then
              cur="$v"
            else
              cur=""
            fi
          fi
        else
          if [ -n "$cur" ]; then pkill -x mpvpaper 2>/dev/null; cur=""; AUTO_PAUSED=(); LOCK_RESUMED=(); EMPTY_AT=(); fi
        fi
      fi

      if [ -n "$cur" ] && pgrep -x mpvpaper >/dev/null 2>&1; then
        sync_pause
        fix_stuck_wallpaper
        if [ $? -eq 2 ]; then
          # Surface bị kẹt alpha 0: khởi động lại mpvpaper ở vòng sau
          cur=""
          last_video_check=0
          AUTO_PAUSED=()
          LOCK_RESUMED=()
          EMPTY_AT=()
        fi
      fi

      # Đang chờ resume video (EMPTY_AT) thì canh nhịp ngắn hơn cho đúng mốc.
      # Không có video (ảnh tĩnh) thì ngủ lâu hơn để giảm đánh thức CPU,
      # có video đang phát thì giữ nhịp 1 giây để pause/resume kịp.
      if [ "${#EMPTY_AT[@]}" -gt 0 ]; then sleep 0.2
      elif [ -n "$cur" ]; then sleep 1
      else sleep 3
      fi
    done
    ;;
  *) echo "Dùng: $0 {watch|start|stop|status}"; exit 1 ;;
esac
