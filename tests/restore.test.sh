#!/usr/bin/env bash
# backup/restore.sh: look inside the backup and get things back. Never overwrites live data unasked.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_backup.sh"
R="$REPO/backup/restore.sh"

rs_world() {
  bk_world; export BACKUP_DATA_ROOT="$HOME/homeserver"; FB="$SB/fake_backup"
  mkdir -p "$FB$SB/dumps"
  local n; for n in immich nextcloud; do printf -- '-- PostgreSQL database dump complete\n' | gzip > "$FB$SB/dumps/$n.sql.gz"; printf -- '-- PostgreSQL database cluster dump complete\n' | gzip > "$FB$SB/dumps/$n-roles.sql.gz"; done
  stub restic 'echo "env RESTIC_REPOSITORY=$RESTIC_REPOSITORY" >> "$CALLS"
    case "$1" in
      restore) shift; target=""; incs=(); while [ $# -gt 0 ]; do case "$1" in --target) target="$2"; shift ;; --include) incs+=("$2"); shift ;; esac; shift; done
        mkdir -p "$target"; for p in "${incs[@]}"; do if [ -e "$FB$p" ]; then mkdir -p "$target$(dirname "$p")"; cp -R "$FB$p" "$target$p"; fi; done
        [ -n "$WITH_FILE" ] && { mkdir -p "$target$HOME/homeserver/data"; echo hi > "$target$HOME/homeserver/data/a.txt"; } ;;
      snapshots) echo "ID  Time" ;; ls) echo "-rw-r--r-- /etc/hostname" ;;
    esac; exit 0'
  export FB
}
rr() { run bash "$R" "$@"; }

test_usage_without_arguments_is_exit_2_and_prints_only_the_usage() {
  require_linux || return 0; rs_world; rr; assert_rc 2; assert_out "restore.sh list"; assert_out "restore.sh db"
  assert_not_out "set -euo pipefail" "the usage printed code"; assert_not_out 'MOUNT="${BACKUP_MOUNT'
}
test_an_unmounted_drive_is_reported_before_anything_else() { require_linux || return 0; rs_world; touch "$SB/notmounted"; rr list; assert_rc 1; assert_err "not mounted"; assert_not_called restic; }
test_the_wrong_drive_is_refused() { require_linux || return 0; rs_world; rm "$M/.homeserver-backup"; rr list; assert_rc 1; assert_err "not mounted"; }
test_list_shows_snapshots() { require_linux || return 0; rs_world; rr list; assert_rc 0; assert_called 'restic snapshots'; assert_out "ID  Time"; }
test_ls_needs_a_snapshot_and_runs_under_podman_unshare() {
  require_linux || return 0; rs_world; rr ls; assert_rc 2
  rr ls latest /etc; assert_rc 0; assert_called 'podman unshare restic ls -l latest /etc'
}
test_unknown_command_is_usage() { require_linux || return 0; rs_world; rr frobnicate; assert_rc 2; }
test_get_needs_a_snapshot_and_a_folder() { require_linux || return 0; rs_world; rr get latest; assert_rc 2; }
test_get_refuses_to_restore_over_live_data() {
  require_linux || return 0; rs_world; rr get latest "$HOME/homeserver/data"; assert_rc 1; assert_err "scratch folder outside"; assert_not_called 'restic restore'
  rr get latest "$HOME/homeserver"; assert_rc 1
  rr get latest "$M/inside"; assert_rc 1; assert_err "scratch folder outside"
}
test_get_refuses_a_folder_that_is_not_empty() {
  require_linux || return 0; rs_world; mkdir -p "$SB/scratch"; echo x > "$SB/scratch/f"; rr get latest "$SB/scratch"; assert_rc 1; assert_err "not empty"
}
test_get_restores_into_a_new_folder_and_says_how_to_copy_back() {
  require_linux || return 0; rs_world; export WITH_FILE=1; rr get latest "$SB/scratch" "$HOME/homeserver/data"; assert_rc 0
  assert_called "restic restore latest --target $SB/scratch --include $HOME/homeserver/data"; assert_out "Restored into $SB/scratch"; assert_out "podman unshare cp -a"
  assert_file "$SB/scratch$HOME/homeserver/data/a.txt"
}
test_get_accepts_an_existing_empty_folder() { require_linux || return 0; rs_world; mkdir -p "$SB/empty"; rr get latest "$SB/empty"; assert_rc 0; }

test_db_fetches_and_checks_the_dump_and_changes_nothing() {
  require_linux || return 0; rs_world; rr db immich; assert_rc 0
  assert_out "Dump restored and checked"; assert_out "Nothing was changed"; assert_not_called 'systemctl'; assert_not_called 'psql'
  assert_called "--include $SB/dumps/immich.sql.gz"; assert_called "--include $SB/dumps/immich-roles.sql.gz"
  [ -n "$(ls -d "$HOME"/restore-* 2>/dev/null)" ] || _fail "no restore-<time> folder was made in the home folder"
}
test_db_takes_a_snapshot_id() { require_linux || return 0; rs_world; rr db nextcloud abc123; assert_rc 0; assert_called 'restic restore abc123 '; }
test_db_unknown_name_is_usage() { require_linux || return 0; rs_world; rr db mysql; assert_rc 2; rr db; assert_rc 2; }
test_db_without_a_dump_in_the_snapshot_fails() {
  require_linux || return 0; rs_world; rm -rf "$FB$SB/dumps"; rr db immich; assert_rc 1; assert_err "No immich dump in snapshot"
}
test_db_refuses_a_damaged_dump() {
  require_linux || return 0; rs_world; echo "not gzip" > "$FB$SB/dumps/immich.sql.gz"; rr db immich; assert_rc 1; assert_err "damaged or incomplete"
}
test_db_refuses_a_cut_off_dump() {
  require_linux || return 0; rs_world; echo "-- cut off" | gzip > "$FB$SB/dumps/immich.sql.gz"; rr db immich; assert_rc 1; assert_err "damaged or incomplete"
}
test_db_load_needs_the_typed_confirmation() {
  require_linux || return 0; rs_world; run_in "yes please" bash "$R" db immich --load; assert_rc 1; assert_out "Cancelled"
  assert_not_called 'systemctl'; assert_not_called 'DROP DATABASE'
}
test_db_load_replaces_the_database_in_the_safe_order() {
  require_linux || return 0; rs_world; run_in "REPLACE immich" bash "$R" db immich --load; assert_rc 0; assert_out "Loaded. immich-server is starting"
  assert_called 'systemctl --user stop immich-server.service'; assert_called 'podman exec immich-database sh -c psql -U .* -d postgres -q -c'
  assert_called 'DROP DATABASE'; assert_called 'systemctl --user start immich-server.service'
  assert_before 'stop immich-server' 'DROP DATABASE'; assert_before 'DROP DATABASE' 'start immich-server'
  assert_before 'exec -i immich-database sh -c psql -U .* -d postgres -q$' 'DROP DATABASE'
}
test_db_load_yes_skips_the_question_for_the_rebuild_script() {
  require_linux || return 0; rs_world; rr db nextcloud --load --yes; assert_rc 0
  assert_called 'systemctl --user stop nextcloud.service'; assert_called 'exec nextcloud-database'; assert_called 'systemctl --user start nextcloud.service'
}
test_db_load_without_a_roles_dump_still_loads_and_says_so() {
  require_linux || return 0; rs_world; rm "$FB$SB/dumps/immich-roles.sql.gz"; rr db immich --load --yes; assert_rc 0; assert_out "no roles dump"; assert_called 'DROP DATABASE'
}
run_tests "$@"
