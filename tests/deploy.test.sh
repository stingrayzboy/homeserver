#!/usr/bin/env bash
# scripts/deploy.sh: ssh, scp and rsync are stand-ins that log what they were asked and answer from files the test writes.
. "$(dirname "$0")/lib.sh"
JELLY_IMG="$(sed -n 's/^Image=//p' "$REPO/quadlet/jellyfin.container" | head -1)"

setup() {
  mkrepo; D="$FAKE/scripts/deploy.sh"; export HOMESERVER=tester@192.0.2.10
  stub ssh 'case "$*" in
    *"for f in"*) cat "$SB/missing" 2>/dev/null ;;
    *"mktemp -d"*) echo /tmp/rdir ;;
    *setup-secrets.sh*) [ -n "$KEEP_MISSING" ] || rm -f "$SB/missing" ;;
    *"podman ps"*) printf "jellyfin\tUp 2 minutes\n" ;;
  esac; exit 0'
  stub scp 'exit 0'
  stub rsync 'case "$*" in
    *containers/systemd*) case "$1" in -ain) cat "$SB/changes_dry" 2>/dev/null ;; -ai) cat "$SB/changes_apply" 2>/dev/null ;; esac
      src="${@: -2:1}"; [ -d "$src" ] && echo "rsync-source: $(ls "$src" | tr "\n" " ")" >> "$CALLS" ;;
  esac; exit 0'
}
dry()   { run bash "$D" "$@"; }
apply() { run bash "$D" --apply "$@"; }
changed() { printf '%s\n' "$@" | sed 's/^/>f.st...... /' > "$SB/changes_apply"; cp "$SB/changes_apply" "$SB/changes_dry"; }

test_needs_the_server_address() { require_linux || return 0; setup; unset HOMESERVER; dry; assert_rc 1; assert_err "set HOMESERVER"; }
test_dry_run_changes_nothing_and_says_so() {
  require_linux || return 0; setup; dry; assert_rc 0
  assert_out "(quadlet: no changes)"; assert_out "Dry run only"
  assert_not_called 'cp -a'; assert_not_called 'systemctl'; assert_not_called '^rsync -ai '
}
test_dry_run_lists_what_would_change() {
  require_linux || return 0; setup; changed jellyfin.container grafana.container; dry; assert_rc 0
  assert_out "jellyfin.container"; assert_out "grafana.container"; assert_not_called 'systemctl'
}
test_ships_every_unit_in_quadlet() {
  require_linux || return 0; setup; dry; assert_rc 0
  local f; for f in "$REPO"/quadlet/*.container; do assert_called "rsync-source: .*$(basename "$f")"; done
}
test_optional_units_are_deployed_only_when_listed() {
  require_linux || return 0; setup
  echo 'Image=example/x:1' > "$FAKE/optional/extra.container"
  dry; assert_rc 0; assert_not_called 'rsync-source: .*extra.container'; assert_not_out "optional service switched on"
  printf '# a comment\n\nextra   # why\n' > "$FAKE/optional/enabled"; dry; assert_rc 0
  assert_out "(optional service switched on: extra)"; assert_called 'rsync-source: .*extra.container'
}
test_an_enabled_optional_unit_that_does_not_exist_is_an_error() {
  require_linux || return 0; setup; echo ghost > "$FAKE/optional/enabled"; dry; assert_rc 1; assert_err "has no optional/ghost.container"
  assert_not_called '^rsync'
}
test_apply_backs_up_then_copies_then_restarts_only_what_changed() {
  require_linux || return 0; setup; changed jellyfin.container; apply; assert_rc 0
  assert_called 'cp -a .config/containers/systemd .config/containers/systemd.bak-[0-9]{8}-[0-9]{6}'
  assert_called 'daemon-reload'; assert_called 'systemctl --user restart jellyfin.service$'
  assert_not_called 'restart.*grafana'
  assert_before 'cp -a' '^rsync -ai '; assert_before '^rsync -ai ' 'daemon-reload'; assert_before 'daemon-reload' 'restart jellyfin'
  assert_out "container health"
}
test_old_backups_are_pruned_to_five() { require_linux || return 0; setup; changed jellyfin.container; apply; assert_called "tail -n \+6"; }
test_images_are_pulled_before_the_restart() {
  require_linux || return 0; setup; changed jellyfin.container; apply; assert_rc 0
  assert_called "podman image exists '$JELLY_IMG' \|\| podman pull -q '$JELLY_IMG'"; assert_before "podman image exists" "restart jellyfin"
}
test_host_folders_a_changed_unit_mounts_are_created_first() {
  require_linux || return 0; setup; changed jellyfin.container; apply; assert_rc 0
  assert_called 'mkdir -p "\$HOME/homeserver/jellyfin'; assert_before 'mkdir -p "\$HOME/homeserver' "restart jellyfin"
}
test_several_changed_units_restart_in_one_command() {
  require_linux || return 0; setup; changed jellyfin.container grafana.container; apply; assert_rc 0
  assert_eq 1 "$(grep -c 'systemctl --user restart' "$CALLS")" "restart commands issued"
  assert_called 'restart (jellyfin|grafana)\.service (jellyfin|grafana)\.service'
}
test_changes_that_are_not_container_units_restart_nothing() {
  require_linux || return 0; setup; changed monitoring.network; apply; assert_rc 0
  assert_out "No container units changed"; assert_not_called 'systemctl --user restart'; assert_called 'daemon-reload'
}
test_nothing_changed_means_no_restart() {
  require_linux || return 0; setup; apply; assert_rc 0; assert_out "No container units changed"; assert_not_called 'systemctl --user restart'
}
test_missing_secret_files_are_created_on_the_server_not_here() {
  require_linux || return 0; setup; echo "homeserver/appdata/grafana/grafana.env" > "$SB/missing"; changed jellyfin.container; apply; assert_rc 0
  assert_out "do not exist on the server yet"; assert_called 'scp .*setup-secrets.sh'; assert_called 'setup-secrets.sh --generate --templates /tmp/rdir'
  assert_called 'rm -rf /tmp/rdir'; assert_before 'setup-secrets.sh --generate' 'cp -a'
  assert_not_out "PASSWORD" "no secret may pass through this machine"
}
test_secrets_that_are_still_missing_after_setup_stop_the_deploy() {
  require_linux || return 0; setup; export KEEP_MISSING=1; echo "homeserver/appdata/grafana/grafana.env" > "$SB/missing"; changed jellyfin.container; apply
  assert_rc 1; assert_out "Still missing after setup"; assert_not_called 'restart'; assert_not_called 'cp -a'
}
test_the_timer_dropin_is_synced_too() {
  require_linux || return 0; setup; changed jellyfin.container; apply; assert_called 'rsync -a --checksum systemd-user/podman-auto-update.timer.d/'
}
test_drop_in_folders_on_the_server_are_protected_from_delete() {
  require_linux || return 0; setup; dry; assert_called "rsync -ain --checksum --delete --exclude=\*.d/ --exclude=\*.d "
}
# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- settings ----
test_the_server_address_can_come_from_the_settings() {
  require_linux || return 0; setup; unset HOMESERVER; usercfg host 'HOMESERVER=me@192.0.2.99'; dry; assert_rc 0; assert_called 'me@192.0.2.99'
}
test_a_missing_address_says_where_to_put_it() {
  require_linux || return 0; setup; unset HOMESERVER; dry; assert_rc 1; assert_err "set HOMESERVER=<user>@<server-ip>"; assert_err "host.conf"
}

test_an_optional_unit_can_be_switched_on_by_the_setting_and_the_older_file_still_works_and_they_merge() {
  require_linux || return 0; setup; echo 'Image=example/x:1' > "$FAKE/optional/extra.container"; echo 'Image=example/y:1' > "$FAKE/optional/other.container"
  usercfg services 'SERVICES_OPTIONAL="extra"'; dry; assert_rc 0; assert_out "(optional service switched on: extra)"; assert_not_out "switched on: other"
  printf 'extra\nother\n' > "$FAKE/optional/enabled"; dry; assert_rc 0; assert_eq 1 "$(printf '%s\n' "$O" | grep -c 'switched on: extra')" "each unit once"; assert_out "(optional service switched on: other)"
}
test_a_setting_that_names_an_optional_unit_that_does_not_exist_is_an_error() {
  require_linux || return 0; setup; usercfg services 'SERVICES_OPTIONAL="ghost"'; dry; assert_rc 1; assert_err 'optional service "ghost" (SERVICES_OPTIONAL or optional/enabled) has no optional/ghost.container'
}
run_tests "$@"
