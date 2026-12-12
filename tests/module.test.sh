#!/usr/bin/env bash
# scripts/module.sh: list, status, adopt, receipt and select. The real manifests, units and loader; systemctl and dpkg-query are stand-ins that answer from files.
. "$(dirname "$0")/lib.sh"

setup() { mkrepo; M="$FAKE/scripts/module.sh"; UD="$SB/units"; mkdir -p "$UD"; : > "$SB/active"; : > "$SB/pkgs"
  stub systemctl 'u="${@: -1}"; case "$*" in *is-active*) grep -qxF "$u" "$SB/active"; exit $? ;; esac; exit 0'
  stub dpkg-query 'p="${@: -1}"; if grep -qxF "$p" "$SB/pkgs"; then printf "install ok installed"; exit 0; fi; exit 1'; }
mod() { run bash "$M" "$@" --units "$FAKE/quadlet" --installed "$UD"; }
have() { local u; for u in "$@"; do cp "$FAKE/quadlet/$u.container" "$UD/"; echo "$u.service" >> "$SB/active"; done; }
all_units() { have jellyfin immich-server immich-machine-learning immich-database immich-redis nextcloud nextcloud-database nextcloud-redis prometheus node-exporter grafana loki alloy; }
DEFAULT="jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy"
RC_DIR() { echo "$HOME/.config/homeserver/receipts"; }

test_list_describes_every_module_in_plain_words() {
  setup; mod list; assert_rc 0; assert_out "Stream my movies and music"; assert_out "Jellyfin: your own Netflix"; assert_out "Back up my family's photos"; assert_out "Replace Google Drive"
  assert_out "Be the box under my TV"; assert_out "needs: media"; assert_out "Reach my server when I am away"; assert_out "about 1024 MB of memory"
}
test_status_on_a_clean_machine_says_nothing_is_installed_and_what_would_be() {
  setup; mod status; assert_rc 0; assert_out "Modules on this server"; assert_not_out "running"; assert_not_out "stopped"; assert_out "Installing next (SERVICES_ENABLED): $DEFAULT"
  assert_eq 9 "$(printf '%s\n' "$O" | grep -c '^  [a-z]* .*absent')" "every module absent"
}
test_status_on_a_server_built_the_readme_way_shows_four_running_modules() {
  setup; all_units; mod status; assert_rc 0
  for m in media photos files monitoring; do assert_eq 1 "$(printf '%s\n' "$O" | grep -c "^  $m .* running")" "$m running"; done
  assert_eq 5 "$(printf '%s\n' "$O" | grep -c ' absent ')" "the five system modules are not installed"; assert_not_out "not in SERVICES_ENABLED"
}
test_a_partly_installed_module_says_which_unit_is_missing_or_stopped() {
  setup; have immich-server; mod status; assert_out "partial"; assert_out "immich-machine-learning: not installed"
  cp "$FAKE/quadlet/immich-machine-learning.container" "$UD/"; mod status; assert_out "immich-machine-learning: installed but not running"
}
test_a_stopped_module_is_reported_as_stopped() { setup; cp "$FAKE/quadlet/jellyfin.container" "$UD/"; mod status; assert_eq 1 "$(printf '%s\n' "$O" | grep -c '^  media .* stopped')"; }
test_a_module_that_is_installed_but_not_chosen_is_called_out() {
  setup; all_units; mkdir -p "$HOME/.config/homeserver/wizard"; printf 'SERVICES_ENABLED="jellyfin"\n' > "$HOME/.config/homeserver/wizard/services.conf"
  mod status; assert_out "installed, but not in SERVICES_ENABLED"; assert_eq 3 "$(printf '%s\n' "$O" | grep -c 'not in SERVICES_ENABLED: bootstrap')" "photos, files, monitoring"
}
test_a_package_with_nothing_of_ours_is_found_not_installed() {
  setup; echo samba >> "$SB/pkgs"; mod status; assert_eq 1 "$(printf '%s\n' "$O" | grep -c '^  nas .* found')"; assert_out "the package is installed, but nothing was set up by this project"
}
test_status_can_measure_the_data() {
  setup; have jellyfin; mkdir -p "$HOME/homeserver/media/movies"; head -c 100000 /dev/zero > "$HOME/homeserver/media/movies/a.bin"; mod status --sizes; assert_out "data: $HOME/homeserver/media/movies"
  mod status; assert_not_out "data:"
}

# ---- receipts and adoption ----
test_adopt_dry_run_shows_the_receipts_and_writes_nothing() {
  setup; all_units; mod adopt --dry-run; assert_rc 0; assert_out "would record a receipt (inferred)"; assert_out 'UNITS="jellyfin"'; assert_out "(dry run: nothing was written)"; assert_no_file "$(RC_DIR)"
}
test_adopt_records_an_inferred_receipt_for_each_installed_module_and_only_those() {
  setup; have jellyfin nextcloud nextcloud-database nextcloud-redis; mod adopt; assert_rc 0
  assert_file "$(RC_DIR)/media.receipt"; assert_file "$(RC_DIR)/files.receipt"; assert_no_file "$(RC_DIR)/photos.receipt"; assert_no_file "$(RC_DIR)/nas.receipt"
  assert_file_has "$(RC_DIR)/files.receipt" "SOURCE=inferred"; assert_file_has "$(RC_DIR)/files.receipt" 'UNITS="nextcloud nextcloud-database nextcloud-redis"'; assert_file_has "$(RC_DIR)/media.receipt" "RECORDED_AT="
}
test_adopt_leaves_an_existing_receipt_alone_unless_asked_to_refresh() {
  setup; have jellyfin; mod adopt; local t; t=$(stat -c %Y "$(RC_DIR)/media.receipt"); mod adopt; assert_out "already has a receipt (inferred)"; assert_eq "$t" "$(stat -c %Y "$(RC_DIR)/media.receipt")"
  have nextcloud; mod adopt --refresh --source installer media; assert_rc 0; assert_file_has "$(RC_DIR)/media.receipt" "SOURCE=installer"; assert_no_file "$(RC_DIR)/files.receipt"
}
test_adopt_with_ids_only_touches_those() {
  setup; all_units; mod adopt photos; assert_file "$(RC_DIR)/photos.receipt"; assert_no_file "$(RC_DIR)/media.receipt"
}
test_adopt_records_a_package_for_a_system_module_as_unproven() {
  setup; echo restic >> "$SB/pkgs"; mkdir -p "$HOME/.config/systemd/user"; touch "$HOME/.config/systemd/user/homeserver-backup.timer"; mod adopt; assert_file_has "$(RC_DIR)/backup.receipt" 'PACKAGES_PRESENT="restic"'; assert_file_has "$(RC_DIR)/backup.receipt" 'PACKAGES_UNPROVEN="restic"'
  assert_file_has "$(RC_DIR)/backup.receipt" 'USER_TIMERS="homeserver-backup.timer"'
}
test_adopt_says_when_there_is_nothing_to_record() { setup; mod adopt; assert_rc 0; assert_out "nothing to record"; }
test_receipt_prints_one_and_says_when_there_is_none() {
  setup; have jellyfin; mod adopt; mod receipt media; assert_rc 0; assert_out "MODULE=media"; mod receipt photos; assert_rc 1; assert_err "no receipt for photos"; mod receipt; assert_rc 2
}
test_a_receipt_never_holds_a_password() {
  setup; all_units; mkdir -p "$HOME/homeserver/appdata/immich"; echo "DB_PASSWORD=sekrit-value-1234" > "$HOME/homeserver/appdata/immich/server.env"; mod adopt; assert_rc 0
  assert_eq 0 "$(cat "$(RC_DIR)"/*.receipt | grep -c 'sekrit-value')" "a secret value in a receipt"; assert_file_has "$(RC_DIR)/photos.receipt" "server.env"
}

# ---- select ----
test_select_stores_the_choice_in_the_wizards_own_layer_and_the_loader_sees_it() {
  setup; mod select media; assert_rc 0; assert_out "bootstrap.sh will install: media"; assert_out "services: jellyfin"; local f="$HOME/.config/homeserver/wizard/services.conf"
  assert_file_has "$f" 'SERVICES_ENABLED="jellyfin"'; assert_file_has "$f" "This layer belongs to the wizard"
  run bash "$FAKE/scripts/config.sh" show; assert_out "(wizard $f)"; run bash "$FAKE/scripts/config.sh" get SERVICES_ENABLED; assert_eq jellyfin "$O"
}
test_a_person_s_own_settings_still_win_over_the_wizards_choice() {
  setup; mod select media; mkdir -p "$HOME/.config/homeserver"; printf 'SERVICES_ENABLED="jellyfin nextcloud"\n' > "$HOME/.config/homeserver/services.conf"; run bash "$FAKE/scripts/config.sh" get SERVICES_ENABLED; assert_eq "jellyfin nextcloud" "$O"
}
test_select_adds_what_a_module_requires() {
  setup; mod select settop; assert_out "settop needs media: added"; assert_out "bootstrap.sh will install: media"; assert_out "not installed by bootstrap.sh (their own scripts do that): settop"; assert_file_has "$HOME/.config/homeserver/wizard/services.conf" '"jellyfin"'
}
test_select_orders_the_services_as_the_default_does() {
  setup; mod select monitoring files media; assert_out "services: jellyfin nextcloud prometheus grafana loki alloy"
}
test_choosing_every_module_stores_nothing_because_it_is_the_default() {
  setup; mod select media; assert_file "$HOME/.config/homeserver/wizard/services.conf"; mod select all; assert_rc 0; assert_out "That is every module, the default: no choice is stored."; assert_no_file "$HOME/.config/homeserver/wizard/services.conf"
}
test_select_dry_run_changes_nothing_and_clear_goes_back_to_every_module() {
  setup; mod select media --dry-run; assert_out "(dry run: nothing was written)"; assert_no_file "$HOME/.config/homeserver/wizard"
  mod select media; mod select --clear; assert_out "Back to every module"; assert_no_file "$HOME/.config/homeserver/wizard/services.conf"; mod select --clear --dry-run; assert_out "would remove"
}
test_select_refuses_an_unknown_module_and_a_choice_with_nothing_to_install() {
  setup; mod select plex; assert_rc 1; assert_err 'no module called "plex"'; mod select nas; assert_rc 1; assert_err "nothing for bootstrap.sh to install"; mod select; assert_rc 2; assert_err "usage"
}
test_the_scripts_help_and_unknown_things() {
  setup; run bash "$M" --help; assert_rc 0; assert_out "scripts/module.sh status"; assert_not_out "set -euo" "help printed code"; run bash "$M" bogus; assert_rc 2; run bash "$M"; assert_rc 2; mod status --bogus; assert_rc 2
}
test_a_broken_manifest_stops_every_command_with_its_file_and_line() {
  setup; printf 'BOGUS="x"\n' >> "$FAKE/modules/media/module.conf"; mod status; assert_rc 1; assert_err "modules/media/module.conf:"; assert_err "unknown key BOGUS"
}
test_status_changes_nothing() {
  setup; all_units; local before; before="$(find "$SB" "$HOME" -type f -not -name calls.log 2>/dev/null | sort | xargs cat 2>/dev/null | wc -c)"; mod status; mod list; mod select media --dry-run; mod adopt --dry-run
  assert_eq "$before" "$(find "$SB" "$HOME" -type f -not -name out.txt -not -name err.txt -not -name calls.log 2>/dev/null | sort | xargs cat 2>/dev/null | wc -c)" "files changed"
}

run_tests "$@"
