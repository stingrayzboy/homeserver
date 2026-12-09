#!/usr/bin/env bash
# Writes two files for node-exporter's textfile collector. Needs no root.
#   gpu.prom             integrated-GPU metrics. Intel (i915) only: it reads the files the kernel already
#                        exposes under /sys/class/drm/card*/gt/gt0. AMD and NVIDIA need their own exporters
#                        (docs/HARDWARE_ACCELERATION.md).
#   cpu_throttle.prom    how often and for how long the CPU slowed itself down because it was too hot.
#                        node-exporter does not export these kernel counters in a container. Intel and AMD
#                        x86 kernels; nothing is written where the files do not exist.
#
#   gpu-metrics.sh [output-folder]      default: ~/homelab/monitoring/textfile
#
# Busy percent is NOT computed here. The GPU reports how long it spent asleep (RC6), as a counter.
# Prometheus turns that into busy time:  100 * (1 - rate(homeserver_gpu_rc6_seconds_total[1m]))
set -euo pipefail
OUT="${1:-$HOME/homelab/monitoring/textfile}"
mkdir -p "$OUT"
tmp=$(mktemp "$OUT/.gpu.XXXXXX")
trap 'rm -f "$tmp" "$OUT"/.thr.* 2>/dev/null' EXIT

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

# ---- CPU thermal throttling (lifetime counters since boot) ---------------------------------------------
T=/sys/devices/system/cpu
if [ -r "$T/cpu0/thermal_throttle/package_throttle_count" ]; then
  tmp2=$(mktemp "$OUT/.thr.XXXXXX")
  {
    # package counters are the same on every CPU (reads race by a count or two): take the highest
    pe=$(cat $T/cpu[0-9]*/thermal_throttle/package_throttle_count | sort -n | tail -1)
    pt=$(cat $T/cpu[0-9]*/thermal_throttle/package_throttle_total_time_ms | sort -n | tail -1)
    # core counters are per physical core: count each core once (the first thread of each sibling list)
    ce=0; ct=0
    for c in $T/cpu[0-9]*; do
      n=${c##*cpu}; first=$(cut -d, -f1 "$c/topology/thread_siblings_list" 2>/dev/null | cut -d- -f1 || true)
      [ "${first:-$n}" = "$n" ] || continue
      ce=$((ce + $(cat "$c/thermal_throttle/core_throttle_count"))); ct=$((ct + $(cat "$c/thermal_throttle/core_throttle_total_time_ms")))
    done
    echo '# HELP homeserver_cpu_throttle_events_total Times the CPU slowed itself down because of heat, since boot.'
    echo '# TYPE homeserver_cpu_throttle_events_total counter'
    echo "homeserver_cpu_throttle_events_total{scope=\"package\"} $pe"
    echo "homeserver_cpu_throttle_events_total{scope=\"core\"} $ce"
    echo '# HELP homeserver_cpu_throttle_seconds_total Time spent slowed down because of heat, since boot.'
    echo '# TYPE homeserver_cpu_throttle_seconds_total counter'
    echo "homeserver_cpu_throttle_seconds_total{scope=\"package\"} $(awk -v m="$pt" 'BEGIN{printf "%.3f", m/1000}')"
    echo "homeserver_cpu_throttle_seconds_total{scope=\"core\"} $(awk -v m="$ct" 'BEGIN{printf "%.3f", m/1000}')"
  } > "$tmp2"
  chmod 644 "$tmp2"; mv -f "$tmp2" "$OUT/cpu_throttle.prom"
fi

# No Intel GPU found: write nothing, so the panels show "No data" instead of a made-up zero.
if [ "$found" = 1 ]; then chmod 644 "$tmp"; mv -f "$tmp" "$OUT/gpu.prom"; else rm -f "$OUT/gpu.prom"; fi
