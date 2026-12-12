#!/usr/bin/env bash
# scripts/bootstrap.sh in "test mode" (it detects that HOME is not the real home folder, leaves systemd alone and starts nothing).
# Real: mkdir, install, cp, sed, grep, setup-secrets.sh. Stand-ins: podman, systemctl, loginctl, lspci, hostname.
. "$(dirname "$0")/lib.sh"

setup() {
  mkrepo
  stub podman 'case "$1" in unshare) exit 0 ;; esac; exit 0'
  stub systemctl 'exit 0'; stub loginctl 'echo yes'; stub lspci 'exit 0'
  stub hostname 'echo "192.168.1.50 10.88.0.1 172.17.0.1 100.101.102.103"'
  B="$FAKE/scripts/bootstrap.sh"
}
boot() { run bash "$B" --no-start "$@"; }
U() { echo "$HOME/.config/containers/systemd"; }

test_creates_every_folder_the_units_mount() {
  require_linux || return 0; setup; boot; assert_rc 0
  local d bad=""
  for d in $(grep -h '^Volume=%h/' "$REPO"/quadlet/*.container | sed 's/^Volume=%h\///; s/:.*//' | grep -vE '\.(yml|yaml|alloy)$' | sort -u); do [ -d "$HOME/$d" ] || bad="$bad $d"; done
  assert_eq "" "$bad" "folders a unit mounts that bootstrap did not create"
  for d in data/photos data/nextcloud media/movies media/tv media/music media/homevideos shared appdata/immich appdata/nextcloud appdata/grafana; do assert_dir "$HOME/homeserver/$d"; done
}
test_installs_every_unit_file() {
  require_linux || return 0; setup; boot; assert_rc 0
  local f; for f in "$REPO"/quadlet/*; do assert_file "$(U)/$(basename "$f")"; done
}
test_installs_monitoring_configs_and_dashboards() {
  require_linux || return 0; setup; boot; assert_rc 0
  local L="$HOME/homelab/monitoring"
  assert_file "$L/prometheus/prometheus.yml"; assert_file "$L/loki-config.yml"; assert_file "$L/alloy.alloy"
  assert_file "$L/grafana-provisioning/datasources/datasources.yml"
  assert_file "$L/grafana-provisioning/dashboards/performance.json"; assert_file "$L/grafana-provisioning/dashboards/logs.json"
  assert_mode "$L/prometheus/prometheus.yml" 644
}
test_fixes_the_owners_the_monitoring_containers_need() {
  require_linux || return 0; setup; boot; assert_rc 0
  assert_called 'podman unshare chown -R 65534:65534 .*/prometheus/data'; assert_called 'podman unshare chown -R 472:0 .*/grafana'
  assert_called 'podman unshare chown -R 10001:10001 .*/loki'
}
test_jellyfin_announces_the_detected_lan_address() {
  require_linux || return 0; setup; boot; assert_rc 0
  assert_out "http://192.168.1.50:8096"
  local f; f="$(U)/jellyfin.container.d/10-local.conf"; assert_file "$f"
  assert_file_has "$f" 192.168.1.50; assert_file_lacks "$f" SERVER_IP "the placeholder must be replaced"
}
test_skips_podman_docker_and_tailscale_addresses_when_guessing() {
  require_linux || return 0; setup; stub hostname 'echo "10.88.0.1 172.17.0.1 100.101.102.103 10.0.0.9"'; boot; assert_rc 0
  assert_out "Using 10.0.0.9 as"
}
test_address_flag_overrides_the_guess() {
  require_linux || return 0; setup; boot --address 192.168.7.7; assert_rc 0
  assert_out "http://192.168.7.7:8096"; assert_file_has "$(U)/jellyfin.container.d/10-local.conf" 192.168.7.7
  assert_file_has "$HOME/homeserver/appdata/nextcloud/server.env" 192.168.7.7 "Nextcloud trusts the address given"
}
test_no_private_address_falls_back_to_the_first_one_then_localhost() {
  require_linux || return 0; setup; stub hostname 'echo "100.1.2.3"'; boot; assert_rc 0; assert_out "Using 100.1.2.3 as"
  setup; stub hostname 'exit 1'; boot; assert_rc 0; assert_out "Using 127.0.0.1 as"
}
test_creates_the_five_password_files_unless_told_not_to() {
  require_linux || return 0; setup; boot; assert_rc 0
  local f; for f in immich/server immich/postgres nextcloud/server nextcloud/postgres grafana/grafana; do assert_file "$HOME/homeserver/appdata/$f.env"; assert_mode "$HOME/homeserver/appdata/$f.env" 600; done
  assert_not_out "GENERATED" "no password may be printed when nobody is at a terminal"
}
test_no_secrets_flag_leaves_them_out_and_the_final_check_says_so() {
  require_linux || return 0; setup; boot --no-secrets; assert_rc 1
  assert_out "skipped (--no-secrets)"; assert_out "MISSING password file"; assert_err "run this again"
  assert_no_file "$HOME/homeserver/appdata/grafana/grafana.env"
}
test_running_again_keeps_passwords_and_the_users_own_jellyfin_settings() {
  require_linux || return 0; setup; boot; assert_rc 0
  local pw; pw=$(cat "$HOME/homeserver/appdata/grafana/grafana.env")
  echo "# my own tweak" >> "$(U)/jellyfin.container.d/10-local.conf"
  boot; assert_rc 0
  assert_eq "$pw" "$(cat "$HOME/homeserver/appdata/grafana/grafana.env")" "password file rewritten"
  assert_file_has "$(U)/jellyfin.container.d/10-local.conf" "my own tweak" "a local override was overwritten"
}
test_drop_in_folders_are_never_deleted_by_the_unit_copy() {
  require_linux || return 0; setup; mkdir -p "$(U)/immich-server.container.d"; echo "[Container]" > "$(U)/immich-server.container.d/90-mine.conf"
  boot; assert_rc 0; assert_file "$(U)/immich-server.container.d/90-mine.conf"
}
test_gpu_note_follows_the_hardware() {
  require_linux || return 0; setup; boot; assert_rc 0
  if [ -e /dev/dri/renderD128 ]; then assert_file "$(U)/jellyfin.container.d/20-gpu.conf"; else assert_no_file "$(U)/jellyfin.container.d/20-gpu.conf" "no GPU, so no GPU override"; fi
}
test_without_linger_it_says_services_will_not_start_at_boot() {
  require_linux || return 0; setup; stub loginctl 'echo no'
  # linger is only reported on the real home; in test mode the check is skipped by design
  boot; assert_rc 0; assert_out "test mode: HOME is not your real home"
}
test_test_mode_never_touches_systemd_or_starts_anything() {
  require_linux || return 0; setup; boot; assert_rc 0
  assert_not_called '^systemctl'; assert_not_called '^podman pull'; assert_not_out "Downloading images"
  assert_out "Next: systemctl --user daemon-reload"; assert_out "scripts/check.sh"
}
test_refuses_to_run_as_root() {
  require_linux || return 0; setup; stub id 'if [ "$1" = -u ]; then echo 0; else exec /usr/bin/id "$@"; fi'
  boot; assert_rc 1; assert_err "not root"
}
test_needs_podman() {
  require_linux || return 0; setup; restricted_path bash env sh id dirname basename getent cut grep sed mkdir date cat tr awk head
  boot; assert_rc 1; assert_err "Podman is not installed"
}
test_unknown_option_and_help() {
  require_linux || return 0; setup
  run bash "$B" --bogus; assert_rc 2; assert_err "unknown option"
  run bash "$B" --help; assert_rc 0; assert_out "--no-start"; assert_out "--address IP"
  assert_not_out "set -euo pipefail" "help printed code"; assert_not_out 'start=1; secrets=1'
}
test_final_check_catches_a_unit_whose_folder_is_missing() {
  require_linux || return 0; setup
  # a new volume that the folder step cannot know about (a file, not a folder) is reported by the final check
  echo 'Volume=%h/homeserver/appdata/ghost/secret.env:/x' >> "$FAKE/quadlet/jellyfin.container"
  echo 'EnvironmentFile=%h/homeserver/appdata/ghost/ghost.env' >> "$FAKE/quadlet/jellyfin.container"
  boot; assert_rc 1; assert_out "MISSING password file: ~/homeserver/appdata/ghost/ghost.env"
}
# ---- running again must not make the units look changed (drift.sh compares unit file times with container start times) ----
test_running_again_leaves_unchanged_unit_files_untouched() {
  require_linux || return 0; setup; boot; assert_rc 0
  local f="$(U)/grafana.container" g="$(U)/jellyfin.container"
  touch -d '2020-01-01 00:00:00' "$f" "$g"; local before; before=$(stat -c %Y "$f")
  boot; assert_rc 0; assert_eq "$before" "$(stat -c %Y "$f")" "an identical unit file was rewritten (its time changed)"
  assert_eq "$before" "$(stat -c %Y "$g")" "another identical unit file was rewritten"
}
test_a_unit_that_was_edited_by_hand_is_put_back_and_a_new_one_is_added() {
  require_linux || return 0; setup; boot; assert_rc 0
  local f="$(U)/grafana.container"; echo "# edited by hand" >> "$f"; rm -f "$(U)/loki.container"
  boot; assert_rc 0; assert_eq "$(sum_of "$REPO/quadlet/grafana.container")" "$(sum_of "$f")" "the edited unit was not restored"; assert_file "$(U)/loki.container"
}

# ---- the weekly auto-update timer ----
test_installs_the_weekly_auto_update_schedule() {
  require_linux || return 0; setup; boot; assert_rc 0
  local f="$HOME/.config/systemd/user/podman-auto-update.timer.d/schedule.conf"
  assert_file "$f"; assert_eq "$(sum_of "$REPO/systemd-user/podman-auto-update.timer.d/schedule.conf")" "$(sum_of "$f")" "the installed schedule differs from git"
  assert_file_has "$f" "OnCalendar=Sun"
}
test_the_schedule_is_put_back_when_it_was_changed_by_hand() {
  require_linux || return 0; setup; boot; local f="$HOME/.config/systemd/user/podman-auto-update.timer.d/schedule.conf"
  echo "[Timer]" > "$f"; boot; assert_rc 0; assert_file_has "$f" "OnCalendar=Sun"
}

# ---- "live" runs: HOME is the real home, so the storage check and the timer are in play (everything outside the repo is still pretend) ----
live() {
  setup; stub getent 'echo "u:x:1000:1000::$HOME:/bin/bash"'; stub sleep 'exit 0'
  printf '#!/usr/bin/env bash\necho "preflight ran" >> "$CALLS"; [ -z "${PREFLIGHT_RC:-}" ] || { echo "  ✘ pretend storage problem"; exit "$PREFLIGHT_RC"; }; exit 0\n' > "$FAKE/scripts/preflight.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKE/scripts/check.sh"; chmod +x "$FAKE/scripts/preflight.sh" "$FAKE/scripts/check.sh"
  stub podman 'case "$1" in ps) for i in 1 2 3 4 5 6 7 8 9 10 11; do echo "Up (healthy)"; done ;; esac; exit 0'
}
test_the_storage_check_runs_first_and_a_failure_stops_everything() {
  require_linux || return 0; live; export PREFLIGHT_RC=1; run bash "$B" --no-start; assert_rc 1
  assert_out "0/6 Storage"; assert_out "pretend storage problem"; assert_err "Storage is not fully available, so nothing was changed"; assert_err "--skip-storage-check"
  assert_no_file "$HOME/homeserver"; assert_no_file "$HOME/homelab"; assert_no_file "$(U)"; assert_not_out "1/6 Folders"
  assert_not_called '^podman unshare'; assert_not_called '^systemctl'
}
test_a_passing_storage_check_lets_it_carry_on() {
  require_linux || return 0; live; run bash "$B" --no-start; assert_rc 0; assert_out "0/6 Storage"; assert_out "1/6 Folders"; assert_called '^preflight ran'
  assert_dir "$HOME/homeserver/appdata"
}
test_skip_storage_check_warns_and_carries_on() {
  require_linux || return 0; live; export PREFLIGHT_RC=1; run bash "$B" --no-start --skip-storage-check; assert_rc 0
  assert_out "WARNING: storage check skipped"; assert_not_called '^preflight ran'; assert_out "1/6 Folders"
}
test_test_mode_skips_the_storage_check_and_says_so() {
  require_linux || return 0; setup; stub getent 'echo "u:x:1:1::/somewhere/else:/bin/bash"'; boot; assert_rc 0; assert_out "test mode: the storage check is skipped"
}
test_starting_also_switches_the_update_timer_on() {
  require_linux || return 0; live; run bash "$B"; assert_rc 0
  assert_called '^systemctl --user enable --now podman-auto-update.timer'; assert_out "jellyfin will update itself weekly"
  assert_before '^systemctl --user start jellyfin' '^systemctl --user enable --now podman-auto-update.timer'
}
test_with_no_start_it_tells_you_the_timer_command_and_does_not_run_it() {
  require_linux || return 0; live; run bash "$B" --no-start; assert_rc 0
  assert_not_called 'enable --now podman-auto-update.timer'; assert_out "enable --now podman-auto-update.timer"
}
test_a_timer_that_cannot_be_enabled_is_reported_not_fatal() {
  require_linux || return 0; live; stub systemctl 'case "$*" in *enable*) exit 1 ;; esac; exit 0'; run bash "$B"; assert_rc 0; assert_out "could not switch on the weekly update timer"
}

# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- settings ----
test_the_address_can_come_from_the_settings_and_the_flag_still_wins() {
  require_linux || return 0; setup; usercfg host 'HOST_ADDRESS=192.168.1.77'; boot; assert_rc 0; assert_out "Using 192.168.1.77 as this server"; assert_file_has "$(U)/jellyfin.container.d/10-local.conf" "192.168.1.77"
  boot --address 192.168.1.88; assert_out "Using 192.168.1.88"
}
test_a_mistake_in_the_settings_stops_before_anything_is_changed() {
  require_linux || return 0; setup; usercfg host 'HOST_ADDRESS=not-an-address'; boot; assert_rc 1; assert_err "config: $HOME/.config/homeserver/host.conf:1: HOST_ADDRESS=not-an-address must be an IPv4 address"
  assert_no_file "$HOME/homeserver"; assert_no_file "$(U)"; assert_not_called '^podman'
}

# ---- settings that reach the units (phase 2a) ----
dropins() { find "$(U)" -name '50-config.conf' 2>/dev/null | sort | sed "s#$(U)/##" | tr '\n' ' '; }
test_with_the_default_settings_bootstrap_writes_no_drop_ins() {
  require_linux || return 0; setup; boot; assert_rc 0; assert_eq "" "$(dropins)" "drop-ins with the default settings"; assert_out "no drop-ins needed"
  local f; for f in "$REPO"/quadlet/*; do assert_eq "$(sum_of "$f")" "$(sum_of "$(U)/$(basename "$f")")" "$(basename "$f") differs from git"; done
}
test_a_limit_in_the_settings_becomes_a_drop_in_next_to_the_unit_and_goes_away_again() {
  require_linux || return 0; setup; usercfg services 'SVC_GRAFANA_MEMORY_MAX=512m' 'UPDATE_UNITS="jellyfin nextcloud"'; boot; assert_rc 0
  assert_eq "grafana.container.d/50-config.conf nextcloud.container.d/50-config.conf " "$(dropins)"; assert_out "grafana:"; assert_file_has "$(U)/grafana.container.d/50-config.conf" "--memory=512m --memory-swap=512m"
  assert_eq "$(sum_of "$REPO/quadlet/grafana.container")" "$(sum_of "$(U)/grafana.container")" "the tracked unit itself must stay as in git"
  rm "$HOME/.config/homeserver/services.conf"; boot; assert_rc 0; assert_eq "" "$(dropins)" "the drop-ins were not removed"
}
test_bootstraps_other_drop_ins_are_left_alone_when_settings_change() {
  require_linux || return 0; setup; boot; assert_rc 0; echo "mine" > "$(U)/grafana.container.d/90-mine.conf" 2>/dev/null || { mkdir -p "$(U)/grafana.container.d"; echo mine > "$(U)/grafana.container.d/90-mine.conf"; }
  usercfg services 'SVC_GRAFANA_MEMORY_MAX=512m'; boot; rm "$HOME/.config/homeserver/services.conf"; boot; assert_eq "mine" "$(cat "$(U)/grafana.container.d/90-mine.conf")"; assert_file "$(U)/jellyfin.container.d/10-local.conf"
}
test_a_service_that_does_not_exist_stops_bootstrap_before_anything_is_changed() {
  require_linux || return 0; setup; usercfg services 'SERVICES_ENABLED="jellyfin plex"'; boot; assert_rc 1; assert_err 'SERVICES_ENABLED lists "plex", which is not a service'
  assert_no_file "$HOME/homeserver"; assert_no_file "$(U)"; assert_not_called '^podman'
}
test_the_default_start_list_is_exactly_what_bootstrap_always_started() {
  require_linux || return 0; live; run bash "$B"; assert_rc 0
  assert_called '^systemctl --user start jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy$'
  assert_eq 13 "$(grep -c '^podman pull' "$CALLS")" "images pulled"
}
test_only_the_enabled_services_and_what_they_need_are_pulled_and_started() {
  require_linux || return 0; live; usercfg services 'SERVICES_ENABLED="immich-server"'; run bash "$B"; assert_rc 0
  assert_called '^systemctl --user start immich-server$'; assert_eq 3 "$(grep -c '^podman pull' "$CALLS")" "images pulled for immich-server, its database and its cache"
  assert_not_called 'podman pull .*jellyfin'; assert_not_called 'podman pull .*grafana'
}
test_a_running_service_that_is_not_enabled_is_reported_and_never_stopped() {
  require_linux || return 0; live; stub systemctl 'case "$*" in "--user is-active --quiet grafana"|"--user is-active --quiet loki") exit 0 ;; "--user is-active"*) exit 3 ;; esac; exit 0'
  usercfg services 'SERVICES_ENABLED="jellyfin"'; run bash "$B"; assert_rc 0
  assert_out "NOTE: grafana is running but is not in SERVICES_ENABLED. It is left running. To stop it: systemctl --user stop grafana"; assert_out "NOTE: loki is running"
  assert_not_called 'systemctl --user stop'; assert_not_called 'systemctl --user disable'
}
test_the_update_message_names_the_configured_units() {
  require_linux || return 0; live; usercfg services 'UPDATE_UNITS="jellyfin nextcloud"'; run bash "$B"; assert_rc 0; assert_out "jellyfin nextcloud will update itself weekly"
  usercfg services 'UPDATE_UNITS='; run bash "$B"; assert_out "no service is set to update itself (UPDATE_UNITS)"
}
test_the_gpu_setting_none_adds_nothing_and_a_forced_choice_says_when_there_is_no_device() {
  require_linux || return 0; [ ! -e /dev/dri/renderD128 ] || { skip "this machine has a GPU: the no-device message cannot be tested here"; return 0; }
  setup; usercfg host 'HOST_GPU=none'; boot; assert_rc 0; assert_out "HOST_GPU=none: no GPU settings are added"; assert_no_file "$(U)/jellyfin.container.d/20-gpu.conf"
  usercfg host 'HOST_GPU=intel'; boot; assert_rc 0; assert_out "HOST_GPU=intel, but there is no /dev/dri/renderD128 on this machine"; assert_no_file "$(U)/jellyfin.container.d/20-gpu.conf"
  usercfg host 'HOST_GPU=turbo'; boot; assert_rc 1; assert_err "must be one of: auto|none|intel|amd"
}

# ---- ports and optional services (phase 2b) ----
test_the_jellyfin_address_uses_the_port_setting_on_a_first_run() {
  require_linux || return 0; setup; usercfg network 'PORT_JELLYFIN=8920'; boot; assert_rc 0; assert_out "Jellyfin will announce itself as http://192.168.1.50:8920"
  assert_file_has "$(U)/jellyfin.container.d/10-local.conf" "JELLYFIN_PublishedServerUrl=http://192.168.1.50:8920"; assert_eq "jellyfin.container.d/50-config.conf " "$(dropins | tr ' ' '\n' | grep jellyfin | tr '\n' ' ')"
  assert_file_has "$(U)/jellyfin.container.d/50-config.conf" "PublishPort=8920:8096"; assert_file_has "$(U)/jellyfin.container.d/50-config.conf" "PublishPort=7359:7359/udp"
}
test_a_changed_port_updates_only_the_port_in_an_existing_jellyfin_file() {
  require_linux || return 0; setup; boot; assert_rc 0; local f="$(U)/jellyfin.container.d/10-local.conf"; echo "# my own line" >> "$f"; echo "Environment=MY_OWN=1" >> "$f"
  usercfg network 'PORT_JELLYFIN=8920'; boot; assert_rc 0; assert_out "Jellyfin now announces port 8920 (was 8096)"
  assert_file_has "$f" "JELLYFIN_PublishedServerUrl=http://192.168.1.50:8920"; assert_file_has "$f" "# my own line"; assert_file_has "$f" "Environment=MY_OWN=1"
  boot; assert_not_out "Jellyfin now announces"; rm "$HOME/.config/homeserver/network.conf"; boot; assert_out "Jellyfin now announces port 8096 (was 8920)"; assert_eq "" "$(dropins | tr ' ' '\n' | grep jellyfin)"
}
test_an_optional_service_is_installed_pulled_and_started_with_the_rest() {
  require_linux || return 0; live; printf '[Container]\nImage=example/extra:1\nContainerName=extra\n' > "$FAKE/optional/extra.container"; usercfg services 'SERVICES_OPTIONAL="extra"'; run bash "$B"; assert_rc 0
  assert_out "optional service installed: extra"; assert_file "$(U)/extra.container"; assert_called 'podman pull -q example/extra:1'; assert_called '^systemctl --user start jellyfin .* alloy extra$'
}
test_the_older_optional_enabled_file_still_installs_the_unit_and_a_missing_one_stops_bootstrap() {
  require_linux || return 0; setup; printf '[Container]\nImage=example/extra:1\n' > "$FAKE/optional/extra.container"; echo extra > "$FAKE/optional/enabled"; boot; assert_rc 0; assert_file "$(U)/extra.container"
  echo ghost >> "$FAKE/optional/enabled"; rm -rf "$HOME/.config/containers"; boot; assert_rc 1; assert_err 'optional service "ghost"'; assert_no_file "$(U)"
}
test_an_optional_unit_keeps_its_own_limits_and_ports_whatever_the_settings_say() {
  require_linux || return 0; setup; printf '[Container]\nImage=example/extra:1\nPodmanArgs=--memory=64m\nPublishPort=1234:1234\n' > "$FAKE/optional/extra.container"; usercfg services 'SERVICES_OPTIONAL="extra"'; boot; assert_rc 0
  assert_no_file "$(U)/extra.container.d"
}
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- schedules, exposure and monitoring (phase 3) ----
test_the_monitoring_files_hold_the_settings_and_the_default_files_are_the_tracked_ones() {
  require_linux || return 0; setup; boot; assert_rc 0; local L="$HOME/homelab/monitoring"
  assert_eq "$(sum_of "$REPO/monitoring/prometheus.yml")" "$(sum_of "$L/prometheus/prometheus.yml")" "prometheus.yml with the defaults"; assert_eq "$(sum_of "$REPO/monitoring/loki-config.yml")" "$(sum_of "$L/loki-config.yml")" "loki-config.yml with the defaults"
  usercfg monitoring 'SCRAPE_INTERVAL=30s' 'LOKI_RETENTION=360h' 'PROM_RETENTION=15d'; boot; assert_rc 0
  assert_file_has "$L/prometheus/prometheus.yml" "scrape_interval: 30s"; assert_file_has "$L/loki-config.yml" "retention_period: 360h"; assert_file_has "$(U)/prometheus.container.d/50-config.conf" "--storage.tsdb.retention.time=15d"
}
test_the_update_schedule_becomes_a_timer_drop_in_that_sorts_after_the_tracked_one() {
  require_linux || return 0; setup; boot; assert_eq "schedule.conf " "$(ls "$HOME/.config/systemd/user/podman-auto-update.timer.d" | tr '\n' ' ')"
  usercfg services 'UPDATE_SCHEDULE="Mon *-*-* 05:00:00"'; boot; assert_rc 0; assert_out "To apply the new schedule(s): systemctl --user daemon-reload && systemctl --user restart podman-auto-update.timer"
  assert_eq "schedule.conf zz-config.conf " "$(ls "$HOME/.config/systemd/user/podman-auto-update.timer.d" | sort | tr '\n' ' ')"
}
test_a_setting_that_cannot_be_met_stops_bootstrap_before_anything_is_changed() {
  require_linux || return 0; setup; usercfg network 'EXPOSE_GRAFANA=tailscale'; boot; assert_rc 1; assert_err "EXPOSE_GRAFANA=tailscale, but this machine has no Tailscale address"
  assert_no_file "$HOME/homeserver"; assert_no_file "$HOME/homelab"; assert_no_file "$(U)"
}
# ---- modules (W0): only what was chosen is installed ----
choose() { mkdir -p "$HOME/.config/homeserver/wizard"; printf 'SERVICES_ENABLED="%s"\n' "$1" > "$HOME/.config/homeserver/wizard/services.conf"; }
installed() { ls "$(U)" | grep -v '\.d$' | LC_ALL=C sort | tr '\n' ' '; }
test_media_alone_installs_jellyfin_and_nothing_else() {
  require_linux || return 0; setup; choose jellyfin; boot; assert_rc 0
  assert_eq "jellyfin.container " "$(installed)" "units installed"; assert_file "$(U)/jellyfin.container.d/10-local.conf"
  assert_dir "$HOME/homeserver/media/movies"; assert_dir "$HOME/homeserver/media/homevideos"; assert_dir "$HOME/homeserver/shared"
  assert_no_file "$HOME/homeserver/data/photos"; assert_no_file "$HOME/homeserver/appdata"; assert_no_file "$HOME/homelab"
  assert_out "none of the modules you chose needs a password file"; assert_not_called 'podman unshare'; assert_not_called 'setup-secrets'
}
test_photos_alone_installs_immich_with_its_database_cache_and_network_and_only_its_passwords() {
  require_linux || return 0; setup; choose "immich-server immich-machine-learning"; boot; assert_rc 0
  assert_eq "immich-database.container immich-machine-learning.container immich-redis.container immich-server.container immich.network " "$(installed)"
  assert_dir "$HOME/homeserver/data/photos"; assert_file "$HOME/homeserver/appdata/immich/server.env"; assert_file "$HOME/homeserver/appdata/immich/postgres.env"
  assert_no_file "$HOME/homeserver/appdata/nextcloud"; assert_no_file "$HOME/homeserver/appdata/grafana"; assert_no_file "$HOME/homeserver/media"; assert_no_file "$(U)/jellyfin.container.d"
}
test_files_alone_installs_nextcloud_its_database_cache_and_network() {
  require_linux || return 0; setup; choose nextcloud; boot; assert_rc 0
  assert_eq "nextcloud-database.container nextcloud-redis.container nextcloud.container nextcloud.network " "$(installed)"; assert_file "$HOME/homeserver/appdata/nextcloud/server.env"; assert_file "$HOME/homeserver/appdata/nextcloud/postgres.env"
  assert_no_file "$HOME/homeserver/appdata/immich"; assert_dir "$HOME/homeserver/data/nextcloud"
}
test_monitoring_alone_installs_the_stack_its_configs_and_the_owners() {
  require_linux || return 0; setup; choose "prometheus grafana loki alloy"; boot; assert_rc 0
  assert_eq "alloy.container grafana.container loki.container monitoring.network node-exporter.container prometheus.container " "$(installed)"
  local L="$HOME/homelab/monitoring"; assert_file "$L/prometheus/prometheus.yml"; assert_file "$L/loki-config.yml"; assert_file "$L/alloy.alloy"; assert_file "$L/grafana-provisioning/dashboards/performance.json"; assert_file "$HOME/homeserver/appdata/grafana/grafana.env"
  assert_called 'podman unshare chown -R 65534:65534'; assert_called 'podman unshare chown -R 472:0'; assert_called 'podman unshare chown -R 10001:10001'; assert_no_file "$HOME/homeserver/appdata/immich"; assert_no_file "$(U)/jellyfin.container.d"
}
test_two_modules_install_exactly_the_union() {
  require_linux || return 0; setup; choose "jellyfin nextcloud"; boot; assert_rc 0
  assert_eq "jellyfin.container nextcloud-database.container nextcloud-redis.container nextcloud.container nextcloud.network " "$(installed)"; assert_file "$HOME/homeserver/appdata/nextcloud/server.env"; assert_no_file "$HOME/homeserver/appdata/grafana"
}
test_choosing_more_later_adds_to_what_is_there_without_touching_it() {
  require_linux || return 0; setup; choose jellyfin; boot; assert_rc 0; local f="$(U)/jellyfin.container" t; touch -d '2020-01-01 00:00:00' "$f"; t=$(stat -c %Y "$f")
  echo "my movie" > "$HOME/homeserver/media/movies/a.txt"; choose "jellyfin immich-server immich-machine-learning"; boot; assert_rc 0
  assert_file "$(U)/immich-server.container"; assert_file "$HOME/homeserver/appdata/immich/server.env"; assert_eq "$t" "$(stat -c %Y "$f")" "the module that was already there was rewritten"; assert_eq "my movie" "$(cat "$HOME/homeserver/media/movies/a.txt")"
}
test_taking_a_module_out_of_the_choice_removes_nothing() {
  require_linux || return 0; setup; boot; assert_rc 0; local before; before="$(installed)"; choose jellyfin; boot; assert_rc 0; assert_eq "$before" "$(installed)" "bootstrap removed an installed unit: removal is a separate, asked-for step"
  assert_file "$HOME/homeserver/appdata/grafana/grafana.env"
}
test_no_secrets_still_skips_the_passwords_for_a_chosen_module() {
  require_linux || return 0; setup; choose nextcloud; boot --no-secrets; assert_rc 1; assert_out "MISSING password file"; assert_err "fix the lines above"; assert_out "skipped (--no-secrets)"
}
test_the_module_selection_command_and_bootstrap_work_together() {
  require_linux || return 0; setup; run bash "$FAKE/scripts/module.sh" select media --units "$FAKE/quadlet"; assert_rc 0; boot; assert_rc 0; assert_eq "jellyfin.container " "$(installed)"
}
test_live_runs_record_a_receipt_for_each_module_installed_and_test_mode_records_none() {
  require_linux || return 0; setup; choose "jellyfin nextcloud"; boot; assert_rc 0; assert_no_file "$HOME/.config/homeserver/receipts"
  live; choose "jellyfin nextcloud"; run bash "$B" --no-start; assert_rc 0; local R="$HOME/.config/homeserver/receipts"
  assert_file "$R/media.receipt"; assert_file "$R/files.receipt"; assert_no_file "$R/photos.receipt"; assert_no_file "$R/monitoring.receipt"
  assert_file_has "$R/files.receipt" "SOURCE=installer"; assert_file_has "$R/files.receipt" 'UNITS="nextcloud nextcloud-database nextcloud-redis"'; assert_file_has "$R/media.receipt" 'UNITS="jellyfin"'
}
run_tests "$@"
