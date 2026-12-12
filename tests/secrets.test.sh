#!/usr/bin/env bash
# scripts/setup-secrets.sh: creates the private password files. Runs for real (openssl, awk, chmod); only the target folder is a sandbox.
. "$(dirname "$0")/lib.sh"
S="$REPO/scripts/setup-secrets.sh"
val() { grep "^$2=" "$1" | head -1 | cut -d= -f2-; }
gen() { run bash "$S" --generate --templates "$REPO/env" --target "$SB/t" "$@"; }

test_the_wizard_has_the_database_passwords_generated_without_asking_or_showing_them() {
  run_pty --expect "admin password.*> =>adminpass-Horse.9battery" --expect "again.*> =>adminpass-Horse.9battery" --expect "Enter for.*> =>" -- env HS_INTERNAL_PASSWORDS=generated bash "$S" --templates "$REPO/env" --target "$SB/t" --only immich,nextcloud
  assert_rc 0; assert_not_out "(photos) database password"; assert_not_out "Nextcloud database password
  >"; assert_out "(generated, never shown)"
  local pg; pg="$(sed -n 's/^POSTGRES_PASSWORD=//p' "$SB/t/immich/postgres.env")"; assert_eq "48" "${#pg}" "a strong generated password"; assert_eq "$pg" "$(sed -n 's/^DB_PASSWORD=//p' "$SB/t/immich/server.env")" "both files agree"
  assert_not_out "$pg"; assert_eq "600" "$(stat -c %a "$SB/t/immich/postgres.env" 2>/dev/null || stat -f %Lp "$SB/t/immich/postgres.env")"
}
test_generate_creates_all_five_files_private_and_filled_in() {
  gen --address 192.168.1.50; assert_rc 0
  local f
  for f in immich/server.env immich/postgres.env nextcloud/server.env nextcloud/postgres.env grafana/grafana.env; do
    assert_file "$SB/t/$f"; assert_mode "$SB/t/$f" 600; assert_file_lacks "$SB/t/$f" CHANGE_ME "$f still has the placeholder"
  done
}
test_matching_pairs_share_one_password() {
  gen; assert_rc 0
  assert_eq "$(val "$SB/t/immich/server.env" DB_PASSWORD)" "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)" "Immich pair"
  assert_eq "$(val "$SB/t/nextcloud/server.env" POSTGRES_PASSWORD)" "$(val "$SB/t/nextcloud/postgres.env" POSTGRES_PASSWORD)" "Nextcloud pair"
}
test_passwords_are_long_random_and_different_per_service() {
  gen; assert_rc 0
  local a b c d
  a=$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD); b=$(val "$SB/t/nextcloud/postgres.env" POSTGRES_PASSWORD)
  c=$(val "$SB/t/nextcloud/server.env" NEXTCLOUD_ADMIN_PASSWORD); d=$(val "$SB/t/grafana/grafana.env" GF_SECURITY_ADMIN_PASSWORD)
  [ "${#a}" -ge 32 ] || _fail "Immich password is only ${#a} characters"
  assert_ne "$a" "$b" "Immich and Nextcloud database passwords"; assert_ne "$b" "$c" "db and admin password"; assert_ne "$c" "$d" "admin and Grafana"
  case "$a$b$c$d" in *[!A-Za-z0-9]*) _fail "generated passwords hold characters that are unsafe in an env file" ;; esac
}
test_two_runs_in_two_folders_give_different_passwords() {
  gen; local a; a=$(val "$SB/t/grafana/grafana.env" GF_SECURITY_ADMIN_PASSWORD)
  run bash "$S" --generate --templates "$REPO/env" --target "$SB/t2"
  assert_ne "$a" "$(val "$SB/t2/grafana/grafana.env" GF_SECURITY_ADMIN_PASSWORD)" "two fresh runs must not repeat a password"
}
test_generated_passwords_are_not_printed_without_a_terminal() {
  gen; assert_rc 0
  assert_not_out "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)" "an immich password in the output"
  assert_not_out "$(val "$SB/t/grafana/grafana.env" GF_SECURITY_ADMIN_PASSWORD)" "the grafana password in the output"
  assert_out "NOT printed" "says why nothing was printed"
}
test_print_flag_shows_generated_passwords_once() {
  gen --print; assert_rc 0
  assert_out "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)"
  assert_out "$(val "$SB/t/nextcloud/server.env" NEXTCLOUD_ADMIN_PASSWORD)"
  assert_out "GENERATED PASSWORDS"
}
test_nextcloud_trusted_domain_comes_from_address() {
  gen --address 10.0.0.77; assert_rc 0
  assert_eq 10.0.0.77 "$(val "$SB/t/nextcloud/server.env" NEXTCLOUD_TRUSTED_DOMAINS)"
}
test_existing_complete_files_are_never_overwritten() {
  gen; local before after
  before=$(cat "$SB"/t/*/*.env | cksum); gen; assert_rc 0; assert_out "Nothing to do"
  after=$(cat "$SB"/t/*/*.env | cksum); assert_eq "$before" "$after" "files changed on a second run"
}
test_adds_only_the_missing_group_and_keeps_the_rest() {
  gen; local keep; keep=$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)
  rm -rf "$SB/t/grafana"; gen; assert_rc 0
  assert_file "$SB/t/grafana/grafana.env"; assert_eq "$keep" "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)" "an existing password must survive"
}
test_a_half_finished_set_is_refused_not_guessed() {
  mkdir -p "$SB/t/immich"; cp "$REPO/env/immich-server.env.example" "$SB/t/immich/server.env"   # still has CHANGE_ME, and its partner is missing
  gen; assert_rc 1; assert_err "partly there"
  assert_file_has "$SB/t/immich/server.env" CHANGE_ME "the half-finished file must be left as it was"
}
test_unknown_option_is_rejected() { gen --nope; assert_rc 2; assert_err "unknown option"; }
test_help_prints_usage_only() {
  run bash "$S" --help; assert_rc 0; assert_out "setup-secrets.sh"; assert_out "NEVER overwrites"
  assert_not_out "set -euo pipefail" "help printed code"; assert_not_out 'here="$(cd'
}
test_missing_template_is_reported() {
  mkdir -p "$SB/tpl"; cp "$REPO"/env/*.example "$SB/tpl/"; rm "$SB/tpl/grafana.env.example"
  run bash "$S" --generate --templates "$SB/tpl" --target "$SB/t"; assert_rc 1; assert_err "Cannot find"
  assert_no_file "$SB/t/immich/server.env" "nothing may be written when a template is missing"
}
test_templates_can_sit_next_to_the_script() {   # deploy.sh copies the script and the templates into one folder
  mkdir -p "$SB/one"; cp "$S" "$REPO"/env/*.example "$SB/one/"
  run bash "$SB/one/setup-secrets.sh" --generate --target "$SB/t"; assert_rc 0; assert_file "$SB/t/grafana/grafana.env"
}
test_other_template_values_are_kept() {
  gen; assert_eq immich "$(val "$SB/t/immich/postgres.env" POSTGRES_USER)"; assert_eq nextcloud-database "$(val "$SB/t/nextcloud/server.env" POSTGRES_HOST)"
  assert_eq "--data-checksums" "$(val "$SB/t/immich/postgres.env" POSTGRES_INITDB_ARGS)"
}

# ---- with a person at the keyboard (a real pseudo-terminal) ----------------------------------------------------------------------
pty() { run_pty --expect "$1" --expect "$2" --expect "$3" --expect "$4" --expect "$5" --expect "$6" --expect "$7" -- bash "$S" --templates "$REPO/env" --target "$SB/t" --address 192.168.1.50; }
test_typed_password_is_used_and_not_echoed() {
  [ "$OS" = Linux ] || [ "$OS" = Darwin ] || return 0
  local pw="correct-Horse.9battery"
  run_pty --expect "Immich.*> =>$pw" --expect "again.*> =>$pw" --expect "Nextcloud database.*> =>" --expect "admin password.*> =>" --expect "Enter for.*> =>" --expect "Grafana.*> =>" -- bash "$S" --templates "$REPO/env" --target "$SB/t"
  assert_rc 0
  assert_eq "$pw" "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)" "typed Immich password"
  assert_eq "$pw" "$(val "$SB/t/immich/server.env" DB_PASSWORD)" "typed Immich password in the server file"
  assert_not_out "$pw" "a typed password must never be echoed or summarised"
}
test_enter_generates_and_shows_the_password_to_a_person() {
  run_pty --expect "Immich.*> =>" --expect "Nextcloud database.*> =>" --expect "admin password.*> =>" --expect "Enter for.*> =>" --expect "Grafana.*> =>" -- bash "$S" --templates "$REPO/env" --target "$SB/t"
  assert_rc 0; assert_out "GENERATED PASSWORDS"
  assert_out "$(val "$SB/t/grafana/grafana.env" GF_SECURITY_ADMIN_PASSWORD)"
  assert_mode "$SB/t/grafana/grafana.env" 600
}
test_too_short_and_unsafe_and_mismatched_passwords_are_rejected() {
  local good="correct-Horse.9battery"
  run_pty --expect "Immich.*> =>short" --expect "Too short.*> =>has space in it 1234" --expect "Use only.*> =>$good" --expect "again.*> =>different-Horse.9battery" --expect "did not match.*> =>" --expect "Nextcloud database.*> =>" --expect "admin password.*> =>" --expect "Enter for.*> =>" --expect "Grafana.*> =>" -- bash "$S" --templates "$REPO/env" --target "$SB/t"
  assert_rc 0; assert_out "Too short"; assert_out "Use only letters"; assert_out "did not match"
  [ "$(val "$SB/t/immich/postgres.env" POSTGRES_PASSWORD)" != "$good" ] || _fail "a mismatched confirmation must not be accepted as the typed password"
}
test_the_placeholder_and_shell_metacharacters_are_not_valid_passwords() {
  # NOTE: the script's "That is the placeholder" branch can never run: CHANGE_ME is 9 characters and the 12-character minimum rejects it first.
  run_pty --expect "Immich.*> =>CHANGE_ME" --expect "Too short.*> =>pa\$word-with-dollar1" --expect "Use only.*> =>" --expect "Nextcloud database.*> =>" --expect "admin password.*> =>" --expect "Enter for.*> =>" --expect "Grafana.*> =>" -- bash "$S" --templates "$REPO/env" --target "$SB/t"
  assert_rc 0; assert_out "Too short"; assert_out "Use only letters"
  assert_file_lacks "$SB/t/immich/postgres.env" 'pa$word' "a password with a dollar sign must not reach the env file"
}

# ---- only the groups asked for (W0) ----
test_only_creates_the_files_of_the_groups_named() {
  local t="$SB/t"; mkdir -p "$t"; run bash "$S" --generate --only grafana --templates "$REPO/env" --target "$t"; assert_rc 0
  assert_file "$t/grafana/grafana.env"; assert_no_file "$t/immich"; assert_no_file "$t/nextcloud"; assert_out "Created 1 secret"
  run bash "$S" --generate --only grafana --templates "$REPO/env" --target "$t"; assert_rc 0; assert_out "Nothing to do"
  run bash "$S" --generate --only immich,nextcloud --templates "$REPO/env" --target "$t"; assert_rc 0; assert_file "$t/immich/server.env"; assert_file "$t/nextcloud/postgres.env"; assert_eq "$(cat "$t/immich/server.env" | grep DB_PASSWORD | cut -d= -f2)" "$(grep POSTGRES_PASSWORD "$t/immich/postgres.env" | cut -d= -f2)" "the pair must agree"
}
test_only_refuses_a_group_that_does_not_exist() {
  local t="$SB/t"; mkdir -p "$t"; run bash "$S" --generate --only plex --templates "$REPO/env" --target "$t"; assert_rc 2; assert_err "unknown group in --only: plex"; assert_eq 0 "$(find "$t" -type f | wc -l | tr -d ' ')" "files written"
}
run_tests "$@"
