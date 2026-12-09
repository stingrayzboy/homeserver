#!/usr/bin/env bash
# The three small /bin/sh scripts that run on the TV box at boot: display-connected, wait-for-jellyfin and run-kodi.
. "$(dirname "$0")/lib.sh"
K="$REPO/host/kodi"

drm() { mkdir -p "$SB/drm/$1"; echo "$2" > "$SB/drm/$1/status"; export KODI_DRM_DIR="$SB/drm"; }

test_display_connected_is_yes_when_a_connector_says_connected() { drm card0-HDMI-A-1 connected; run sh "$K/display-connected"; assert_rc 0; }
test_display_connected_is_no_when_everything_is_disconnected() { drm card0-HDMI-A-1 disconnected; drm card0-DP-1 disconnected; run sh "$K/display-connected"; assert_rc 1; }
test_display_connected_finds_one_connected_among_several() { drm card0-DP-1 disconnected; drm card0-HDMI-A-1 disconnected; drm card1-HDMI-A-2 connected; run sh "$K/display-connected"; assert_rc 0; }
test_display_connected_is_no_with_no_connectors_at_all() { mkdir -p "$SB/drm"; export KODI_DRM_DIR="$SB/drm"; run sh "$K/display-connected"; assert_rc 1; }
test_display_connected_ignores_an_unknown_state() { drm card0-HDMI-A-1 unknown; run sh "$K/display-connected"; assert_rc 1; }
test_display_connected_is_silent() { drm card0-HDMI-A-1 connected; run sh "$K/display-connected"; assert_eq "" "$O$E"; }
test_display_connected_uses_the_real_drm_folder_by_default() { grep -q '/sys/class/drm' "$K/display-connected" || _fail "default folder changed"; }

test_wait_for_jellyfin_returns_at_once_when_it_answers() {
  stub curl 'exit 0'; stub sleep 'exit 0'; run sh "$K/wait-for-jellyfin"; assert_rc 0; assert_out "Jellyfin is up"; assert_not_called '^sleep'
  assert_called 'curl -fsS -m 3 -o /dev/null http://127.0.0.1:8096/health'
}
test_wait_for_jellyfin_polls_then_succeeds() {
  stub curl 'n=$(cat "$SB/n" 2>/dev/null || echo 0); echo $((n+1)) > "$SB/n"; [ "$n" -ge 4 ]'; stub sleep 'exit 0'
  run sh "$K/wait-for-jellyfin"; assert_rc 0; assert_out "Jellyfin is up"; assert_eq 5 "$(grep -c '^curl' "$CALLS")" "attempts"; assert_eq 4 "$(grep -c '^sleep 5' "$CALLS")" "pauses"
}
test_wait_for_jellyfin_gives_up_after_three_minutes_but_never_fails() {
  stub curl 'exit 7'; stub sleep 'exit 0'; run sh "$K/wait-for-jellyfin"; assert_rc 0; assert_out "did not answer within 3 minutes; starting Kodi anyway"
  assert_eq 36 "$(grep -c '^curl' "$CALLS")" "attempts (36 x 5 s = 3 minutes)"
}
test_wait_for_jellyfin_url_can_be_overridden() { stub curl 'exit 0'; export JELLYFIN_URL=http://example.test:9999; run sh "$K/wait-for-jellyfin"; assert_called 'http://example.test:9999/health'; }

# run-kodi has absolute paths for the installed layout; test a copy that points at stand-ins
rk_setup() {
  mkdir -p "$SB/lib"
  sed "s#^here=/usr/local/lib/kodi-appliance#here=$SB/lib#; s#exec /usr/bin/xinit#exec $SB/bin/xinit#" "$K/run-kodi" > "$SB/run-kodi"
  printf '#!/bin/sh\necho display-connected >> "$CALLS"\nn=$(cat "$SB/dc" 2>/dev/null || echo 0); echo $((n+1)) > "$SB/dc"\n[ "$n" -ge "${SCREEN_AFTER:-0}" ]\n' > "$SB/lib/display-connected"
  printf '#!/bin/sh\necho wait-for-jellyfin >> "$CALLS"\n' > "$SB/lib/wait-for-jellyfin"; chmod +x "$SB/lib/"*
  stub sleep 'exit 0'; stub sudo 'exit 0'; stub xinit 'exit 0'
}
test_run_kodi_with_a_screen_starts_x_with_kodi_on_vt7() {
  rk_setup; run sh "$SB/run-kodi"; assert_rc 0
  assert_called 'xinit /usr/bin/kodi-standalone -- :0 vt7 -nolisten tcp -quiet'; assert_not_out "waiting for one"
}
test_run_kodi_switches_to_the_kodi_console_after_the_wait_and_before_x() {
  rk_setup; run sh "$SB/run-kodi"; assert_called 'sudo -n /usr/bin/chvt 7'; assert_before 'wait-for-jellyfin' 'chvt 7'; assert_before 'chvt 7' '^xinit'
}
test_run_kodi_waits_quietly_for_a_screen_and_does_not_exit() {
  rk_setup; export SCREEN_AFTER=3; run sh "$SB/run-kodi"; assert_rc 0
  assert_eq 1 "$(grep -c 'no screen connected; waiting for one' "$SB/out.txt")" "the waiting message must print once, not every poll"
  assert_out "screen connected"; assert_called 'sleep 3'; assert_before 'display-connected' '^xinit'; assert_eq 4 "$(grep -c '^display-connected' "$CALLS")" "polls"
}
test_run_kodi_starts_nothing_until_a_screen_exists() { rk_setup; export SCREEN_AFTER=2; run sh "$SB/run-kodi"; assert_before 'display-connected' 'wait-for-jellyfin'; }
test_run_kodi_a_failed_console_switch_does_not_stop_it() { rk_setup; stub sudo 'exit 1'; run sh "$SB/run-kodi"; assert_rc 0; assert_called '^xinit'; }
test_run_kodi_passes_extra_x_arguments_from_the_defaults_file() {
  rk_setup; export KODI_X_ARGS="-config /etc/kodi-appliance/xorg-vm-dummy.conf"; run sh "$SB/run-kodi"; assert_called 'quiet -config /etc/kodi-appliance/xorg-vm-dummy.conf'
}
test_the_service_file_loads_the_defaults_so_kodi_x_args_reaches_run_kodi() {
  assert_file_has "$K/kodi-appliance.service" 'EnvironmentFile=-/etc/default/kodi-appliance'
}
run_tests "$@"
