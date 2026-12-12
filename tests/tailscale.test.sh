#!/usr/bin/env bash
# Remote access (Tailscale): scripts/setup-tailscale.sh and its ordered removal through module.sh. `tailscale`, sudo, apt-get, curl and systemctl are stand-ins that
# log what they are asked (tests/lib_lifecycle.sh); the sign-in on a real phone is the one thing a test cannot do (see the pull request).
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_lifecycle.sh"
RM() { mod remove "$@" --yes; }
adopt_as() { mod adopt --source "$1" >/dev/null; }
ts() { lc_sys_world; stub sleep 'exit 0'; stub curl 'echo "curl $*" >> "$SB/cmds.log"; echo "-----KEY-----"'; mkdir -p "$SB/etc-apt"; }
# SETUP: the real installer script with the machine pretend and the apt folders in the sandbox
SETUP() { run env HS_APT_KEYRING="$SB/etc-apt/keyring.gpg" HS_APT_LIST="$SB/etc-apt/tailscale.list" bash "$REPO/scripts/setup-tailscale.sh"; }
line_of() { grep -n "$1" "$SB/cmds.log" | head -1 | cut -d: -f1; }

# ---- the installer ----
test_the_installer_adds_the_package_source_installs_and_signs_in_with_a_qr_code_for_the_phone() {
  ts; echo NeedsLogin > "$SB/ts-state"; SETUP; assert_rc 0; assert_out "1/3 Tailscale's package source"; assert_out "ON YOUR PHONE"; assert_out "Signed in. This computer is  homebox.tail1234.ts.net  at  100.64.0.5"
  assert_file_has "$SB/etc-apt/tailscale.list" "signed-by=$SB/etc-apt/keyring.gpg"; assert_file_has "$SB/etc-apt/tailscale.list" "pkgs.tailscale.com/stable/ubuntu"
  assert_contains "$(cat "$SB/cmds.log")" "apt-get install -y -qq tailscale"; assert_contains "$(cat "$SB/cmds.log")" "tailscale up --operator="; assert_contains "$(cat "$SB/cmds.log")" "--qr"
}
test_it_never_asks_for_a_key_and_never_turns_on_public_sharing_exit_nodes_or_routes() {
  ts; echo NeedsLogin > "$SB/ts-state"; SETUP; assert_rc 0; local up; up="$(grep '^sudo tailscale up\|^tailscale up' "$SB/cmds.log" | tr '\n' ' ')"
  case "$up" in *authkey*|*auth-key*|*advertise*|*exit-node*|*funnel*|*serve*|*routes*) _fail "a risky or key flag was passed: $up" ;; esac; assert_out "Funnel (public sharing) stay OFF"
  if grep -nE 'authkey|auth-key|advertise-exit-node|advertise-routes|funnel|tailscale serve' "$REPO/scripts/setup-tailscale.sh" | grep -v '^[0-9]*:#\|say ' | grep -q .; then _fail "the installer script mentions a risky flag outside a message"; fi
}
test_running_it_again_does_not_sign_in_again_or_redo_the_source() {
  ts; echo NeedsLogin > "$SB/ts-state"; SETUP; : > "$SB/cmds.log"; SETUP; assert_rc 0; assert_out "already signed in"; assert_out "the package source is already there"; assert_not_contains "$(cat "$SB/cmds.log")" "tailscale up"; assert_not_contains "$(cat "$SB/cmds.log")" "curl "
}
test_it_says_so_when_the_phone_never_approves_it() {
  ts; echo NeedsLogin > "$SB/ts-state"; stub tailscale 'echo "tailscale $*" >> "$SB/cmds.log"; case "$1 $2" in "status --json") echo "{\"BackendState\": \"NeedsLogin\"}" ;; esac; exit 0'; SETUP; assert_rc 1; assert_err "did not finish signing in after 5 minutes"
}
test_it_will_not_run_as_root() { ts; stub id 'echo 0'; SETUP; assert_rc 1; assert_err "not root"; assert_not_contains "$(cat "$SB/cmds.log")" "apt-get"; }

# ---- the removal, in order ----
test_removal_signs_out_then_turns_it_off_then_removes_the_package_and_then_tells_you_the_last_step() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer; : > "$SB/cmds.log"
  RM remote; assert_rc 0
  local a b c; a="$(line_of 'tailscale logout')"; b="$(line_of 'tailscale down')"; c="$(line_of 'apt-get remove')"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] || _fail "a step is missing: logout=$a down=$b apt=$c"; [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] || _fail "wrong order: logout=$a down=$b apt=$c"
  assert_out "NOW, ONE STEP ONLY YOU CAN DO"; assert_out "homebox.tail1234.ts.net"; assert_out "100.64.0.5"; assert_out "https://login.tailscale.com/admin/machines"
  [ ! -e "$SR/etc/apt/sources.list.d/tailscale.list" ] && [ ! -e "$SR/etc/apt/keyrings/tailscale-archive-keyring.gpg" ] || _fail "the package source stayed"
  assert_out "checked: nothing of remote is installed or running any more"; assert_not_contains "$(cat "$SB/pkgs")" "tailscale-archive-keyring"
}
test_a_dry_run_lists_the_order_and_changes_nothing() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer; : > "$SB/cmds.log"; mod remove remote --dry-run; assert_rc 0
  assert_out "would: sign this computer out of your Tailscale account"; assert_out "would: turn Tailscale off"; assert_not_contains "$(cat "$SB/cmds.log")" "tailscale logout"; [ "$(cat "$SB/ts-state")" = Running ] || _fail "it signed out in a dry run"
}
test_removal_refuses_to_cut_the_connection_you_are_using_and_changes_nothing() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer; : > "$SB/cmds.log"
  run env SSH_CONNECTION="100.100.7.9 51234 100.64.0.5 22" bash "$FAKE/scripts/module.sh" remove remote --yes --units "$FAKE/quadlet" --installed "$UD"; assert_rc 1; assert_out "STOPPED: you are connected to this computer through Tailscale"; assert_out "--allow-disconnect"
  assert_not_contains "$(cat "$SB/cmds.log")" "tailscale logout"; [ "$(cat "$SB/ts-state")" = Running ] || _fail "it signed out"
  run env SSH_CONNECTION="100.100.7.9 51234 100.64.0.5 22" bash "$FAKE/scripts/module.sh" remove remote --yes --allow-disconnect --units "$FAKE/quadlet" --installed "$UD"; assert_rc 0; assert_out "this connection will end"; assert_contains "$(cat "$SB/cmds.log")" "tailscale logout"
}
test_removal_works_with_no_ssh_session_at_all_as_at_the_machines_own_keyboard() {
  # found by CI: the variable is simply not there, and an unset variable used to stop the removal
  ts; sys_install remote; sys_pre remote ""; adopt_as installer
  run env -u SSH_CONNECTION bash "$FAKE/scripts/module.sh" remove remote --yes --units "$FAKE/quadlet" --installed "$UD"; assert_rc 0; assert_not_out "STOPPED"; assert_not_contains "$E" "unbound variable"
  run env -u SSH_CONNECTION bash "$FAKE/scripts/module.sh" remove remote --dry-run --units "$FAKE/quadlet" --installed "$UD"; assert_not_contains "$E" "unbound variable"
}
test_a_connection_from_the_home_network_is_not_mistaken_for_tailscale() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer
  run env SSH_CONNECTION="192.168.1.20 51234 192.168.1.50 22" bash "$FAKE/scripts/module.sh" remove remote --yes --units "$FAKE/quadlet" --installed "$UD"; assert_rc 0; assert_not_out "STOPPED"
}
test_a_service_the_wizard_bound_to_the_tailscale_address_goes_back_to_the_home_network() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer; mkdir -p "$HOME/.config/homeserver/wizard"; printf 'EXPOSE_GRAFANA=tailscale\n' > "$HOME/.config/homeserver/wizard/network.conf"
  RM remote; assert_rc 0; assert_out "put EXPOSE_GRAFANA back on the home network"; assert_file_has "$HOME/.config/homeserver/wizard/network.conf" '"lan"'
}
test_a_setting_in_your_own_file_is_never_edited_you_are_told_what_to_change() {
  ts; sys_install remote; sys_pre remote ""; adopt_as installer; printf 'EXPOSE_JELLYFIN=tailscale\n' > "$HOME/.config/homeserver/network.conf" 2>/dev/null || { mkdir -p "$HOME/.config/homeserver"; printf 'EXPOSE_JELLYFIN=tailscale\n' > "$HOME/.config/homeserver/network.conf"; }
  RM remote; assert_rc 0; assert_out "NOTE: your own settings set EXPOSE_JELLYFIN=tailscale"; assert_out "I never edit your files"; assert_eq "EXPOSE_JELLYFIN=tailscale" "$(cat "$HOME/.config/homeserver/network.conf")"
}
test_a_tailscale_that_was_there_before_is_signed_out_but_its_package_stays_unless_asked() {
  ts; sys_install remote; adopt_as inferred; RM remote; assert_rc 0; assert_out "kept the package tailscale (this server was set up before receipts"; assert_contains "$(cat "$SB/cmds.log")" "tailscale logout"; assert_contains "$(cat "$SB/pkgs")" "tailscale"
}
test_the_package_alone_with_nothing_of_ours_is_left_completely_alone() {
  ts; echo tailscale >> "$SB/pkgs"; echo Running > "$SB/ts-state"; : > "$SB/cmds.log"; RM remote; assert_rc 0; assert_out "nothing was set up by this project"; assert_not_contains "$(cat "$SB/cmds.log")" "tailscale logout"
}
test_removing_everything_includes_remote_access_and_signs_out_before_the_other_system_modules_go() {
  ts; lc_all; lc_data; sys_install remote console; sys_pre remote ""; sys_pre console ""; adopt_as installer; : > "$SB/cmds.log"; RM --all; assert_rc 0
  local a b; a="$(printf '%s\n' "$O" | grep -n '^Removing remote ' | head -1 | cut -d: -f1)"; b="$(printf '%s\n' "$O" | grep -n '^Removing console ' | head -1 | cut -d: -f1)"; [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] || _fail "remote is not removed before console (remote=$a console=$b)"
}

# ---- the wizard's question ----
test_the_wizard_explains_remote_access_first_and_does_not_set_it_up_unless_you_say_yes() {
  ts; MACHINE=nvidia-box; local FX="$TESTS_DIR/fixtures/machines"
  run_in $'8\n\nn\n' env HS_PROBE_ROOT="$FX/nvidia-box/root" HS_PROBE_FIXTURE="$FX/nvidia-box" HS_WIZARD_PASS="--no-start" LC_ALL=C.UTF-8 TERM=dumb bash "$FAKE/scripts/dominara" add --plain
  assert_rc 0; local all="$O$E"
  assert_contains "$all" "Reaching your server when you are away from home"; assert_contains "$all" "You need an account with Google, Microsoft, GitHub or Apple"; assert_contains "$all" "Funnel"; assert_contains "$all" "Set up Tailscale? [y/N]"; assert_contains "$all" "Remote access was left out"
  assert_not_contains "$(cat "$SB/installer.log" 2>/dev/null)" "setup-tailscale.sh"
}
run_tests "$@"
