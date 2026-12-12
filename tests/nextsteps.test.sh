#!/usr/bin/env bash
# "Your turn": modules/*/next-steps.txt, lib/nextsteps.sh and `dominara next`: what is left for a person to do, with ticks the server can check live.
. "$(dirname "$0")/lib.sh"; . "$(dirname "$0")/lib_lifecycle.sh"
FX="$TESTS_DIR/fixtures/machines"
D() { run env HS_WIZARD_PASS="${HS_WIZARD_PASS:-}" HS_NEXT_STEPS_FILE="$SB/NEXT.txt" HS_PROBE_ROOT="$FX/nvidia-box/root" HS_PROBE_FIXTURE="$FX/nvidia-box" LC_ALL=C.UTF-8 TERM=dumb bash "$FAKE/scripts/dominara" "$@"; }
world() {
  lc_sys_world; UD="$HOME/.config/containers/systemd"; mkdir -p "$UD"
  # a web server that answers each port with whatever is in $SB/http-<port>; the web console is answered by its status code
  stub curl 'case "$*" in *"-w"*) [ -f "$SB/http-9091" ] && cat "$SB/http-9091" || printf 000; exit 0 ;; esac; url="${@: -1}"; p="$(printf "%s" "$url" | sed -n "s#.*:\([0-9][0-9]*\)/.*#\1#p")"; [ -f "$SB/http-$p" ] && cat "$SB/http-$p"; exit 0'
  stub qrencode 'echo "qrencode $*" >> "$SB/qr.log"; echo "[a QR code]"'
}
answer() { printf '%s' "$2" > "$SB/http-$1"; }

# ---- the checks ----
check() { run env PORT_JELLYFIN=8096 PORT_IMMICH=2283 PORT_NEXTCLOUD=8081 PORT_GRAFANA=3000 bash -c ". '$FAKE/lib/nextsteps.sh'; ns_check $1"; }
test_a_module_is_done_when_the_server_says_its_first_setup_is_finished() {
  world
  answer 8096 '{"StartupWizardCompleted":true}'; check media; assert_eq done "$O"; answer 8096 '{"StartupWizardCompleted":false}'; check media; assert_eq todo "$O"
  answer 2283 '{"isInitialized":true}'; check photos; assert_eq done "$O"; answer 2283 '{"isInitialized":false}'; check photos; assert_eq todo "$O"
  answer 8081 '{"installed":true}'; check files; assert_eq done "$O"; answer 8081 '{"installed":false}'; check files; assert_eq todo "$O"
  answer 3000 '{"database": "ok"}'; check monitoring; assert_eq done "$O"; answer 3000 '{"database": "failing"}'; check monitoring; assert_eq todo "$O"
  answer 9091 200; check console; assert_eq done "$O"; answer 9091 503; check console; assert_eq todo "$O"
}
test_nothing_is_guessed_when_a_service_does_not_answer_or_cannot_be_checked() {
  world; check media; assert_eq unknown "$O"; check photos; assert_eq unknown "$O"; check console; assert_eq unknown "$O"; check nas; assert_eq unknown "$O"; check backup; assert_eq unknown "$O"
}

# ---- the screen and the file ----
test_the_list_has_the_address_the_steps_and_a_tick_that_follows_the_server() {
  lc_install jellyfin 2>/dev/null; world; lc_install jellyfin; answer 8096 '{"StartupWizardCompleted":false}'
  D next --plain; assert_rc 0; assert_out "[!] Set up Jellyfin"; assert_out ":8096"; assert_out "1. Open the address above"; assert_out "/media/movies"; assert_not_out "{ADDRESS}"; assert_not_out "{PORT_"
  answer 8096 '{"StartupWizardCompleted":true}'; D next --plain; assert_out "[ok] Set up Jellyfin"; assert_out "(done)"
}
test_a_service_that_cannot_be_checked_says_so_instead_of_a_tick() {
  world; lc_install jellyfin; D next --plain; assert_out "(I cannot check this one: tick it yourself)"
}
test_only_installed_modules_are_listed_and_an_empty_server_is_told_where_to_start() {
  world; D next --plain; assert_rc 0; assert_out "Nothing is installed yet"; assert_out "dominara wizard"; assert_not_out "Jellyfin"
  lc_install jellyfin; D next --plain; assert_out "Jellyfin"; assert_not_out "Immich"; assert_not_out "Nextcloud"
}
test_the_list_is_saved_as_plain_text_with_no_colour_codes_and_no_secrets() {
  world; lc_install jellyfin; answer 8096 '{"StartupWizardCompleted":false}'; D next --plain; assert_rc 0; assert_out "saved in $SB/NEXT.txt"
  assert_file_has "$SB/NEXT.txt" "What is left for you to do"; assert_file_has "$SB/NEXT.txt" "[ ] Set up Jellyfin"; assert_file_has "$SB/NEXT.txt" "dominara next"
  if grep -q $'\033' "$SB/NEXT.txt"; then _fail "colour codes in the file"; fi
}
test_a_qr_code_points_a_phone_at_the_first_thing_still_to_do() {
  world; lc_install jellyfin; answer 8096 '{"StartupWizardCompleted":false}'; D next --plain; assert_out "[a QR code]"; assert_file_has "$SB/qr.log" ":8096"
  rm -f "$SB/qr.log"; answer 8096 '{"StartupWizardCompleted":true}'; D next --plain; assert_not_out "[a QR code]"
}
test_without_qrencode_the_screen_says_how_to_get_one() {
  world; lc_install jellyfin; answer 8096 '{"StartupWizardCompleted":false}'
  # a machine that has no qrencode, whatever this machine has
  run env HS_QRENCODE=no-such-qr-command HS_NEXT_STEPS_FILE="$SB/NEXT.txt" HS_PROBE_ROOT="$FX/nvidia-box/root" HS_PROBE_FIXTURE="$FX/nvidia-box" LC_ALL=C.UTF-8 TERM=dumb bash "$FAKE/scripts/dominara" next --plain
  assert_rc 0; assert_out "sudo apt install qrencode"; assert_not_out "Scan this with your phone"
}
test_the_end_of_an_install_shows_the_same_list() {
  world; answer 8096 '{"StartupWizardCompleted":false}'; echo jellyfin.service >> "$SB/active"; HS_WIZARD_PASS="--no-start" D add media --plain --yes; assert_rc 0; assert_out "Your turn"; assert_out "Set up Jellyfin"; assert_out "Open the address above"
}
test_the_command_help_lists_next() { world; D help; assert_out "dominara next"; }

# ---- the step files themselves ----
test_every_installable_module_has_steps_with_a_title_and_at_least_one_step_and_every_placeholder_is_a_real_setting() {
  # placeholders that are not settings: the address and the Tailscale address are filled in by the library
  local d id f bad="" p
  for d in "$REPO"/modules/*/; do id="$(basename "$d")"
    f="$d/next-steps.txt"; [ -f "$f" ] || { bad="$bad $id:missing"; continue; }
    grep -q '^TITLE: ' "$f" || bad="$bad $id:no-title"; grep -q '^STEP: ' "$f" || bad="$bad $id:no-step"
    for p in $(grep -o "{PORT_[A-Z_]*}" "$f" | tr -d "{}" | sort -u); do grep -q "^$p=" "$REPO"/config/network.example.conf || bad="$bad $id:$p"; done
    if grep -qvE '^(#|TITLE: |URL: |WHY: |STEP: |$)' "$f"; then bad="$bad $id:unknown-line"; fi
  done
  assert_eq "" "$bad" "next-steps files with problems:"
}
test_no_step_file_contains_a_password_or_a_real_address() {
  local hit; hit="$(grep -nEi 'password *[:=] *[A-Za-z0-9]|192\.168\.[0-9]+\.[0-9]+|10\.[0-9]+\.[0-9]+\.[0-9]+' "$REPO"/modules/*/next-steps.txt | grep -v 'sudo smbpasswd\|10\.89' || true)"; assert_eq "" "$hit"
}
run_tests "$@"
