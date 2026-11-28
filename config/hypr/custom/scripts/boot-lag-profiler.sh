#!/bin/bash
# Đo hiện tượng giật UI trong ~3 phút đầu sau khi đăng nhập Hyprland.
# Tự thoát sau DURATION giây (mặc định 210). Chỉ đọc số liệu, không sửa gì.
# Kết quả: ~/.local/state/boot-lag/<thời-gian>/
#   probe.log : mỗi 0.5s — độ trễ IPC của compositor, PSI, load, tần số GPU/CPU
#   cpu.log   : mỗi ~4s — top tiến trình theo %CPU tức thời
#   io.log    : mỗi ~5s — top tiến trình theo IO đĩa
set -u

DURATION="${1:-210}"
OUT="$HOME/.local/state/boot-lag/$(date +%F_%H%M%S)"
mkdir -p "$OUT"
PROBE="$OUT/probe.log"
CPULOG="$OUT/cpu.log"
IOLOG="$OUT/io.log"
HZ=$(getconf CLK_TCK)

say() { printf '%s\n' "$*" >>"$PROBE"; }

say "# boot-lag probe start $(date -Is) uptime=$(cut -d. -f1 /proc/uptime)s duration=${DURATION}s"
say "# epoch\thypr_ms\tpsi_cpu\tpsi_io_some\tpsi_io_full\tpsi_mem\tload1\trunnable\tcpu_busy\tgt_mhz\tcpu0_mhz\tnprocs"

# Chờ compositor sẵn sàng
for _ in $(seq 1 300); do
    hyprctl version >/dev/null 2>&1 && break
    sleep 0.1
done

# ---------------------------------------------------------------- CPU theo process
cpu_snapshot() {
    awk '
        /^[0-9]+ \(/ {
            pid=$1
            s=$0; sub(/^[0-9]+ \(/, "", s); sub(/\).*/, "", s)
            r=$0; sub(/^.*\) /, "", r)
            n=split(r, a, " ")
            print pid "\t" s "\t" (a[12]+a[13])
        }' /proc/[0-9]*/stat 2>/dev/null
}

cpu_loop() {
    local p="$OUT/.cpu_prev" n="$OUT/.cpu_now"
    while :; do
        cpu_snapshot >"$p"
        sleep 1
        cpu_snapshot >"$n"
        awk -F'\t' -v t="$(date +%s)" -v hz="$HZ" '
            NR==FNR { old[$1]=$3; next }
            {
                if (!($1 in old)) next
                d=$3-old[$1]
                if (d>0) printf "%s\t%.1f\t%s\t%s\n", t, d*100/hz, $2, $1
            }
        ' "$p" "$n" | sort -t$'\t' -k2,2nr | head -6 >>"$CPULOG"
        sleep 3
    done
}

# ------------------------------------------------------------------ IO theo process
io_snapshot() {
    local f pid r w
    for f in /proc/[0-9]*/io; do
        [ -r "$f" ] || continue
        pid=${f#/proc/}; pid=${pid%/io}
        { read -r _ _ _ _ r; read -r _ _ _ _ w; } <"$f" 2>/dev/null || continue
        [ -n "${r:-}" ] && [ -n "${w:-}" ] && printf '%s\t%s\t%s\n' "$pid" "$r" "$w"
    done
}

io_loop() {
    local p="$OUT/.io_prev" n="$OUT/.io_now" ts
    while :; do
        io_snapshot >"$p"
        sleep 2
        io_snapshot >"$n"
        ts=$(date +%s)
        awk -F'\t' 'NR==FNR { r[$1]=$2; w[$1]=$3; next }
            { if (!($1 in r)) next; d=($2-r[$1])+($3-w[$1]); if (d>0) printf "%s\t%d\t%s\n", '"$ts"', d, $1 }' \
            "$p" "$n" | sort -t$'\t' -k2,2nr | head -5 |
            while IFS=$'\t' read -r t bytes pid; do
                printf '%s\t%d\t%s\t%s\n' "$t" "$bytes" "$(cat /proc/"$pid"/comm 2>/dev/null || echo '?')" "$pid" >>"$IOLOG"
            done
        sleep 3
    done
}

# ------------------------------------------------------------------ vòng đo chính
end=$(( $(date +%s) + DURATION ))
cpu_loop & CPUPID=$!
io_loop & IOPID=$!
trap 'kill "$CPUPID" "$IOPID" 2>/dev/null; rm -f "$OUT"/.cpu_* "$OUT"/.io_*' EXIT

psi() { # $1 = file, $2 = dòng (some/full)
    awk -v k="$2" '$1==k { for (i=2;i<=NF;i++) if ($i ~ /^avg10=/) { sub("avg10=","",$i); print $i; exit } }' "$1" 2>/dev/null
}

GTFILE=$(ls /sys/class/drm/card*/gt_cur_freq_mhz 2>/dev/null | head -1)

read -r ct1 ci1 < <(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat)

while [ "$(date +%s)" -lt "$end" ]; do
    t0=$(date +%s%N)
    hyprctl -j monitors >/dev/null 2>&1
    t1=$(date +%s%N)
    hypr_ms=$(( (t1 - t0) / 1000000 ))

    read -r ct2 ci2 < <(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat)
    dt=$(( ct2 - ct1 )); di=$(( ci2 - ci1 ))
    if [ "$dt" -gt 0 ]; then busy=$(( (dt - di) * 100 / dt )); else busy=0; fi
    ct1=$ct2; ci1=$ci2

    load1=$(awk '{print $1}' /proc/loadavg)
    runn=$(awk '{split($4, a, "/"); print a[1]}' /proc/loadavg)
    pc=$(psi /proc/pressure/cpu some); pio=$(psi /proc/pressure/io some)
    piof=$(psi /proc/pressure/io full); pmem=$(psi /proc/pressure/memory some)
    gt=$(cat "${GTFILE:-/dev/null}" 2>/dev/null || echo "-")
    cf=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo "-")
    [ "$cf" != "-" ] && cf=$(( cf / 1000 ))
    np=$(printf '%s\n' /proc/[0-9]* | wc -l)

    say "$(date +%s)	${hypr_ms}	${pc:-0}	${pio:-0}	${piof:-0}	${pmem:-0}	${load1}	${runn}	${busy}	${gt}	${cf}	${np}"
    sleep 0.4
done

say "# end $(date -Is)"
