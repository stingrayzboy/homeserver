#!/usr/bin/env bash
# scripts/check.sh: the one-command health check. podman, curl and hostname are stand-ins; the script's logic is real.
. "$(dirname "$0")/lib.sh"
C="$REPO/scripts/check.sh"

# world RUNNING HEALTHY [port=code ...]: pretend that many containers run, that many are healthy, and what each web page answers
world() {
  export T_RUNNING="$1" T_HEALTHY="$2"; shift 2
  stub podman 'case "$*" in
    *"{{.Status}}"*) i=0; while [ "$i" -lt "$T_HEALTHY" ]; do echo "Up 3 hours (healthy)"; i=$((i+1)); done; j=0; while [ "$j" -lt $((T_RUNNING - T_HEALTHY)) ]; do echo "Up 3 hours"; j=$((j+1)); done ;;
    *"ps -q"*) i=0; while [ "$i" -lt "$T_RUNNING" ]; do echo "abc$i"; i=$((i+1)); done ;;
  esac'
  local kv; for kv in "$@"; do export "CODE_${kv%%=*}=${kv#*=}"; done
  stub curl 'url="${@: -1}"; port=${url#http://*:}; port=${port%%/*}; v="CODE_$port"; echo "${!v:-200}"'
  stub hostname 'echo "192.168.1.50 10.88.0.1"'
}

test_everything_up_exits_zero_with_the_urls() {
  world 13 11; run bash "$C"; assert_rc 0
  assert_out "13 running, 11 healthy"; assert_out "All good"; assert_out "http://192.168.1.50:8096"
  assert_out "Jellyfin"; assert_out "Immich"; assert_out "Nextcloud"; assert_out "Grafana"; assert_out "Prometheus"
}
test_each_web_page_is_asked_on_its_own_port_and_path() {
  world 13 11; run bash "$C"
  assert_called 'curl .*http://127.0.0.1:8096/health'; assert_called 'curl .*http://127.0.0.1:2283/api/server/ping'
  assert_called 'curl .*http://127.0.0.1:8081/status.php'; assert_called 'curl .*http://127.0.0.1:3000/api/health'
  assert_called 'curl .*http://127.0.0.1:9090/-/ready'
}
test_too_few_running_containers_fail() {
  world 12 11; run bash "$C"; assert_rc 1; assert_out "Not all up yet"; assert_not_out "All good"
}
test_too_few_healthy_containers_fail() {
  world 13 10; run bash "$C"; assert_rc 1; assert_out "Not all up yet"
}
test_more_than_expected_is_fine() {   # an optional unit switched on adds containers; that must not fail the check
  world 16 14; run bash "$C"; assert_rc 0
}
test_one_page_down_fails_and_names_it() {
  world 13 11 3000=503; run bash "$C"; assert_rc 1
  assert_out "NOT YET"; assert_out "503"; assert_out "Not all up yet"
  echo "$O" | grep -E 'Grafana' | grep -q 'NOT YET' || _fail "the line for Grafana should say NOT YET"
  echo "$O" | grep -E 'Jellyfin' | grep -q 'OK' || _fail "Jellyfin is up and should say OK"
}
test_a_page_that_does_not_answer_fails() {
  world 13 11 8081=000; run bash "$C"; assert_rc 1; assert_out "000"
}
test_every_page_down_fails_with_five_not_yet() {
  world 0 0 8096=000 2283=000 8081=000 3000=000 9090=000; run bash "$C"; assert_rc 1
  assert_eq 5 "$(grep -c 'NOT YET' "$OUT")" "pages reported down"
}
test_points_to_the_troubleshooting_advice_on_failure() {
  world 13 11 9090=502; run bash "$C"; assert_out "journalctl --user -u"
}
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- what it expects follows the enabled services (phase 2a) ----
test_the_default_message_still_names_thirteen_and_eleven_and_the_two_without_a_healthcheck() {
  world 13 11; run bash "$C"; assert_out "(expect 13 running, 11 healthy: loki and alloy have no healthcheck)"
}
test_a_smaller_set_is_judged_against_itself_and_only_its_web_pages_are_asked() {
  usercfg services 'SERVICES_ENABLED="immich-server"'; world 3 3; run bash "$C"; assert_rc 0; assert_out "(expect 3 running, 3 healthy)"; assert_out "Immich"; assert_out "All good. Open http://192.168.1.50:2283 (Immich)."
  assert_not_out "Jellyfin"; assert_not_out "Grafana"; assert_not_called 'curl .*:8096'; assert_not_called 'curl .*:3000'
  world 2 2; run bash "$C"; assert_rc 1; assert_out "Not all up yet"
}
test_a_set_without_any_web_page_checks_only_the_containers() {
  usercfg services 'SERVICES_ENABLED="loki alloy"'; world 2 0; run bash "$C"; assert_rc 0; assert_out "(expect 2 running, 0 healthy: loki and alloy have no healthcheck)"; assert_out "All good."; assert_not_called '^curl'
}
test_a_service_that_does_not_exist_is_refused() {
  usercfg services 'SERVICES_ENABLED="plex"'; world 13 11; run bash "$C"; assert_rc 1; assert_err 'SERVICES_ENABLED lists "plex"'
}

# ---- ports from the settings (phase 2b) ----
test_the_web_pages_are_asked_on_the_ports_in_the_settings() {
  usercfg network 'PORT_JELLYFIN=8920' 'PORT_GRAFANA=3300'; world 13 11; run bash "$C"; assert_rc 0
  assert_called 'curl .*http://127.0.0.1:8920/health'; assert_called 'curl .*http://127.0.0.1:3300/api/health'; assert_not_called 'curl .*:8096/'; assert_not_called 'curl .*:3000/'
  assert_out "port 8920"; assert_out "http://192.168.1.50:8920 (Jellyfin), :2283 (Immich), :8081 (Nextcloud), :3300 (Grafana)."
}
test_a_page_that_does_not_answer_on_the_new_port_fails() {
  usercfg network 'PORT_NEXTCLOUD=8443'; world 13 11 8443=502; run bash "$C"; assert_rc 1; assert_out "Nextcloud   port 8443  NOT YET (502)"
}
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- exposure (phase 3) ----
test_a_service_on_only_the_tailscale_address_is_asked_there() {
  stub tailscale 'echo 100.64.0.7'; usercfg network 'EXPOSE_GRAFANA=tailscale' 'EXPOSE_IMMICH=localhost'; world 13 11; run bash "$C"; assert_rc 0
  assert_called 'curl .*http://100.64.0.7:3000/api/health'; assert_called 'curl .*http://127.0.0.1:2283/api/server/ping'; assert_called 'curl .*http://127.0.0.1:8096/health'
}
run_tests "$@"
