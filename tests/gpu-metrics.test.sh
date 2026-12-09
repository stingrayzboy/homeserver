#!/usr/bin/env bash
# monitoring/gpu-metrics.sh reads /sys. The script has /sys hard-coded, so each test runs a copy with /sys/ pointed at a pretend one.
. "$(dirname "$0")/lib.sh"
G="$REPO/monitoring/gpu-metrics.sh"

gm() { sed "s#/sys/#$SB/sys/#g" "$G" > "$SB/gpu-metrics.sh"; run bash "$SB/gpu-metrics.sh" "$@"; }
intel_gpu() { local c="$SB/sys/class/drm/$1"; mkdir -p "$c/gt/gt0" "$c/device"; echo 0x8086 > "$c/device/vendor"; echo "$2" > "$c/gt/gt0/rc6_residency_ms"
  echo 350 > "$c/gt/gt0/rps_act_freq_mhz"; echo 400 > "$c/gt/gt0/rps_cur_freq_mhz"; echo 1100 > "$c/gt/gt0/rps_max_freq_mhz"; }
cpu() { local c="$SB/sys/devices/system/cpu/cpu$1"; mkdir -p "$c/thermal_throttle" "$c/topology"; echo "$2" > "$c/topology/thread_siblings_list"
  echo "$3" > "$c/thermal_throttle/package_throttle_count"; echo "$4" > "$c/thermal_throttle/package_throttle_total_time_ms"
  echo "$5" > "$c/thermal_throttle/core_throttle_count"; echo "$6" > "$c/thermal_throttle/core_throttle_total_time_ms"; }
metric() { grep -F "$1" "$2" | head -1 | awk '{print $NF}'; }

test_intel_gpu_sleep_time_and_clocks_are_exported() {
  require_linux || return 0; intel_gpu card0 5000; gm "$SB/out"; assert_rc 0
  local f="$SB/out/gpu.prom"; assert_file "$f"
  assert_eq 5.000 "$(metric 'homeserver_gpu_rc6_seconds_total{card="card0"}' "$f")"
  assert_eq 350 "$(metric 'kind="actual"' "$f")"; assert_eq 400 "$(metric 'kind="requested"' "$f")"; assert_eq 1100 "$(metric 'kind="max"' "$f")"
  assert_file_has "$f" '# TYPE homeserver_gpu_rc6_seconds_total counter'; assert_mode "$f" 644
}
test_each_intel_card_gets_its_own_series() { require_linux || return 0; intel_gpu card0 1000; intel_gpu card1 2500; gm "$SB/out"; assert_file_has "$SB/out/gpu.prom" 'card="card0"'; assert_file_has "$SB/out/gpu.prom" 'card="card1"'; }
test_a_non_intel_gpu_is_ignored_and_no_file_is_written() {
  require_linux || return 0; intel_gpu card0 1000; echo 0x10de > "$SB/sys/class/drm/card0/device/vendor"; gm "$SB/out"; assert_rc 0; assert_no_file "$SB/out/gpu.prom" "no fake zero for a GPU we cannot read"
}
test_no_gpu_removes_a_stale_file() { require_linux || return 0; mkdir -p "$SB/out"; echo old > "$SB/out/gpu.prom"; gm "$SB/out"; assert_rc 0; assert_no_file "$SB/out/gpu.prom"; }
test_a_card_without_the_counter_is_skipped() { require_linux || return 0; mkdir -p "$SB/sys/class/drm/card0/device"; echo 0x8086 > "$SB/sys/class/drm/card0/device/vendor"; gm "$SB/out"; assert_no_file "$SB/out/gpu.prom"; }
test_cpu_throttling_counts_the_package_once_and_each_core_once() {
  require_linux || return 0; mkdir -p "$SB/sys/class/drm"
  # two physical cores with two threads each: cpu0+cpu2 are siblings, cpu1+cpu3 are siblings
  cpu 0 "0,2" 7 7000 3 3000; cpu 1 "1,3" 7 7000 4 4500; cpu 2 "0,2" 7 7000 3 3000; cpu 3 "1,3" 6 7000 4 4500
  gm "$SB/out"; assert_rc 0; local f="$SB/out/cpu_throttle.prom"; assert_file "$f"
  assert_eq 7 "$(metric 'throttle_events_total{scope="package"}' "$f")" "package events (highest of the threads, not the sum)"
  assert_eq 7 "$(metric 'throttle_events_total{scope="core"}' "$f")" "core events: 3 + 4, each core counted once"
  assert_eq 7.000 "$(metric 'throttle_seconds_total{scope="package"}' "$f")"; assert_eq 7.500 "$(metric 'throttle_seconds_total{scope="core"}' "$f")" "core seconds: 3.0 + 4.5"
  assert_mode "$f" 644
}
test_no_throttle_counters_means_no_throttle_file() { require_linux || return 0; intel_gpu card0 10; gm "$SB/out"; assert_rc 0; assert_no_file "$SB/out/cpu_throttle.prom"; assert_file "$SB/out/gpu.prom"; }
test_a_cpu_without_a_sibling_list_still_counts() {
  require_linux || return 0; cpu 0 "0" 1 1000 2 2000; rm "$SB/sys/devices/system/cpu/cpu0/topology/thread_siblings_list"; gm "$SB/out"; assert_rc 0
  assert_eq 2 "$(metric 'throttle_events_total{scope="core"}' "$SB/out/cpu_throttle.prom")"
}
test_creates_the_output_folder_and_leaves_no_temp_files() {
  require_linux || return 0; intel_gpu card0 1000; cpu 0 "0" 1 1000 1 1000; gm "$SB/new/deep/out"; assert_rc 0; assert_dir "$SB/new/deep/out"
  assert_eq 0 "$(ls -A "$SB/new/deep/out" | grep -c '^\.')" "hidden temp files left behind"
}
test_the_default_output_folder_is_under_home() { require_linux || return 0; intel_gpu card0 1000; gm; assert_rc 0; assert_file "$HOME/homelab/monitoring/textfile/gpu.prom"; }
test_output_is_valid_prometheus_text() {
  require_linux || return 0; intel_gpu card0 1000; cpu 0 "0" 1 1000 1 1000; gm "$SB/out"; assert_rc 0
  local bad; bad=$(cat "$SB"/out/*.prom | grep -vE '^(#|$)' | grep -vE '^[a-z0-9_]+(\{[^}]*\})? [0-9.]+$' || true); assert_eq "" "$bad" "lines that are not 'name{labels} number'"
}
run_tests "$@"
