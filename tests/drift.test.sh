#!/usr/bin/env bash
# scripts/drift.sh: "is the server still what git says?". The server is pretend: ssh, scp and rsync answer from files the test writes.
. "$(dirname "$0")/lib.sh"
manifest() { (cd "$REPO" && sed -n "/^manifest='/,/'\$/p" scripts/drift.sh | sed "s/^manifest='//; s/'\$//"); }

setup() {
  mkrepo; mkdir -p "$SB/remote_quadlet"; cp -R "$REPO/quadlet/." "$SB/remote_quadlet/"
  : > "$SB/remote.sums"; : > "$SB/remote.out"
  stub ssh 'cat > /dev/null 2>&1 || true   # drain the tar stream drift sends
  case "$*" in
    *"config.sh"*"get SERVICES_ENABLED"*) [ -n "$SRV_ENABLED" ] || exit 1; echo "$SRV_ENABLED" ;;
    *sha256sum*) cat "$SB/remote.sums" ;;
    *"mktemp -d"*) echo /tmp/rdir ;;
    *remote.sh*) cat "$SB/remote.out" ;;
    *"cat ~/"*) echo "different text on the server" ;;
  esac'
  stub scp 'for a; do last="$a"; done; case "$*" in *remote.sh*) cp "${@: -2:1}" "$SB/remote.sh.sent" ;; esac; exit 0'
  stub rsync 'for a; do last="$a"; done; mkdir -p "$last"; cp -R "$SB/remote_quadlet/." "$last/"'
  export HOMESERVER=tester@192.0.2.10
}
# make the server's hand-copied files identical to git (except the optional ones, which stay absent)
clean_sums() { local lp rp opt; while IFS='|' read -r lp rp opt; do [ -n "$lp" ] || continue; if [ "$opt" = optional ]; then echo "MISSING  $rp"; else echo "$(sum_of "$REPO/$lp")  $rp"; fi; done < <(manifest) > "$SB/remote.sums"; }
clean_remote() { printf 'HEAD|3. Running state\nOK|jellyfin runs its pinned image\nHEAD|4. Secret files\nOK|~/x.env exists, mode 600, filled in\n' > "$SB/remote.out"; }
drift() { cd "$FAKE" || return 1; run bash scripts/drift.sh; cd "$SB"; }

test_needs_the_server_address() { require_linux || return 0; setup; unset HOMESERVER; drift; assert_rc 1; assert_err "set HOMESERVER"; }
test_a_server_that_matches_git_reports_no_drift() {
  require_linux || return 0; setup; clean_sums; clean_remote; drift; assert_rc 0
  assert_out "No drift"; assert_out "all $(ls "$REPO/quadlet" | wc -l | tr -d " ") unit files match"; assert_not_out "✘"
}
test_a_changed_unit_file_is_drift_and_secret_values_are_masked() {
  require_linux || return 0; setup; clean_sums; clean_remote
  echo 'Environment=POSTGRES_PASSWORD=hunter2-top-secret' >> "$SB/remote_quadlet/jellyfin.container"
  drift; assert_rc 1; assert_out "differ from git"; assert_out "MASKED"; assert_not_out "hunter2-top-secret" "a secret leaked into the drift report"
}
test_a_unit_that_exists_only_on_the_server_is_drift() {
  require_linux || return 0; setup; clean_sums; clean_remote; echo "[Container]" > "$SB/remote_quadlet/extra.container"
  drift; assert_rc 1; assert_out "extra.container"
}
test_a_unit_missing_on_the_server_is_drift() {
  require_linux || return 0; setup; clean_sums; clean_remote; rm "$SB/remote_quadlet/grafana.container"; drift; assert_rc 1; assert_out "grafana.container"
}
test_drop_in_folders_on_the_server_are_ignored() {
  require_linux || return 0; setup; clean_sums; clean_remote
  # the real script asks rsync to leave *.d folders out; the stand-in copies everything, so prove the flags are passed
  drift; assert_called "rsync -a --exclude=\*.d --exclude=\*.d/ "
}
test_a_hand_copied_file_that_differs_is_drift_with_a_diff() {
  require_linux || return 0; setup; clean_sums; clean_remote
  sed -i "s#^[0-9a-f]*  homelab/monitoring/alloy.alloy#0000000000000000000000000000000000000000000000000000000000000000  homelab/monitoring/alloy.alloy#" "$SB/remote.sums"
  drift; assert_rc 1; assert_out "monitoring/alloy.alloy differs from ~/homelab/monitoring/alloy.alloy"; assert_out "--- monitoring/alloy.alloy"
}
test_a_required_file_missing_on_the_server_is_drift() {
  require_linux || return 0; setup; clean_sums; clean_remote; grep -v 'alloy.alloy' "$SB/remote.sums" > "$SB/s2" || true; echo "MISSING  homelab/monitoring/alloy.alloy" >> "$SB/s2"; mv "$SB/s2" "$SB/remote.sums"
  drift; assert_rc 1; assert_out "monitoring/alloy.alloy: missing on the server"
}
test_optional_files_that_are_absent_are_skipped_not_drift() {
  require_linux || return 0; setup; clean_sums; clean_remote; drift; assert_rc 0
  assert_out "backup/backup.sh: not installed here (optional)"; assert_out "monitoring/gpu-metrics.sh: not installed here (optional)"
}
test_a_problem_found_on_the_server_side_is_drift() {
  require_linux || return 0; setup; clean_sums; printf 'HEAD|3. Running state\nBAD|jellyfin is not running\nHEAD|7. Backup\nSKIP|no backup is set up here\n' > "$SB/remote.out"
  drift; assert_rc 1; assert_out "jellyfin is not running"; assert_out "no backup is set up here"; assert_out "Drift found"
}
test_diff_lines_from_the_server_are_masked_too() {
  require_linux || return 0; setup; clean_sums; printf 'HEAD|5. SMART\nBAD|differs\n DIFF|+Environment=GF_SECURITY_ADMIN_PASSWORD=sup3rs3cretvalue\n' > "$SB/remote.out"
  drift; assert_rc 1; assert_not_out "sup3rs3cretvalue"; assert_out "MASKED"
}
test_a_failing_remote_check_is_reported_not_swallowed() {
  require_linux || return 0; setup; clean_sums; stub ssh 'case "$*" in *sha256sum*) cat "$SB/remote.sums" ;; *"mktemp -d"*) echo /tmp/rdir ;; *remote.sh*) echo "boom on the server" >&2; exit 5 ;; esac'
  drift; assert_rc 1; assert_out "the check on the server failed"; assert_out "boom on the server"
}
test_optional_enabled_units_are_expected_on_the_server() {
  require_linux || return 0; setup; clean_sums; clean_remote
  echo 'Image=example/x:1' > "$FAKE/optional/extra.container"; echo extra > "$FAKE/optional/enabled"
  drift; assert_rc 1; assert_out "extra.container"
}

# ---- the masking function on its own -----------------------------------------------------------------------------------------
load_mask() { eval "$(sed -n '/^mask() {/p' "$REPO/scripts/drift.sh")"; }
test_mask_hides_values_after_secret_looking_names() {
  require_linux || return 0; load_mask; local out
  for line in 'POSTGRES_PASSWORD=hunter2' 'GF_SECURITY_ADMIN_PASSWORD="hunter2"' 'Environment=API_TOKEN=hunter2' 'DB_PASSWD hunter2' 'client_secret: hunter2' 'AWS_SECRET_KEY=hunter2' 'ssh --password hunter2 host' 'run --token=hunter2 now'; do
    out=$(printf '%s\n' "$line" | mask); assert_not_contains "$out" hunter2 "unmasked: $line"; assert_contains "$out" MASKED "no marker: $line"
  done
}
test_mask_leaves_ordinary_lines_alone() {
  require_linux || return 0; load_mask
  assert_eq "Image=docker.io/grafana/alloy:v1.22.0" "$(echo 'Image=docker.io/grafana/alloy:v1.22.0' | mask)"
  assert_eq "PublishPort=3000:3000" "$(echo 'PublishPort=3000:3000' | mask)"
  assert_eq "+Volume=%h/homeserver/data:/data:Z" "$(echo '+Volume=%h/homeserver/data:/data:Z' | mask)"
}
test_mask_is_case_insensitive() {
  require_linux || return 0; load_mask; assert_not_contains "$(echo 'db_password=hunter2' | mask)" hunter2
}
# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

test_the_server_address_can_come_from_the_settings() {
  require_linux || return 0; setup; unset HOMESERVER; usercfg host 'HOMESERVER=me@192.0.2.99'; drift; assert_not_out "set HOMESERVER"; assert_called 'me@192.0.2.99'
}

usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- the drop-ins that carry the settings (phase 2a) ----
test_drift_sends_the_renderer_to_the_server_and_asks_it_to_check_its_own_drop_ins() {
  require_linux || return 0; setup; clean_sums; drift; assert_rc 0
  assert_called 'tar -xf - -C /tmp/rdir'; assert_file "$SB/remote.sh.sent"; assert_file_has "$SB/remote.sh.sent" 'render-units.sh" check --units "$rd/quadlet" --dest ~/.config/containers/systemd'
  assert_file_has "$SB/remote.sh.sent" "Files that carry your settings"
}
test_a_drop_in_that_does_not_match_the_servers_settings_is_drift() {
  require_linux || return 0; setup; clean_sums; printf '%s\n' 'HEAD|Files that carry your settings (x)' 'BAD|grafana: its drop-in differs from the settings (/h/.config/containers/systemd/grafana.container.d/50-config.conf)' 'BAD|run scripts/bootstrap.sh to bring the drop-ins in line with the settings' > "$SB/remote.out"
  drift; assert_rc 1; assert_out "grafana: its drop-in differs from the settings"; assert_out "✘"; assert_out "Drift found"
}
test_matching_drop_ins_are_a_pass() {
  require_linux || return 0; setup; clean_sums; printf '%s\n' 'HEAD|Files that carry your settings (x)' 'OK|the drop-ins match the settings (13 units checked)' > "$SB/remote.out"; drift; assert_rc 0; assert_out "the drop-ins match the settings (13 units checked)"; assert_not_out "✘"
}

test_optional_units_named_in_the_setting_are_expected_on_the_server_too() {
  require_linux || return 0; setup; echo 'Image=example/x:1' > "$FAKE/optional/extra.container"; usercfg services 'SERVICES_OPTIONAL="extra"'; drift
  assert_out "extra.container"; assert_out "✘" "a listed optional unit the server lacks must be drift"
}
test_the_grafana_checks_use_the_servers_own_port_setting() {
  require_linux || return 0; setup; clean_sums; drift; assert_file_has "$SB/remote.sh.sent" 'scripts/config.sh" get PORT_GRAFANA'; assert_file_has "$SB/remote.sh.sent" '$ghost:$gport/api/health'
  assert_file_has "$SB/remote.sh.sent" 'EXPOSE_GRAFANA'; assert_file_has "$SB/remote.sh.sent" '[ -n "$ghost" ] || ghost=127.0.0.1'; assert_file_lacks "$SB/remote.sh.sent" '127.0.0.1:3000'; assert_called 'tar -xf - -C /tmp/rdir'; assert_file_has "$FAKE/scripts/drift.sh" 'scripts/render-units.sh scripts/config.sh'
}
# ---- a server with only some modules (W0) ----
only_jellyfin_on_the_server() { rm -rf "$SB/remote_quadlet"; mkdir -p "$SB/remote_quadlet"; cp "$REPO/quadlet/jellyfin.container" "$SB/remote_quadlet/"; export SRV_ENABLED=jellyfin; }
test_a_server_with_only_the_media_module_is_not_reported_as_missing_the_others() {
  require_linux || return 0; setup; only_jellyfin_on_the_server; clean_sums; clean_remote; drift; assert_not_out "Only in"; assert_out "all 1 unit files match"; assert_not_out "could not read the server's settings"
}
test_files_that_belong_to_a_service_the_server_does_not_have_are_not_expected() {
  require_linux || return 0; setup; only_jellyfin_on_the_server; clean_sums; clean_remote; drift
  assert_out "monitoring/alloy.alloy: not checked (alloy is not one of this server's services)"; assert_out "monitoring/grafana/dashboards/logs.json: not checked (grafana is not one of this server's services)"; assert_not_out "missing on the server"
}
test_the_units_the_servers_own_settings_do_not_ask_for_are_drift_when_they_are_there() {
  require_linux || return 0; setup; export SRV_ENABLED=jellyfin; clean_sums; clean_remote; drift; assert_rc 1; assert_out "differ from git"; assert_out "Only in"
}
test_when_the_servers_settings_cannot_be_read_every_unit_is_expected_and_it_says_so() {
  require_linux || return 0; setup; unset SRV_ENABLED; clean_sums; clean_remote; drift; assert_out "could not read the server's settings, so every unit in git is expected"; assert_out "all 16 unit files match"
}
test_the_remote_check_is_told_which_units_are_wanted_and_skips_grafana_without_it() {
  require_linux || return 0; setup; only_jellyfin_on_the_server; clean_sums; clean_remote; drift; assert_file_has "$SB/remote.sh.sent" 'wanted="$2"'; assert_file_has "$SB/remote.sh.sent" "Grafana is not one of the services on this server"
  assert_called "remote.sh /tmp/rdir ' jellyfin '"
}
run_tests "$@"
