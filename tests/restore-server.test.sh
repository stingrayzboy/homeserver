#!/usr/bin/env bash
# backup/restore-server.sh: rebuild a whole server from the backup. Plan mode (the default) must change nothing; --apply is exercised
# with --root, which puts the /etc files under a sandbox folder instead of /.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_backup.sh"
RS="$REPO/backup/restore-server.sh"

rsrv_world() {
  bk_world; PW="$SB/pw"; REPO_D="$SB/mnt/restic"
  stub restic 'echo "env RESTIC_REPOSITORY=$RESTIC_REPOSITORY" >> "$CALLS"
    case "$1" in
      snapshots) printf "[{\"short_id\":\"abc12345\",\"time\":\"2026-12-01T03:30:00.123Z\",\"hostname\":\"homeserver\",\"paths\":[\"%s\",\"%s\"]}]\n" "${SNAP_HOME:-$HOME}/homeserver" "$HOME/homelab" ;;
      restore) echo "Summary: Restored 12 files/dirs (1.0 MiB) in 0:01" ;;
    esac; exit 0'
  stub sudo 'exit 0'; stub apt-get 'exit 0'; stub lspci 'echo "00:02.0 VGA compatible controller: Intel Corporation UHD Graphics 630"'
  stub tailscale 'exit 0'
  rm -rf "$HOME/homeserver"      # bk_world made it; a rebuild starts from an empty one
  mkdir -p "$HOME/.config/containers/systemd"
}
mk_host_snapshot() {   # a pretend ~/backup-host with real tarballs, as host-snapshot.sh writes them
  local t="$SB/tree"; mkdir -p "$t/etc/ssh" "$t/etc/samba" "$t/etc/containers/systemd" "$t/var/lib/samba/private" "$t/var/lib/tailscale" "$t/usr/local/sbin" "$t/etc/apt/apt.conf.d"
  echo oldhost > "$t/etc/hostname"; echo "hostkey" > "$t/etc/ssh/ssh_host_ed25519_key"; echo "hostkey.pub" > "$t/etc/ssh/ssh_host_ed25519_key.pub"
  echo "[global]" > "$t/etc/samba/smb.conf"; echo "DEVICESCAN" > "$t/etc/smartd.conf"; echo "[Container]" > "$t/etc/containers/systemd/smartctl-exporter.container"
  echo "$(id -un):100000:65536" > "$t/etc/subuid"; echo fstab > "$t/etc/fstab"; echo secrets > "$t/var/lib/samba/private/passdb.tdb"; echo ts > "$t/var/lib/tailscale/tailscaled.state"
  echo "#!/bin/sh" > "$t/usr/local/sbin/homeserver-host-snapshot"
  mkdir -p "$HOME/backup-host/info"; tar -czf "$HOME/backup-host/etc.tar.gz" -C "$t" etc; tar -czf "$HOME/backup-host/state.tar.gz" -C "$t" var usr
  echo "uname" > "$HOME/backup-host/info/uname.txt"
}
plan() { run bash "$RS" --password-file "$SB/pw" --mount "$SB/mnt" "$@"; }

test_a_mode_is_required() {
  require_linux || return 0; rsrv_world; run bash "$RS"; assert_rc 2; assert_err "--mode disaster"; run bash "$RS" --mode nonsense; assert_rc 2
}
test_unknown_option_and_help() {
  require_linux || return 0; rsrv_world; run bash "$RS" --bogus; assert_rc 2; assert_err "unknown option"
  run bash "$RS" --help; assert_rc 0; assert_out "--mode disaster"; assert_out "--skip a,b"; assert_not_out 'here="$(cd' "help printed code"; assert_not_out "while [ \$# -gt 0 ]"
}
test_refuses_root() { require_linux || return 0; rsrv_world; stub id 'if [ "$1" = -u ]; then echo 0; else exec /usr/bin/id "$@"; fi'; plan --mode disaster; assert_rc 1; assert_err "not root"; }
test_needs_the_backup_password_file() {
  require_linux || return 0; rsrv_world; rm "$SB/pw"; plan --mode disaster; assert_rc 1; assert_err "No backup password at"
}
test_the_password_file_must_be_private() { require_linux || return 0; rsrv_world; chmod 644 "$SB/pw"; plan --mode disaster; assert_rc 1; assert_err "must be mode 600"; }
test_no_drive_and_no_label_is_an_error() {
  require_linux || return 0; [ ! -e /dev/disk/by-label/hs-backup ] || { skip "this machine has a drive labelled hs-backup"; return 0; }
  rsrv_world; touch "$SB/notmounted"; plan --mode disaster; assert_rc 1; assert_out "Trying its label"; assert_err "No drive labelled hs-backup"
}
test_a_repo_dir_replaces_the_drive_check() {
  require_linux || return 0; rsrv_world; touch "$SB/notmounted"; mkdir -p "$SB/copy"; touch "$SB/copy/config"
  plan --mode clone --repo-dir "$SB/copy"; assert_rc 0; assert_not_out "Trying its label"; assert_called "RESTIC_REPOSITORY=$SB/copy"
}
test_a_backup_from_a_different_home_folder_is_refused() {
  require_linux || return 0; rsrv_world; export SNAP_HOME=/home/someone-else; plan --mode disaster; assert_rc 1; assert_err "different home folder"
}
test_a_wrong_password_or_missing_snapshot_is_reported() {
  require_linux || return 0; rsrv_world; stub restic 'case "$1" in snapshots) exit 1 ;; esac'; plan --mode disaster; assert_rc 1; assert_err "Cannot open the backup"
}
test_a_server_that_already_has_data_is_not_overwritten() {
  require_linux || return 0; rsrv_world; mkdir -p "$HOME/homeserver"; echo x > "$HOME/homeserver/file"
  plan --mode disaster; assert_rc 1; assert_err "already has files"
  plan --mode disaster --force; assert_rc 0
  plan --mode disaster --skip data; assert_rc 0
}
test_plan_mode_changes_nothing_and_says_so() {
  require_linux || return 0; rsrv_world; plan --mode disaster; assert_rc 0
  assert_out "Plan only: nothing is changed"; assert_out "(plan) sudo apt-get install"; assert_out "(plan) podman unshare restic restore latest --target /"
  assert_not_called '^sudo'; assert_not_called '^apt-get'; assert_not_called 'restic restore'; assert_no_file "$HOME/homelab" "plan must not create folders"
  assert_out "Backup: snapshot abc12345 from 2026-12-01 03:30:00, taken on host homeserver"
}
test_plan_shows_all_six_phases_in_order() {
  require_linux || return 0; rsrv_world; plan --mode disaster; local p; p=$(printf '%s' "$O" | grep -n -E '^(1\. Packages|2\. Data|3\. Machine|4\. Start|5\. Databases|6\. Start everything)' | cut -d: -f1 | tr '\n' ' ')
  [ "$(echo $p | wc -w | tr -d ' ')" = 6 ] || _fail "expected six phases, saw: $p"
}
test_skip_removes_the_named_phases() {
  require_linux || return 0; rsrv_world; plan --mode disaster --skip packages,data,host,databases,services; assert_rc 0
  assert_not_out "1. Packages"; assert_not_out "2. Data"; assert_not_out "3. Machine"; assert_not_out "5. Databases"; assert_out "Done"
}
test_disaster_restores_the_machine_identity_and_clone_does_not() {
  require_linux || return 0; rsrv_world
  plan --mode disaster; assert_out "ssh_host_ed25519_key"; assert_out "etc/hostname"; assert_out "var/lib/tailscale"
  plan --mode clone; assert_not_out "ssh_host_ed25519_key"; assert_not_out "etc/hostname"; assert_not_out "var/lib/tailscale"
  assert_out "etc/samba"; assert_out "etc/containers/systemd"
}
test_neither_mode_restores_fstab_or_netplan_or_passwd() {
  require_linux || return 0; rsrv_world; plan --mode disaster; assert_out "Not restored in either mode"
  local from; from=$(printf '%s' "$O" | grep 'From etc.tar.gz'); assert_not_contains "$from" fstab; assert_not_contains "$from" netplan; assert_not_contains "$from" passwd
}
test_installs_the_intel_video_driver_only_on_intel() {
  require_linux || return 0; rsrv_world; plan --mode disaster; assert_out "intel-media-va-driver"
  stub lspci 'echo "00:02.0 VGA compatible controller: NVIDIA Corporation"'; plan --mode disaster; assert_not_out "intel-media-va-driver"
}
test_apply_needs_the_typed_word() {
  require_linux || return 0; rsrv_world; run_in "no thanks" bash "$RS" --mode disaster --apply --password-file "$SB/pw" --mount "$SB/mnt" --root "$SB/root"; assert_rc 1; assert_out "Cancelled"; assert_not_called 'restic restore'
}
test_apply_disaster_restores_files_and_identity_under_the_root() {
  require_linux || return 0; rsrv_world; mk_host_snapshot
  run_in "REBUILD" bash "$RS" --mode disaster --apply --skip packages,databases,services --password-file "$SB/pw" --mount "$SB/mnt" --root "$SB/root"; assert_rc 0
  assert_called 'restic restore latest --target /'; assert_file "$SB/root/etc/samba/smb.conf"; assert_file "$SB/root/etc/ssh/ssh_host_ed25519_key"; assert_eq oldhost "$(cat "$SB/root/etc/hostname")"
  assert_file "$SB/root/var/lib/tailscale/tailscaled.state"; assert_file "$SB/root/var/lib/samba/private/passdb.tdb"
  assert_no_file "$SB/root/etc/fstab" "fstab must never be restored"; assert_no_file "$SB/root/etc/subuid"
  assert_file "$HOME/restore-host-reference/etc/fstab" "the old files are kept for reading"
}
test_apply_clone_leaves_the_identity_out() {
  require_linux || return 0; rsrv_world; mk_host_snapshot
  run_in "REBUILD" bash "$RS" --mode clone --apply --skip packages,databases,services --password-file "$SB/pw" --mount "$SB/mnt" --root "$SB/root"; assert_rc 0
  assert_file "$SB/root/etc/samba/smb.conf"; assert_no_file "$SB/root/etc/ssh/ssh_host_ed25519_key" "a clone must not share SSH host keys"
  assert_no_file "$SB/root/etc/hostname"; assert_no_file "$SB/root/var/lib/tailscale/tailscaled.state" "a clone must not share the Tailscale identity"
  assert_out "A clone: set its hostname"
}
test_apply_stops_when_the_restore_does_not_finish() {
  require_linux || return 0; rsrv_world; stub restic 'case "$1" in snapshots) printf "[{\"short_id\":\"a\",\"time\":\"2026-12-01T03:30:00Z\",\"hostname\":\"h\",\"paths\":[\"%s\"]}]\n" "$HOME/homeserver" ;; restore) echo "Fatal: out of space" ;; esac; exit 0'
  run_in "REBUILD" bash "$RS" --mode disaster --apply --skip packages,host,databases,services --password-file "$SB/pw" --mount "$SB/mnt" --root "$SB/root"; assert_rc 1; assert_err "restore did not finish"
}
test_apply_without_the_host_snapshot_explains_why() {
  require_linux || return 0; rsrv_world
  run_in "REBUILD" bash "$RS" --mode disaster --apply --skip packages,data,databases,services --password-file "$SB/pw" --mount "$SB/mnt" --root "$SB/root"; assert_rc 1; assert_err "No $HOME/backup-host/etc.tar.gz"
}
run_tests "$@"
