#!/usr/bin/env bash
# Writes integrated-GPU metrics for node-exporter's textfile collector. Needs no root.
# Supports Intel (i915) graphics only: it reads the files the kernel already exposes under
# /sys/class/drm/card*/gt/gt0. AMD and NVIDIA need their own exporters (docs/HARDWARE_ACCELERATION.md).
#
#   gpu-metrics.sh [output-folder]      default: ~/homelab/monitoring/textfile
#
# Busy percent is NOT computed here. The GPU reports how long it spent asleep (RC6), as a counter.
# Prometheus turns that into busy time:  100 * (1 - rate(homeserver_gpu_rc6_seconds_total[1m]))
set -euo pipefail
OUT="${1:-$HOME/homelab/monitoring/textfile}"
mkdir -p "$OUT"
tmp=$(mktemp "$OUT/.gpu.XXXXXX")
trap 'rm -f "$tmp"' EXIT

found=0
{
  echo '# HELP homeserver_gpu_rc6_seconds_total Time the GPU has spent asleep (RC6). Busy = 1 - rate().'
  echo '# TYPE homeserver_gpu_rc6_seconds_total counter'
  for c in /sys/class/drm/card[0-9]*; do
    [ -r "$c/gt/gt0/rc6_residency_ms" ] || continue
    [ "$(cat "$c/device/vendor" 2>/dev/null)" = "0x8086" ] || continue
    ms=$(cat "$c/gt/gt0/rc6_residency_ms")
    echo "homeserver_gpu_rc6_seconds_total{card=\"${c##*/}\"} $(awk -v m="$ms" 'BEGIN{printf "%.3f", m/1000}')"
    found=1
  done
  echo '# HELP homeserver_gpu_frequency_mhz GPU clock. actual is 0 while the GPU sleeps.'
  echo '# TYPE homeserver_gpu_frequency_mhz gauge'
  for c in /sys/class/drm/card[0-9]*; do
    [ -r "$c/gt/gt0/rc6_residency_ms" ] || continue
    [ "$(cat "$c/device/vendor" 2>/dev/null)" = "0x8086" ] || continue
    for kv in actual:rps_act_freq_mhz requested:rps_cur_freq_mhz max:rps_max_freq_mhz; do
      f="$c/gt/gt0/${kv#*:}"; [ -r "$f" ] || continue
      echo "homeserver_gpu_frequency_mhz{card=\"${c##*/}\",kind=\"${kv%%:*}\"} $(cat "$f")"
    done
  done
} > "$tmp"

# No Intel GPU found: write nothing, so the panels show "No data" instead of a made-up zero.
if [ "$found" = 1 ]; then chmod 644 "$tmp"; mv -f "$tmp" "$OUT/gpu.prom"; else rm -f "$OUT/gpu.prom"; fi
