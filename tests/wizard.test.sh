#!/usr/bin/env bash
# brand.conf, the management command, the wizard screens and the way into the databases (scripts/dominara, wizard.sh, db.sh, install-command.sh, lib/wizard.sh).
# The machine is pretend (tests/lib_lifecycle.sh); the hardware is a saved machine (tests/fixtures/machines); screens are driven in the number-key mode a pipe gets.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_lifecycle.sh"
FX="$TESTS_DIR/fixtures/machines"
# D args... : the management command, on a pretend machine whose units live in the home folder (where the scripts look)
D()  { run env HS_PROBE_ROOT="$FX/${MACHINE:-elitedesk-after}/root" HS_PROBE_FIXTURE="$FX/${MACHINE:-elitedesk-after}" HS_WIZARD_PASS="--no-start" LC_ALL=C.UTF-8 TERM=dumb bash "$FAKE/scripts/dominara" "$@"; }
DI() { local input="$1"; shift; run_in "$input" env HS_PROBE_ROOT="$FX/${MACHINE:-elitedesk-after}/root" HS_PROBE_FIXTURE="$FX/${MACHINE:-elitedesk-after}" HS_WIZARD_PASS="--no-start" LC_ALL=C.UTF-8 TERM=dumb bash "$FAKE/scripts/dominara" "$@"; }
world() { lc_sys_world; UD="$HOME/.config/containers/systemd"; mkdir -p "$UD"; }

# ---- brand ----
test_the_brand_is_read_from_one_file_and_the_product_is_called_dominara() {
  run bash -c ". '$REPO/lib/brand.sh'; hs_brand_load; echo \"\$HS_BRAND_NAME|\$HS_BRAND_COMMAND\""; assert_out "Dominara|dominara"
}
test_a_broken_brand_file_is_reported_and_safe_words_are_used() {
  printf 'BRAND_NAME="X"\nBRAND_COMMAND="Bad Name"\nWHAT=1\n' > "$SB/b.conf"
  run env HS_BRAND_FILE="$SB/b.conf" bash -c ". '$REPO/lib/brand.sh'; hs_brand_load; echo \"rc=\$? \$HS_BRAND_COMMAND\""; assert_out "rc=1 homeserver"; assert_err "not a setting"; assert_err "BRAND_COMMAND must be"
  run env HS_BRAND_FILE="$SB/none.conf" bash -c ". '$REPO/lib/brand.sh'; hs_brand_load; echo \"rc=\$? \$HS_BRAND_NAME\""; assert_out "rc=0 Home Server"
}

# ---- the command ----
test_help_names_the_command_from_the_brand_and_every_screen() {
  world; D help; assert_rc 0; assert_out "Dominara: Your own server, in your own home"; assert_out "dominara add [MODULE]"; assert_out "dominara db immich|nextcloud"; assert_not_out "<command>"
}
test_version_and_unknown_commands() {
  world; D version; assert_rc 0; assert_out "Dominara (dominara)"; D frobnicate; assert_rc 2; assert_err 'I do not know "frobnicate"'
}
test_the_command_reaches_the_engine_and_the_probe() {
  world; D module list; assert_rc 0; assert_out "media"; D probe --decide; assert_rc 0; assert_out "ok|gpu|"
  D probe; assert_out "What I found:"
}
test_the_link_makes_the_command_work_from_anywhere_and_a_rename_moves_it() {
  world; local bin="$SB/bin"; run env HS_BIN_DIR="$bin" bash "$FAKE/scripts/install-command.sh"; assert_rc 0; assert_out "The command is now:  dominara"; [ -L "$bin/dominara" ] || _fail "no link"
  run env HOME="$HOME" bash -c "'$bin/dominara' version"; assert_out "Dominara (dominara)"
  printf 'BRAND_NAME="Other"\nBRAND_COMMAND=other\n' > "$FAKE/brand.conf"; run env HS_BIN_DIR="$bin" bash "$FAKE/scripts/install-command.sh"; assert_out "Removed the old command: dominara"; [ -L "$bin/other" ] && [ ! -e "$bin/dominara" ] || _fail "the rename did not move the link"
  run env HS_BIN_DIR="$bin" bash "$FAKE/scripts/install-command.sh" --remove; [ ! -e "$bin/other" ] || _fail "not removed"
}
test_the_link_never_overwrites_a_file_that_is_not_its_own() {
  world; local bin="$SB/bin2"; mkdir -p "$bin"; echo mine > "$bin/dominara"; run env HS_BIN_DIR="$bin" bash "$FAKE/scripts/install-command.sh"; assert_rc 1; assert_err "left alone"; assert_eq "mine" "$(cat "$bin/dominara")"
}

# ---- status ----
test_status_shows_each_module_its_state_where_it_came_from_and_its_address() {
  world; lc_install jellyfin; D status --plain; assert_rc 0; assert_out "Stream my movies and music"; assert_out "running"; assert_out "http://"; assert_out ":8096"; assert_out "not installed"; assert_not_out "╭"
  D status; assert_out "dominara add"
}
test_status_changes_nothing() {
  world; lc_install jellyfin; local before; before="$(find "$SB" "$HOME" -type f -not -name calls.log -not -name out.txt -not -name err.txt -not -name cmds.log | sort | xargs cat | wc -c)"
  D status --plain >/dev/null; assert_eq "$before" "$(find "$SB" "$HOME" -type f -not -name calls.log -not -name out.txt -not -name err.txt -not -name cmds.log | sort | xargs cat | wc -c)"
}

# ---- the wizard ----
test_the_wizard_looks_at_the_computer_first_and_stops_when_it_must() {
  world; MACHINE=elitedesk-port-clash D wizard --plain; assert_rc 1; assert_out "Something else on this computer already uses port"; assert_out "I cannot go on until that is fixed. Nothing was changed."; assert_not_out "What should your server do"
}
test_a_dry_run_shows_the_plan_and_the_hardware_reasons_and_installs_nothing() {
  world; MACHINE=elitedesk-before DI $'\n' wizard --plain --dry-run; assert_rc 0
  assert_out "I looked at this computer:"; assert_out "Intel graphics found"; assert_out "This is what I will do"; assert_out "Stream my movies"; assert_out "will be at http://"; assert_out "dry run: nothing will be changed"
  assert_out "set:" ; assert_not_out "Installing"; [ ! -d "$HOME/.config/homeserver/receipts" ] || _fail "a dry run recorded something"
}
test_saying_no_on_the_review_screen_changes_nothing() {
  world; DI $'\nn\n' wizard --plain; assert_rc 0; assert_out "Go ahead and install?"; assert_out "Nothing was changed."; [ ! -f "$HOME/.config/homeserver/wizard/services.conf" ] || _fail "a choice was stored"
}
test_choosing_nothing_is_explained_and_changes_nothing() {
  world; DI $'1 2 6\n\n' wizard --plain; assert_rc 0; assert_out "nothing to do. Nothing was changed."
}
test_a_machine_without_the_basics_is_told_what_will_be_installed_and_gets_them_first() {
  world; MACHINE=nvidia-box D add media --plain --yes; assert_rc 0; assert_out "First, with your administrator password:"; assert_out "Install the basics the containers need: podman curl"; assert_out "start by themselves at boot"
  assert_contains "$(cat "$SB/cmds.log")" "apt-get install -y -qq podman curl"; assert_contains "$(cat "$SB/cmds.log")" "loginctl enable-linger"
}
test_a_machine_that_is_ready_is_not_asked_for_anything_extra() {
  world; printf '%s\n' podman curl >> "$SB/pkgs"; touch "$SB/linger"; MACHINE=nvidia-box D add media --plain --yes; assert_rc 0; assert_not_out "First, with your administrator password:"; assert_not_contains "$(cat "$SB/cmds.log")" "enable-linger"
}
test_intel_graphics_bring_their_video_driver_and_the_groups() {
  world; printf '%s\n' podman curl >> "$SB/pkgs"; touch "$SB/linger"; MACHINE=elitedesk-after D add media --plain --yes; assert_out "intel-media-va-driver vainfo"; assert_contains "$(cat "$SB/cmds.log")" "usermod -aG render,video"
}
test_nothing_is_installed_for_modules_that_install_their_own_packages() {
  world; MACHINE=nvidia-box D add nas --plain --yes; assert_rc 0; assert_not_out "Install the basics"; assert_not_contains "$(cat "$SB/cmds.log")" "install -y -qq podman"
}
test_a_container_module_is_installed_through_bootstrap_with_the_options_the_caller_gave() {
  world; MACHINE=nvidia-box D add media --plain --yes; assert_rc 0; assert_file_has "$HOME/.config/homeserver/wizard/services.conf" 'SERVICES_ENABLED="jellyfin"'; assert_out "Your turn"
}
test_the_wizard_installs_what_was_chosen_through_the_engine_and_ends_with_where_to_go() {
  world; MACHINE=nvidia-box DI $'1 2\n\ny\n' wizard --plain; assert_rc 0   # 1 and 2 untick media and photos (media, photos and nas start ticked), leaving only the shared folders; Enter ends the list; y confirms
  assert_out "This is what I will do"; assert_file_has "$SB/installer.log" "installer setup-nas.sh"; assert_out "Your turn"
}
test_hardware_decisions_become_settings_in_the_wizards_own_layer() {
  world; MACHINE=elitedesk-before DI $'1 2\n\ny\n' wizard --plain; assert_rc 0; assert_file_has "$HOME/.config/homeserver/wizard/host.conf" '"intel"'
  [ ! -f "$HOME/.config/homeserver/host.conf" ] || _fail "the person's own file was written"
}
test_a_small_machine_leaves_out_the_memory_hungry_photo_recognition_and_the_module_is_not_partial() {
  world; MACHINE=vm-small DI $'6\n\ny\n' wizard --plain; assert_rc 0; assert_out "leave out: immich-machine-learning"
  assert_file_has "$HOME/.config/homeserver/wizard/services.conf" "immich-server"; assert_not_contains "$(cat "$HOME/.config/homeserver/wizard/services.conf")" "immich-machine-learning"
  run bash "$FAKE/scripts/module.sh" status; assert_not_out "photos      partial"
}
test_on_a_server_that_is_already_set_up_the_wizard_shows_it_instead_of_starting_over() {
  world; lc_install jellyfin; D wizard --plain; assert_rc 0; assert_out "already has things installed"; assert_out "Stream my movies and music"; assert_not_out "What should your server do"
}

# ---- add, remove, repair ----
test_add_with_a_name_goes_straight_to_the_plan_and_installs_it() {
  world; D add nas --plain --yes; assert_rc 0; assert_file_has "$SB/installer.log" "installer setup-nas.sh"; assert_out "Your turn"
}
test_add_offers_only_what_is_not_installed_yet() {
  world; lc_install jellyfin; DI $'q\n' add --plain; assert_rc 0; assert_not_out "1. [ ] Stream my movies"; assert_out "Back up my family's photos"; assert_out "Nothing was changed."
}
test_remove_asks_keep_or_delete_and_hands_the_plan_to_the_engine() {
  world; lc_install jellyfin; DI $'1\n' remove media --plain --dry-run; assert_rc 0; assert_out "What about your data"; assert_out "THE PLAN (keep data)"; assert_out "would: stop jellyfin"
  DI $'2\n' remove media --plain --dry-run; assert_out "THE PLAN (delete data)"
}
test_remove_from_the_list_takes_only_what_was_ticked_and_keeps_the_data() {
  world; lc_all; lc_data; DI $'1\n\n1\n' remove --plain --yes; assert_rc 0; assert_out "Removing media (keep data)"; assert_not_contains "$(containers)" "jellyfin"; [ -f "$HOME/homeserver/media/movies/keep.txt" ] || _fail "data was deleted"
}
test_remove_with_yes_does_not_stop_to_ask_and_takes_the_safe_answer_which_is_to_keep_the_data() {
  world; lc_all; lc_data; D remove media --plain --yes; assert_rc 0; assert_out "Removing media (keep data)"; assert_not_out "What about your data"; [ -f "$HOME/homeserver/media/movies/keep.txt" ] || _fail "data was deleted"
}
test_the_data_flags_pass_straight_through_to_the_engine() {
  world; lc_all; lc_data; D remove files --plain --yes --delete-data; assert_rc 1; assert_err "needs --confirm-delete files"
  D remove files --plain --yes --delete-data --confirm-delete files; assert_rc 0; assert_out "Removing files (delete data)"; [ ! -e "$HOME/homeserver/data/nextcloud" ] || _fail "the data stayed"
}
test_nothing_to_remove_is_said_plainly() { world; D remove --plain; assert_rc 0; assert_out "There is nothing installed to remove."; }
test_repair_hands_over_to_the_engine() { world; D repair --plain; assert_rc 0; assert_out "Nothing needs repairing"; }

# ---- the way into the databases ----
dbworld() {
  world; export HS_APPDATA="$HOME/homeserver/appdata"; mkdir -p "$HS_APPDATA/immich" "$HS_APPDATA/nextcloud"
  printf 'POSTGRES_PASSWORD=oldpassword1111\nPOSTGRES_USER=immich\nPOSTGRES_DB=immich\n' > "$HS_APPDATA/immich/postgres.env"; printf 'DB_PASSWORD=oldpassword1111\nDB_USERNAME=immich\n' > "$HS_APPDATA/immich/server.env"
  printf 'POSTGRES_PASSWORD=oldpassword2222\nPOSTGRES_USER=nextcloud\n' > "$HS_APPDATA/nextcloud/postgres.env"; printf 'POSTGRES_PASSWORD=oldpassword2222\nNEXTCLOUD_ADMIN_PASSWORD=adminsecret3333\n' > "$HS_APPDATA/nextcloud/server.env"; chmod 600 "$HS_APPDATA"/*/*.env
  printf '%s\n' immich-database nextcloud-database nextcloud > "$SB/ps"; : > "$SB/cmds.log"; : > "$SB/stdin.log"; : > "$SB/php-stdin.log"; rm -f "$SB/psql-fails" "$SB/php-fails"
  stub podman 'echo "podman $*" >> "$SB/cmds.log"
    case "$1" in
      ps) cat "$SB/ps" ;;
      exec) case "$*" in *" php -r "*) cat >> "$SB/php-stdin.log"; [ ! -f "$SB/php-fails" ] || exit 1; printf ok ;; *pg_dump*) [ -f "$SB/dump-empty" ] || echo "-- dump of the database" ;; *"select 1"*) echo 1 ;; *psql*) [ ! -f "$SB/psql-fails" ] || exit 1; case "$*" in *" -i "*) cat >> "$SB/stdin.log" ;; esac ;; esac ;;
    esac; exit 0'
}
DB() { run env HS_APPDATA="$HS_APPDATA" bash "$FAKE/scripts/db.sh" "$@"; }
test_db_help_and_wrong_words_are_explained() { dbworld; DB --help; assert_rc 0; assert_out "reset-password"; DB oracle shell; assert_rc 2; assert_err "which database"; DB immich fly; assert_rc 2; assert_err "what do you want to do"; DB immich dump --nope; assert_rc 2; }
test_db_shell_opens_a_database_prompt_inside_the_container_as_its_own_user() {
  dbworld; DB immich shell; assert_contains "$(cat "$SB/cmds.log")" "podman exec -it immich-database psql -U immich -d immich"
}
test_db_refuses_politely_when_the_database_is_not_running() { dbworld; : > "$SB/ps"; DB immich shell; assert_rc 1; assert_err "is not running"; assert_err "systemctl --user start immich-database"; }
test_a_dump_is_readable_only_by_its_owner_and_an_empty_one_is_not_kept() {
  dbworld; DB nextcloud dump; assert_rc 0; assert_out "readable only by you"; local f; f="$(ls "$HOME"/homeserver/db-dumps/nextcloud-*.sql)"; assert_eq "600" "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")"; assert_eq "700" "$(stat -c %a "$HOME/homeserver/db-dumps" 2>/dev/null || stat -f %Lp "$HOME/homeserver/db-dumps")"
  touch "$SB/dump-empty"; DB immich dump "$SB/out.sql"; assert_rc 1; assert_err "was empty"; [ ! -e "$SB/out.sql" ] || _fail "an empty dump was kept"
}
test_reset_password_shows_the_plan_and_a_dry_run_changes_nothing() {
  dbworld; DB immich reset-password --dry-run; assert_rc 0; assert_out "THE PLAN"; assert_out "restart immich-server"; assert_out "dry run: nothing was changed"; assert_not_contains "$(cat "$SB/cmds.log")" "ALTER"
  assert_eq "oldpassword1111" "$(sed -n 's/^POSTGRES_PASSWORD=//p' "$HS_APPDATA/immich/postgres.env")"
  DB nextcloud reset-password --dry-run; assert_out "config.php"
}
test_reset_password_needs_a_yes() { dbworld; DB immich reset-password; assert_rc 1; assert_err "--yes"; assert_eq "oldpassword1111" "$(sed -n 's/^DB_PASSWORD=//p' "$HS_APPDATA/immich/server.env")"; }
test_reset_password_changes_the_database_and_both_files_together_and_never_shows_the_password() {
  dbworld; DB immich reset-password --yes; assert_rc 0; assert_out "The new password works"; assert_out "never shown"
  local new1 new2; new1="$(sed -n 's/^POSTGRES_PASSWORD=//p' "$HS_APPDATA/immich/postgres.env")"; new2="$(sed -n 's/^DB_PASSWORD=//p' "$HS_APPDATA/immich/server.env")"
  assert_eq "$new1" "$new2" "both files hold the same password"; assert_eq "32" "${#new1}" "a strong password"; [ "$new1" != oldpassword1111 ] || _fail "the password did not change"
  assert_contains "$(cat "$SB/stdin.log")" "ALTER USER immich PASSWORD '$new1'"; assert_not_contains "$O$E" "$new1" "the password was printed"; assert_not_contains "$(cat "$SB/cmds.log")" "$new1" "the password is on a command line"
  assert_eq "600" "$(stat -c %a "$HS_APPDATA/immich/postgres.env" 2>/dev/null || stat -f %Lp "$HS_APPDATA/immich/postgres.env")" "the file stays private"; assert_file_has "$HS_APPDATA/immich/postgres.env" "POSTGRES_USER=immich"
  assert_contains "$(cat "$SB/cmds.log")" "systemctl"; if ls "$HS_APPDATA"/immich/*.new.* >/dev/null 2>&1; then _fail "a temporary file was left"; fi
}
test_for_nextcloud_its_own_login_and_its_config_copy_change_too() {
  dbworld; DB nextcloud reset-password --yes; assert_rc 0
  local new; new="$(sed -n 's/^POSTGRES_PASSWORD=//p' "$HS_APPDATA/nextcloud/postgres.env")"; assert_eq "$new" "$(sed -n 's/^POSTGRES_PASSWORD=//p' "$HS_APPDATA/nextcloud/server.env")"
  assert_contains "$(cat "$SB/stdin.log")" "ALTER USER nextcloud PASSWORD '$new'"; assert_contains "$(cat "$SB/stdin.log")" "ALTER USER oc_admin PASSWORD '$new'"
  assert_contains "$(cat "$SB/php-stdin.log")" "$new" "the new password reaches config.php through standard input"; assert_out "Updated the copy in Nextcloud's config.php."; assert_out "Nextcloud's own login works with it too."
  assert_not_contains "$(cat "$SB/cmds.log")" "$new" "the password is on a command line"; assert_not_contains "$O$E" "$new"; assert_contains "$(cat "$SB/cmds.log")" "-u www-data nextcloud php -r"
  assert_file_has "$HS_APPDATA/nextcloud/server.env" "NEXTCLOUD_ADMIN_PASSWORD=adminsecret3333"
}
test_nextclouds_config_copy_is_edited_without_needing_the_database_which_already_has_the_new_password() {
  # found on the real server: occ needs the database, so changing the database first made occ unable to write the new password
  dbworld; DB nextcloud reset-password --yes; assert_not_contains "$(cat "$SB/cmds.log")" " occ "; assert_not_contains "$(cat "$SB/cmds.log")" "config:system:set"
}
test_if_the_config_copy_cannot_be_updated_it_is_said_loudly_and_a_rerun_sets_everything_together() {
  dbworld; touch "$SB/php-fails"; DB nextcloud reset-password --yes; assert_err "config.php still has the old password"; assert_err "Run reset-password again"
}
test_if_the_database_refuses_nothing_else_is_changed() {
  dbworld; touch "$SB/psql-fails"; DB immich reset-password --yes; assert_rc 1; assert_err "refused the change. Nothing was changed."
  assert_eq "oldpassword1111" "$(sed -n 's/^POSTGRES_PASSWORD=//p' "$HS_APPDATA/immich/postgres.env")"; assert_eq "oldpassword1111" "$(sed -n 's/^DB_PASSWORD=//p' "$HS_APPDATA/immich/server.env")"; if ls "$HS_APPDATA"/immich/*.new.* >/dev/null 2>&1; then _fail "a temporary file was left"; fi
  assert_not_contains "$(cat "$SB/cmds.log")" "systemctl"
}
run_tests "$@"
