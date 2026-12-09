#!/usr/bin/env bash
# backup/host-snapshot.sh: runs as root at night to copy /etc and friends where the normal-user backup can read them.
# tar is a stand-in (the real one would try to read the whole of /etc); everything else runs for real, as the current user.
. "$(dirname "$0")/lib.sh"
H="$REPO/backup/host-snapshot.sh"
setup() {
  OWNER="$(id -un)"; export HOST_SNAPSHOT_DIR="$SB/out"
  stub tar 'out=""; while [ $# -gt 0 ]; do case "$1" in -czf) out="$2"; shift ;; esac; shift; done; [ -n "$out" ] && echo archive > "$out"; exit "${TAR_RC:-0}"'
  stub sudo 'exit 0'
}
snap() { run bash "$H" "$OWNER"; }

test_writes_the_archives_the_stamp_and_the_facts() {
  require_linux || return 0; setup; snap; assert_rc 0
  assert_file "$SB/out/etc.tar.gz"; assert_file "$SB/out/state.tar.gz"; assert_file "$SB/out/STAMP"; assert_dir "$SB/out/info"
  local f; for f in os-release.txt uname.txt packages-manual.txt disks.txt network.txt enabled-units.txt firewall.txt linger.txt podman-images.txt; do assert_file "$SB/out/info/$f"; done
  assert_out "host snapshot written to $SB/out"
}
test_the_stamp_is_the_current_time() {
  require_linux || return 0; setup; local t0; t0=$(date +%s); snap; assert_rc 0
  local s; s=$(cat "$SB/out/STAMP"); [ "$s" -ge "$t0" ] && [ "$s" -le $(( $(date +%s) + 1 )) ] || _fail "STAMP $s is not now"
}
test_the_output_is_private_to_the_owner() { require_linux || return 0; setup; snap; assert_rc 0; assert_mode "$SB/out" 700; assert_mode "$SB/out/STAMP" 600; assert_mode "$SB/out/etc.tar.gz" 600; }
test_etc_and_the_secret_state_are_what_gets_archived() {
  require_linux || return 0; setup; snap; assert_rc 0; assert_called 'tar -C / -czf .*/etc.tar.gz etc'; assert_called 'tar -C / -czf .*/state.tar.gz'
}
test_tar_exit_1_changed_while_reading_is_fine() { require_linux || return 0; setup; export TAR_RC=1; snap; assert_rc 0; assert_file "$SB/out/STAMP"; }
test_a_real_tar_failure_stops_before_the_stamp() { require_linux || return 0; setup; export TAR_RC=2; snap; assert_rc 1; assert_no_file "$SB/out/STAMP" "a half-made snapshot must not look fresh"; }
test_a_failing_fact_command_does_not_stop_the_snapshot() { require_linux || return 0; setup; stub apt-mark 'exit 9'; snap; assert_rc 0; assert_file "$SB/out/STAMP"; }
test_podman_images_are_listed_as_the_owner_not_root() { require_linux || return 0; setup; snap; assert_called "sudo -u $OWNER podman images --digests"; }
test_temp_files_are_cleaned_up() { require_linux || return 0; setup; snap; assert_rc 0; assert_eq 0 "$(ls -A "$SB/out" | grep -c '^\.tmp')" "temp folders left"; }
test_running_twice_replaces_the_info_and_keeps_one_copy() {
  require_linux || return 0; setup; snap; echo stale > "$SB/out/info/stale.txt"; snap; assert_rc 0; assert_no_file "$SB/out/info/stale.txt"
}
test_a_user_name_is_required() { require_linux || return 0; setup; run bash "$H"; [ "$RC" != 0 ] || _fail "must fail without a user"; assert_err "usage: homeserver-host-snapshot <user>"; }
test_an_unknown_user_is_refused() { require_linux || return 0; setup; run bash "$H" no-such-user-xyz; assert_rc 1; assert_err "no such user"; assert_no_file "$SB/out"; }
run_tests "$@"
