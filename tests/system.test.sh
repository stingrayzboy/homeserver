#!/usr/bin/env bash
# scripts/module.sh remove / install for the system modules (shared folders, web console, TV box, backups): packages, root-owned files, accounts and timers.
# The machine is pretend (tests/lib_lifecycle.sh: a root folder for /etc and /usr/local, sudo, apt-get, userdel and systemctl that log what they are asked); the real manifests and scripts are used.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_lifecycle.sh"
RM() { mod remove "$@" --yes; }
adopt_as() { mod adopt --source "$1" >/dev/null; }
pkgs() { sort "$SB/pkgs" | tr '\n' ' '; }

test_a_dry_run_lists_every_step_that_needs_administrator_rights_and_changes_nothing() {
  lc_sys_world; sys_install nas console; sys_pre nas ""; sys_pre console ""; adopt_as installer; : > "$SB/cmds.log"
  mod remove nas console --dry-run; assert_rc 0; assert_out "THE PLAN (keep data)"; assert_out "would: stop and disable smbd.service (needs administrator rights)"; assert_out "would: remove /etc/cockpit/cockpit.conf (needs administrator rights)"
  assert_out "would: remove the packages:"; assert_out "(dry run: nothing was changed)"
  assert_eq "" "$(cmds | grep -v '^systemctl cat' || true)" "nothing was asked of the machine"; [ -f "$SR/etc/cockpit/cockpit.conf" ] || _fail "a file went in a dry run"; assert_contains "$(pkgs)" "cockpit"
}
test_only_the_packages_the_installer_added_go_and_one_that_was_already_there_stays() {
  lc_sys_world; sys_install nas; sys_pre nas "samba"; adopt_as installer
  RM nas; assert_rc 0; assert_out "kept the package samba (it was already installed before this project)"; assert_out "remove the packages: smbclient smartmontools"
  assert_contains "$(pkgs)" "samba"; assert_not_contains "$(pkgs)" "smbclient"; assert_not_contains "$(pkgs)" "smartmontools"; assert_contains "$(cmds)" "apt-get remove -y -qq smbclient smartmontools"
  assert_out "checked: nothing of nas is installed or running any more"
}
test_your_settings_are_kept_by_default_and_the_original_file_is_put_back_only_when_its_package_stays() {
  lc_sys_world; sys_install nas; sys_pre nas ""; adopt_as installer
  RM nas; assert_out "kept your settings: /etc/samba/smb.conf"; [ -f "$SR/etc/samba/smb.conf" ] || _fail "smb.conf was removed in keep mode"
  lc_sys_world; sys_install nas; sys_pre nas "samba smbclient smartmontools"; adopt_as installer
  RM nas --delete-data --confirm-delete nas; assert_rc 0; assert_out "put back the file that was there before: /etc/samba/smb.conf"; assert_eq "[global]" "$(cat "$SR/etc/samba/smb.conf")" "the original is back"; assert_contains "$(pkgs)" "samba"
  lc_sys_world; sys_install nas; sys_pre nas ""; adopt_as installer
  RM nas --delete-data --confirm-delete nas; assert_rc 0; assert_contains "$(cmds)" "apt-get purge -y -qq samba smbclient smartmontools"; assert_not_out "put back the file"
  [ ! -e "$SR/etc/samba/smb.conf" ] && [ ! -e "$SR/etc/samba/smb.conf.before-homeserver" ] || _fail "a settings file was left after the package was purged"
}
test_a_server_set_up_before_receipts_does_not_lose_packages_unless_asked() {
  lc_sys_world; sys_install nas; adopt_as inferred
  RM nas; assert_out "kept the package samba (this server was set up before receipts"; assert_contains "$(pkgs)" "samba"; assert_not_contains "$(cmds)" "apt-get remove"
  assert_out "stop and disable smbd.service"
  lc_sys_world; sys_install nas; adopt_as inferred
  RM nas --remove-packages; assert_contains "$(cmds)" "apt-get remove -y -qq samba smbclient smartmontools"; assert_not_contains "$(pkgs)" "samba"
}
test_a_module_taken_off_on_purpose_is_not_reported_installed_because_its_kept_settings_remain() {
  lc_sys_world; sys_install nas; adopt_as inferred; mod status; assert_out "nas         installed"
  RM nas; assert_rc 0; mod status; assert_out "nas         found"; [ -f "$SR/etc/samba/smb.conf" ] || _fail "settings were not kept"
  mod install nas; assert_rc 0; mod status; assert_out "nas         installed"
}
test_what_a_keep_removal_left_behind_can_be_deleted_later() {
  lc_sys_world; lc_install jellyfin; sys_install settop; sys_pre settop ""; adopt_as installer
  RM settop; assert_out "kept the account kodi"; : > "$SB/cmds.log"; sed -i '/^kodi$/d;' "$SB/users"; echo kodi >> "$SB/users"
  RM settop; assert_rc 0; assert_out "was taken off earlier and its data was kept"; assert_not_contains "$(cmds)" "userdel"
  RM settop --delete-data --confirm-delete settop; assert_rc 0; assert_contains "$(cmds)" "userdel -r kodi"; [ ! -e "$HOME/.config/homeserver/removed/settop" ] || _fail "the note stayed after everything was deleted"
  RM settop --delete-data --confirm-delete settop; assert_out "not installed"
}
test_the_plan_before_the_real_run_says_the_same_thing_about_packages() {
  lc_sys_world; sys_install nas
  mod remove nas --dry-run; assert_out "kept the package samba (this server was set up before receipts"
}
test_a_package_with_nothing_of_ours_set_up_is_left_completely_alone() {
  lc_sys_world; echo samba >> "$SB/pkgs"; : > "$SB/cmds.log"
  RM nas; assert_rc 0; assert_out "nothing was set up by this project"; assert_eq "" "$(cmds | grep -v '^systemctl cat\|^sudo -n' || true)" "nothing was done"
}
test_a_package_another_installed_module_lists_is_not_removed() {
  lc_sys_world; sys_install nas; sys_pre nas ""; adopt_as installer
  mkdir -p "$FAKE/modules/other"; printf 'TITLE="Other"\nSUMMARY="x"\nKIND=system\nORDER=95\nDETECT_FILES="/etc/other.conf"\nSYS_PACKAGES="smartmontools"\n' > "$FAKE/modules/other/module.conf"; sys_put /etc/other.conf
  RM nas; assert_out "kept the package smartmontools (another installed module needs it)"; assert_contains "$(pkgs)" "smartmontools"; assert_not_contains "$(pkgs)" "smbclient"
}
test_the_web_console_goes_with_its_socket_and_what_was_installed_alongside_stays_unless_asked() {
  lc_sys_world; sys_install console; sys_pre console ""; adopt_as installer
  RM console; assert_rc 0; assert_out "stop and disable cockpit.socket"; [ ! -e "$SR/etc/systemd/system/cockpit.socket.d" ] || _fail "the socket setting stayed"; [ ! -e "$SR/etc/cockpit/cockpit.conf" ] || _fail "cockpit.conf stayed"
  assert_out "sudo apt autoremove"; assert_not_contains "$(cmds)" "autoremove -y"
  lc_sys_world; sys_install console; sys_pre console ""; adopt_as installer
  RM console --autoremove; assert_contains "$(cmds)" "apt-get autoremove -y -qq"
}
test_the_tv_box_keeps_its_account_and_removes_it_with_the_data() {
  lc_sys_world; lc_install jellyfin; sys_install settop; sys_pre settop ""; adopt_as installer
  RM settop; assert_rc 0; assert_out "kept the account kodi"; assert_contains "$(cmds)" "systemctl start getty@tty7.service"; [ ! -e "$SR/etc/systemd/system/kodi-appliance.service" ] || _fail "the kodi unit stayed"; [ ! -e "$SR/etc/kodi-appliance" ] || _fail "/etc/kodi-appliance stayed"; assert_not_contains "$(cmds)" "userdel"
  lc_sys_world; lc_install jellyfin; sys_install settop; sys_pre settop ""; adopt_as installer
  RM settop --delete-data --confirm-delete settop; assert_contains "$(cmds)" "userdel -r kodi"
}
test_the_media_module_cannot_go_while_the_tv_box_needs_it() {
  lc_sys_world; lc_all; sys_install settop; adopt_as installer
  RM media; assert_rc 1; assert_err "settop needs it"
  RM settop media; assert_rc 0
}
test_backups_stop_their_timers_but_the_drive_the_repository_and_the_password_are_never_touched() {
  lc_sys_world; sys_install backup; sys_pre backup ""; adopt_as installer
  RM backup --delete-data --confirm-delete backup; assert_rc 0
  assert_out "stop and disable the timer homeserver-backup.timer"; [ ! -e "$HOME/.config/systemd/user/homeserver-backup.timer" ] || _fail "the timer file stayed"; [ ! -e "$SR/usr/local/sbin/homeserver-host-snapshot" ] || _fail "the root snapshot script stayed"
  [ ! -e "$HOME/homelab/backup" ] || _fail "the scripts stayed"; [ ! -e "$HOME/backup-host" ] || _fail "the host snapshots were not deleted with the data"
  [ -f "$HOME/homeserver/appdata/backup/restic-password" ] || _fail "the encryption password was deleted"; assert_out "never deleted"; assert_out "without it the backups cannot be opened"
}
test_backup_snapshots_are_kept_when_the_data_is_kept() {
  lc_sys_world; sys_install backup; sys_pre backup ""; adopt_as installer
  RM backup; assert_rc 0; assert_out "kept your data: $HOME/backup-host"; [ -f "$HOME/backup-host/etc.tar" ] || _fail "snapshots were deleted in keep mode"
}
test_a_package_that_will_not_go_is_reported_and_the_marker_stays_so_a_rerun_finishes() {
  lc_sys_world; sys_install console; sys_pre console ""; adopt_as installer
  stub apt-get 'echo "apt-get $*" >> "$SB/cmds.log"; exit 100'
  RM console; assert_rc 1; assert_out "LEFT: the package cockpit is still installed"; assert_out "Finished with problems"; [ -f "$HOME/.config/homeserver/removing/console.state" ] || _fail "no marker was kept"
}
test_remote_access_is_no_longer_refused_it_is_a_module_like_the_others() {
  lc_sys_world; RM remote; assert_rc 0; assert_out "nothing was set up by this project"; mod install remote; assert_rc 0; assert_out "remote is installed."; assert_file_has "$SB/installer.log" "installer setup-tailscale.sh"
}
test_removing_everything_takes_the_system_modules_too_in_reverse_order() {
  lc_sys_world; lc_all; lc_data; sys_install nas console settop; sys_install backup; adopt_as installer; for m in nas console settop backup; do sys_pre "$m" ""; done; adopt_as installer
  RM --all; assert_rc 0; local prev=0 m n; for m in backup console nas settop monitoring media; do n="$(printf '%s\n' "$O" | grep -n "^Removing $m " | head -1 | cut -d: -f1)"; [ -n "$n" ] && [ "$n" -gt "$prev" ] || _fail "$m is not removed after the one before it (order of the Removing lines)"; prev="$n"; done
  assert_eq "" "$(units)" "no unit is left"
}
test_installing_a_system_module_records_what_was_on_the_machine_before_its_installer_ran() {
  lc_sys_world; echo samba >> "$SB/pkgs"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" smbclient smartmontools >> "$SB/pkgs"; mkdir -p "$HS_LC_SYSROOT/etc/samba"; echo "[Movies]" > "$HS_LC_SYSROOT/etc/samba/smb.conf"\n' > "$HS_INSTALLERS/setup-nas.sh"
  mod install nas; assert_rc 0; assert_out "nas is installed."
  local r="$HOME/.config/homeserver/receipts/nas"; assert_file_has "$r.receipt" "SOURCE=installer"; assert_file_has "$r.receipt" 'PACKAGES_BEFORE="samba"'; assert_file_has "$r.receipt" 'PACKAGES_ADDED="smbclient smartmontools"'
}
test_an_installer_that_fails_leaves_no_receipt_behind() {
  lc_sys_world; touch "$SB/installer-fails"
  mod install nas; assert_rc 1; assert_err "is not recorded as installed"; [ ! -e "$HOME/.config/homeserver/receipts/nas.receipt" ] || _fail "a receipt was written for an install that failed"
}
test_a_dry_run_install_runs_nothing() {
  lc_sys_world; mod install console nas --dry-run; assert_rc 0; assert_out "console: would run scripts/setup-console.sh"; [ ! -d "$HOME/.config/homeserver/receipts" ] || _fail "something was recorded"
}
run_tests "$@"
