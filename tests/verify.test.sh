#!/usr/bin/env bash
# backup/verify.sh: the weekly proof that the backup restores. restic is a stand-in that serves files from a pretend backup folder;
# the sampling and comparison code (python3, cmp, gzip) is real.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_backup.sh"
V="$REPO/backup/verify.sh"
prom() { grep "^$1 " "$SB/prom/backup_verify.prom" | cut -d' ' -f2; }

vf_world() {
  bk_world; HS="$HOME/homeserver"; FB="$SB/fake_backup"; export VERIFY_SAMPLE=20
  mkdir -p "$FB$SB/dumps" "$FB$HS/data/p" "$HS/data/p"
  local n; for n in immich nextcloud; do printf -- '-- PostgreSQL database dump complete\n' | gzip > "$FB$SB/dumps/$n.sql.gz"; printf -- '-- PostgreSQL database cluster dump complete\n' | gzip > "$FB$SB/dumps/$n-roles.sql.gz"; done
  local i; for i in 1 2 3 4 5; do echo "photo number $i" > "$HS/data/p/$i.jpg"; cp "$HS/data/p/$i.jpg" "$FB$HS/data/p/$i.jpg"; done
  export FB HS
  stub restic 'case "$1" in
      check) echo "check $*" >> "$CALLS"; exit "${CHECK_RC:-0}" ;;
      ls) [ -n "$LS_FAIL" ] && exit 1; shift; while [ $# -gt 0 ] && [ "$1" != latest ]; do shift; done; shift; roots=("$@")
          echo "{\"struct_type\":\"snapshot\",\"time\":\"2099-01-01T00:00:00.123456789Z\"}"
          while read -r f; do p="${f#$FB}"; for r in "${roots[@]}"; do case "$p" in "$r"/*) echo "{\"type\":\"file\",\"path\":\"$p\",\"size\":$(wc -c < "$f" | tr -d " ")}" ;; esac; done; done < <(find "$FB" -type f) ;;
      restore) shift; target=""; incs=(); while [ $# -gt 0 ]; do case "$1" in --target) target="$2"; shift ;; --include) incs+=("$2"); shift ;; esac; shift; done
          case "$target" in */files) [ -n "$RESTORE_FILES_FAIL" ] && exit 1 ;; esac
          echo "restore-includes $target ${#incs[@]}" >> "$CALLS"
          for p in "${incs[@]}"; do [ -e "$FB$p" ] && { mkdir -p "$target$(dirname "$p")"; cp -R "$FB$p" "$target$p"; }; done ;;
    esac; exit 0'
}
vf() { vf_world; run bash "$V"; }

test_a_good_backup_passes_and_writes_the_metrics() {
  require_linux || return 0; vf; assert_rc 0; assert_out "verify OK"; assert_out "4 dump(s) restored and complete"
  assert_eq 0 "$(prom homeserver_backup_verify_status)"; assert_eq 4 "$(prom homeserver_backup_verify_dumps_ok)"
  assert_eq 0 "$(prom homeserver_backup_verify_files_different)"; [ "$(prom homeserver_backup_verify_files_compared)" -ge 1 ] || _fail "no files were compared"
  assert_mode "$SB/prom/backup_verify.prom" 644
}
test_scratch_restores_are_deleted_afterwards() { require_linux || return 0; vf; assert_rc 0; assert_eq 0 "$(ls "$SB/state" | grep -c '^verify\.')" "scratch folders left behind"; }
test_live_files_are_never_touched() {
  require_linux || return 0; vf_world; local before; before=$(cat "$HS"/data/p/*.jpg | cksum); run bash "$V"; assert_rc 0; assert_eq "$before" "$(cat "$HS"/data/p/*.jpg | cksum)"
}
test_an_unmounted_drive_fails_and_says_so_in_the_metrics() {
  require_linux || return 0; vf_world; touch "$SB/notmounted"; run bash "$V"; assert_rc 1; assert_out "the backup drive is not mounted"
  assert_eq 1 "$(prom homeserver_backup_verify_status)"; assert_not_called 'restic check'
}
test_restic_check_failing_fails_the_verify() { require_linux || return 0; vf_world; export CHECK_RC=1; run bash "$V"; assert_rc 1; assert_out "restic check found a problem"; assert_eq 1 "$(prom homeserver_backup_verify_status)"; }
test_a_snapshot_without_dumps_fails() { require_linux || return 0; vf_world; rm -rf "$FB$SB/dumps"; run bash "$V"; assert_rc 1; assert_out "no dumps in the snapshot"; }
test_a_damaged_dump_fails() { require_linux || return 0; vf_world; echo junk > "$FB$SB/dumps/nextcloud.sql.gz"; run bash "$V"; assert_rc 1; assert_out "nextcloud.sql.gz is damaged or incomplete"; }
test_a_restored_file_that_differs_from_the_live_one_fails() {
  require_linux || return 0; vf_world; echo "photo number 9" > "$FB$HS/data/p/1.jpg"   # same size, different bytes: silent corruption
  for i in 2 3 4 5; do rm "$FB$HS/data/p/$i.jpg" "$HS/data/p/$i.jpg"; done
  run bash "$V"; assert_rc 1; assert_out "1 different"; assert_out "differ from the live copy"; assert_eq 1 "$(prom homeserver_backup_verify_files_different)"
}
test_files_changed_since_the_snapshot_are_skipped_not_blamed() {
  require_linux || return 0; vf_world; echo "a much longer line, edited after the snapshot was taken" > "$HS/data/p/1.jpg"; rm "$HS"/data/p/[2-5].jpg
  run bash "$V"; assert_rc 0; assert_eq 0 "$(prom homeserver_backup_verify_files_compared)" "compared"
}
test_files_deleted_since_the_snapshot_are_skipped() { require_linux || return 0; vf_world; rm "$HS"/data/p/*.jpg; run bash "$V"; assert_rc 0; assert_eq 0 "$(prom homeserver_backup_verify_files_different)"; }
test_the_sample_size_is_respected() { require_linux || return 0; vf_world; export VERIFY_SAMPLE=2; run bash "$V"; assert_rc 0; assert_called 'restore-includes .*/files 2$'; }
test_an_empty_backup_of_files_is_ok_with_zero_compared() {
  require_linux || return 0; vf_world; rm -rf "$FB$HS/data/p"; run bash "$V"; assert_rc 0; assert_eq 0 "$(prom homeserver_backup_verify_files_compared)"
}
test_a_failed_file_listing_fails() { require_linux || return 0; vf_world; export LS_FAIL=1; run bash "$V"; assert_rc 1; assert_out "ERR restic ls failed"; }
test_a_failed_sample_restore_fails() { require_linux || return 0; vf_world; export RESTORE_FILES_FAIL=1; run bash "$V"; assert_rc 1; assert_out "ERR restore failed"; }
test_the_read_subset_follows_the_day_of_the_month() {
  require_linux || return 0; vf; assert_rc 0
  if [ "$(date +%-d)" -le 7 ]; then assert_called 'check --read-data-subset=100%'; else assert_called 'check --read-data-subset=10%'; fi
  assert_out "restic check (reading"
}
test_the_read_subset_can_be_overridden() { require_linux || return 0; vf_world; export VERIFY_SUBSET=3%; run bash "$V"; assert_rc 0; assert_called 'check --read-data-subset=3%'; }
# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

test_the_sample_size_comes_from_the_settings() {
  require_linux || return 0; vf_world; unset VERIFY_SAMPLE; usercfg backup 'VERIFY_SAMPLE=3'; run bash "$V"; assert_rc 0; assert_out "restoring and comparing up to 3 random files"
}
test_without_a_setting_the_sample_is_twenty_and_the_subset_follows_the_calendar() {
  require_linux || return 0; vf_world; unset VERIFY_SAMPLE; run bash "$V"; assert_rc 0; assert_out "up to 20 random files"
  if [ "$(date +%-d)" -le 7 ]; then assert_called 'check .*100%'; else assert_called 'check .*10%'; fi
}
test_a_subset_in_the_settings_replaces_the_calendar_rule() {
  require_linux || return 0; vf_world; unset VERIFY_SAMPLE VERIFY_SUBSET; usercfg backup 'VERIFY_SUBSET=25%'; run bash "$V"; assert_rc 0; assert_called 'check .*25%'
}

run_tests "$@"
