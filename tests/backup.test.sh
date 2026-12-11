#!/usr/bin/env bash
# backup/backup.sh: the nightly backup. restic, podman and the mount are stand-ins; gzip, du, df and python3 are real.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_backup.sh"
B="$REPO/backup/backup.sh"
prom() { grep "^$1 " "$SB/prom/backup.prom" | cut -d' ' -f2; }
bk() { bk_world; run bash "$B"; }

test_a_good_run_dumps_both_databases_backs_up_and_records_success() {
  require_linux || return 0; bk; assert_rc 0
  assert_out "dumped immich"; assert_out "dumped nextcloud"; assert_out "done, status 0"
  local d; for d in immich nextcloud; do assert_file "$SB/dumps/$d.sql.gz"; assert_file "$SB/dumps/$d-roles.sql.gz"; done
  [ -s "$SB/state/last_success" ] || _fail "last_success was not written"
  assert_eq 0 "$(prom homeserver_backup_last_run_status)" "status metric"; assert_eq 1 "$(prom homeserver_backup_drive_mounted)" "mounted metric"
  assert_eq 3 "$(prom homeserver_backup_snapshots)" "snapshot count"; [ -n "$(prom homeserver_backup_drive_free_bytes)" ] || _fail "free bytes missing"
  assert_mode "$SB/prom/backup.prom" 644
}
test_no_partial_dump_files_are_left_behind() { require_linux || return 0; bk; assert_rc 0; assert_eq 0 "$(ls "$SB/dumps" | grep -c '\.tmp$')" "leftover .tmp files"; }
test_restic_runs_with_the_right_repository_and_password_file() {
  require_linux || return 0; bk; assert_rc 0; assert_called "env RESTIC_REPOSITORY=$M/restic RESTIC_PASSWORD_FILE=$SB/pw"
}
test_the_backup_covers_the_server_and_leaves_out_what_rebuilds_itself() {
  require_linux || return 0; bk; assert_rc 0
  assert_called 'restic backup --read-concurrency 1 --tag nightly --host homeserver'
  assert_called "exclude $HOME/homeserver/appdata/\*/postgres"; assert_called "exclude $HOME/homeserver/appdata/immich/model-cache"
  assert_called "exclude $HOME/homeserver/jellyfin/cache"; assert_called 'transcodes'; assert_called 'auth.json'
  assert_called "$SB/dumps"; assert_called "$SB/host"
  assert_called 'podman unshare restic backup' "must run under podman unshare so container-owned files are readable"
}
test_old_snapshots_are_pruned_to_the_stated_policy() {
  require_linux || return 0; bk; assert_rc 0; assert_called 'restic forget --tag nightly --group-by host,tags --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --prune'
}
test_a_stale_lock_from_a_crashed_run_is_cleared() { require_linux || return 0; bk; assert_called 'restic unlock'; }
test_paths_that_do_not_exist_are_skipped_not_fatal() { require_linux || return 0; bk; assert_rc 0; assert_out "skipping $HOME/.ssh (not there)"; }

test_a_missing_drive_stops_before_anything_is_dumped() {
  require_linux || return 0; bk_world; touch "$SB/notmounted"; run bash "$B"; assert_rc 1
  assert_out "FAILED: the backup drive is not mounted"; assert_not_called 'podman exec'; assert_not_called 'restic backup'
  assert_eq 1 "$(prom homeserver_backup_last_run_status)"; assert_eq 0 "$(prom homeserver_backup_drive_mounted)"
}
test_the_wrong_drive_is_refused() { require_linux || return 0; bk_world; rm "$M/.homeserver-backup"; run bash "$B"; assert_rc 1; assert_out "wrong drive"; assert_not_called 'restic backup'; }
test_an_unreadable_password_file_stops_the_run() { require_linux || return 0; bk_world; rm "$SB/pw"; run bash "$B"; assert_rc 1; assert_out "cannot read the restic password file"; }
test_a_missing_repository_points_to_the_setup_script() { require_linux || return 0; bk_world; rm "$M/restic/config"; run bash "$B"; assert_rc 1; assert_out "scripts/setup-backup.sh"; }
test_a_failed_dump_fails_the_backup_and_leaves_no_half_file() {
  require_linux || return 0; bk_world; export DUMP_FAIL=1; run bash "$B"; assert_rc 1
  assert_out "dumping the immich database failed"; assert_no_file "$SB/dumps/immich.sql.gz"; assert_not_called 'restic backup'
  assert_eq 0 "$(ls "$SB/dumps" | wc -l | tr -d ' ')" "files left in dumps"
}
test_a_cut_off_dump_is_not_accepted() {
  require_linux || return 0; bk_world; export DUMP_INCOMPLETE=1; run bash "$B"; assert_rc 1; assert_out "the immich dump is incomplete"; assert_no_file "$SB/dumps/immich.sql.gz"
}
test_a_failed_roles_dump_fails_the_backup() { require_linux || return 0; bk_world; export ROLES_FAIL=1; run bash "$B"; assert_rc 1; assert_out "database roles failed"; }
test_a_failed_dump_keeps_the_previous_good_dump() {
  require_linux || return 0; bk_world; echo previous | gzip > "$SB/dumps/immich.sql.gz"; export DUMP_FAIL=1; run bash "$B"; assert_rc 1
  assert_eq previous "$(gzip -dc "$SB/dumps/immich.sql.gz")" "the last good dump must survive a failed one"
}
test_restic_warnings_about_unreadable_files_count_as_failed() {
  require_linux || return 0; bk_world; export RESTIC_BACKUP_RC=3; run bash "$B"; assert_rc 2
  assert_out "could not read some files"; assert_eq 2 "$(prom homeserver_backup_last_run_status)"; assert_no_file "$SB/state/last_success" "a warning run is not a success"
}
test_a_restic_failure_is_a_failure_and_skips_pruning() {
  require_linux || return 0; bk_world; export RESTIC_BACKUP_RC=1; run bash "$B"; assert_rc 1; assert_out "restic backup exited with 1"; assert_not_called 'restic forget'
  assert_eq 1 "$(prom homeserver_backup_last_run_status)"
}
test_a_failed_prune_is_a_warning() {
  require_linux || return 0; bk_world; export RESTIC_FORGET_RC=1; run bash "$B"; assert_rc 2; assert_out "pruning old snapshots failed"; assert_no_file "$SB/state/last_success"
}
test_a_stale_host_snapshot_is_a_warning() {
  require_linux || return 0; bk_world; echo $(( $(date +%s) - 200000 )) > "$SB/host/STAMP"; run bash "$B"; assert_rc 2; assert_out "WARNING: the host snapshot of /etc is"
}
test_a_missing_host_snapshot_is_a_warning() { require_linux || return 0; bk_world; rm "$SB/host/STAMP"; run bash "$B"; assert_rc 2; assert_out "no host snapshot of /etc yet"; }
test_the_last_success_time_survives_a_failed_run() {
  require_linux || return 0; bk_world; echo 1234567 > "$SB/state/last_success"; touch "$SB/notmounted"; run bash "$B"
  assert_eq 1234567 "$(prom homeserver_backup_last_success_timestamp_seconds)" "an alert on 'no good backup for 36 h' needs the old time"
}
test_a_good_run_after_a_failed_one_moves_the_success_time_forward() {
  require_linux || return 0; bk_world; echo 1234567 > "$SB/state/last_success"; run bash "$B"; assert_rc 0
  [ "$(cat "$SB/state/last_success")" -gt 1234567 ] || _fail "last_success did not advance"
}
test_no_metrics_folder_means_no_metrics_and_no_error() { require_linux || return 0; bk_world; rm -rf "$SB/prom"; run bash "$B"; assert_rc 0; assert_no_file "$SB/prom/backup.prom"; }

test_waits_for_a_running_package_upgrade_then_continues() {
  require_linux || return 0; bk_world; touch "$SB/pgrep_once"; run bash "$B"; assert_rc 0; assert_out "a package upgrade is running: waiting"
}
test_an_active_apt_timer_also_counts_as_an_upgrade() {
  require_linux || return 0; bk_world; stub systemctl 'case "$*" in *apt-daily.service*ActiveState*|*ActiveState*apt-daily.service*) echo active ;; *ActiveState*) echo inactive ;; esac'; touch "$SB/noop"
  # active forever would wait an hour; make it clear after a few polls
  stub systemctl 'n=$(cat "$SB/sc_n" 2>/dev/null || echo 0); echo $((n+1)) > "$SB/sc_n"; case "$*" in *ActiveState*) [ "$n" -lt 4 ] && echo activating || echo inactive ;; esac'
  run bash "$B"; assert_rc 0; assert_out "a package upgrade is running"
}
test_gives_up_when_an_upgrade_runs_for_an_hour() {
  require_linux || return 0; bk_world; export PGREP_ALWAYS=1; run bash "$B"; assert_rc 1; assert_out "an upgrade has been running for an hour"; assert_not_called 'restic backup'
}
test_a_hot_cpu_pauses_restic_and_a_cooled_one_resumes_it() {
  require_linux || return 0; bk_world; echo 60 > "$SB/temp"; export BACKUP_TEMP_FILE="$SB/temp" RESTIC_HEAT=1; run bash "$B"; assert_rc 0
  assert_out "CPU at 95C: pausing the backup"; assert_out "CPU cooled to 70C: resuming"; assert_called 'pkill -STOP -x restic'; assert_called 'pkill -CONT -x restic'
}
test_a_cool_cpu_never_pauses() { require_linux || return 0; bk_world; echo 60 > "$SB/temp"; export BACKUP_TEMP_FILE="$SB/temp"; run bash "$B"; assert_rc 0; assert_not_called 'pkill -STOP'; assert_not_out "pausing"; }
test_restic_is_always_resumed_at_the_end() { require_linux || return 0; bk_world; run bash "$B"; assert_called 'pkill -CONT -x restic'; }
# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- settings (scripts/config.sh): the retention is no longer typed into the script ----
test_the_retention_comes_from_the_settings_and_the_defaults_are_unchanged() {
  require_linux || return 0; bk_world; usercfg backup 'RETAIN_DAILY=3' 'RETAIN_MONTHLY=6'; run bash "$B"; assert_rc 0
  assert_called 'restic forget --tag nightly --group-by host,tags --keep-daily 3 --keep-weekly 4 --keep-monthly 6 --prune'
}
test_an_environment_variable_beats_the_settings_file() {
  require_linux || return 0; bk_world; usercfg backup 'RETAIN_DAILY=3'; export RETAIN_DAILY=9; run bash "$B"; assert_rc 0; assert_called -- '--keep-daily 9 '
}
test_a_mistake_in_the_settings_stops_the_backup_before_it_touches_anything() {
  require_linux || return 0; bk_world; usercfg backup 'RETAIN_DAILY=abc'; run bash "$B"; assert_rc 1; assert_err "config: $HOME/.config/homeserver/backup.conf:1: RETAIN_DAILY=abc must be a whole number"
  assert_not_called '^restic'; assert_not_called '^podman'; assert_eq 0 "$(ls "$SB/dumps" | wc -l | tr -d ' ')" "dumps written"; assert_no_file "$SB/prom/backup.prom"
}
test_the_heat_guard_limits_come_from_the_settings() {
  # the pretend restic heats the CPU to 95 C: the default (pause at 88) pauses, so a limit of 97 from the settings must not
  require_linux || return 0; bk_world; usercfg backup 'BACKUP_PAUSE_AT=97' 'BACKUP_RESUME_AT=90'; export RESTIC_HEAT=1 BACKUP_TEMP_FILE="$SB/temp"; echo 60 > "$BACKUP_TEMP_FILE"
  run bash "$B"; assert_rc 0; assert_not_out "pausing the backup"; assert_not_called 'pkill -STOP'
}
test_a_resume_temperature_above_the_pause_temperature_is_refused() {
  require_linux || return 0; bk_world; usercfg backup 'BACKUP_PAUSE_AT=70' 'BACKUP_RESUME_AT=75'; run bash "$B"; assert_rc 1; assert_err "BACKUP_RESUME_AT (75) must be lower than BACKUP_PAUSE_AT (70)"; assert_not_called '^restic'
}
test_the_installed_copy_under_homelab_finds_its_loader_and_defaults_next_to_it() {
  require_linux || return 0; bk_world; mkdir -p "$HOME/homelab/backup" "$HOME/homelab/lib" "$HOME/homelab/config"
  cp "$REPO/backup/backup.sh" "$HOME/homelab/backup/"; cp "$REPO/lib/config.sh" "$HOME/homelab/lib/"; cp "$REPO"/config/*.example.conf "$HOME/homelab/config/"
  run bash "$HOME/homelab/backup/backup.sh"; assert_rc 0; assert_out "done, status 0"; assert_called 'keep-daily 7 --keep-weekly 4 --keep-monthly 12'
}
test_without_the_loader_next_to_it_an_installed_copy_stops_instead_of_guessing() {
  require_linux || return 0; bk_world; mkdir -p "$HOME/homelab/backup"; cp "$REPO/backup/backup.sh" "$HOME/homelab/backup/"
  run bash "$HOME/homelab/backup/backup.sh"; assert_rc 1; assert_not_called '^restic'
}

run_tests "$@"
