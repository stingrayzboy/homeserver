#!/usr/bin/env bash
# lib/modules.sh: the module manifests (modules/*/module.conf) and the helpers over them. The real manifests and units are used; only the machine is pretend.
. "$(dirname "$0")/lib.sh"

setup() { mkrepo; export HS_MODULES_DIR="$FAKE/modules"; }
# mx 'code': run code in a shell that has the libraries loaded
mx() { run bash -c '. "$1/lib/config.sh"; hs_config_load services; . "$1/lib/render.sh"; . "$1/lib/modules.sh"; cd "$1"; eval "$2"' _ "$FAKE" "$1"; }

test_the_nine_modules_are_listed_in_display_order() {
  setup; mx 'hs_mod_ids | tr "\n" " "'; assert_rc 0; assert_eq "media photos files monitoring settop nas console remote backup " "$O"
}
test_every_manifest_is_valid_and_says_what_it_is() {
  setup; mx 'for i in $(hs_mod_ids); do hs_mod_read $i || echo "BAD $i"; [ -n "$MOD_TITLE" ] && [ -n "$MOD_SUMMARY" ] && [ "$MOD_RAM_MB" -gt 0 ] || echo "EMPTY $i"; done'; assert_rc 0; assert_eq "" "$O" "invalid manifests"
}
test_a_manifest_is_read_never_run_and_refuses_what_it_does_not_know() {
  setup; local d="$SB/mods/x"; mkdir -p "$d"; export HS_MODULES_DIR="$SB/mods"
  printf 'TITLE="t"\nSUMMARY="s"\nKIND=container\nRAM_MB=1\nBOGUS="x"\n' > "$d/module.conf"; mx 'hs_mod_read x'; assert_rc 1; assert_err "unknown key BOGUS"
  printf 'TITLE="t"\nSUMMARY="s"\nKIND=container\nUNITS=$(touch %s/PWNED)\n' "$SB" > "$d/module.conf"; mx 'hs_mod_read x'; assert_rc 1; assert_err "not a setting"; [ ! -e "$SB/PWNED" ] || _fail "a command ran"
  printf 'TITLE="t"\nSUMMARY="s"\nKIND=wrong\n' > "$d/module.conf"; mx 'hs_mod_read x'; assert_rc 1; assert_err "KIND must be container or system"
  printf 'KIND=system\n' > "$d/module.conf"; mx 'hs_mod_read x'; assert_rc 1; assert_err "TITLE and SUMMARY are required"
  mx 'hs_mod_read nope'; assert_rc 1; assert_err 'no module called "nope"'
}
test_home_in_a_manifest_means_the_home_folder() {
  setup; local d="$SB/mods/x"; mkdir -p "$d"; export HS_MODULES_DIR="$SB/mods"; printf 'TITLE="t"\nSUMMARY="s"\nKIND=system\nDETECT_FILES="@HOME@/a @HOME@/b"\n' > "$d/module.conf"
  mx 'hs_mod_read x; echo "$MOD_DETECT_FILES"'; assert_eq "$HOME/a $HOME/b" "$O"
}
test_a_module_owns_its_units_and_what_they_require() {
  setup; mx 'hs_mod_units quadlet photos | sort | tr "\n" " "'; assert_eq "immich-database immich-machine-learning immich-redis immich-server " "$O"
  mx 'hs_mod_units quadlet monitoring | sort | tr "\n" " "'; assert_eq "alloy grafana loki node-exporter prometheus " "$O" "grafana needs prometheus, which needs node-exporter"
  mx 'hs_mod_units quadlet media'; assert_eq "jellyfin" "$O"
}
test_every_unit_belongs_to_exactly_one_module() {
  setup; mx 'for u in $(hs_units_in quadlet); do n=0; for i in $(hs_mod_ids); do hs_mod_units quadlet $i | grep -qx "$u" && n=$((n+1)); done; [ "$n" = 1 ] || echo "$u in $n modules"; done'; assert_rc 0; assert_eq "" "$O"
  mx 'hs_mod_for_unit quadlet immich-redis; hs_mod_for_unit quadlet node-exporter; hs_mod_for_unit quadlet nextcloud-database'; assert_eq "photos
monitoring
files" "$O"
}
test_the_active_modules_follow_the_enabled_services() {
  setup; mx 'hs_mod_active quadlet "$SERVICES_ENABLED" | tr "\n" " "'; assert_eq "media photos files monitoring " "$O" "the default is every container module"
  mx 'hs_mod_active quadlet "jellyfin" | tr "\n" " "'; assert_eq "media " "$O"
  mx 'hs_mod_active quadlet "grafana nextcloud" | tr "\n" " "'; assert_eq "files monitoring " "$O" "grafana brings monitoring in"
  mx 'hs_mod_active quadlet "immich-machine-learning" | tr "\n" " "'; assert_eq "photos " "$O"
}
test_the_networks_a_set_of_units_needs() {
  setup; mx 'hs_unit_networks quadlet jellyfin | tr "\n" " "'; assert_eq "" "$O" "jellyfin has no network file"
  mx 'hs_unit_networks quadlet immich-server immich-database nextcloud | tr "\n" " "'; assert_eq "immich.network nextcloud.network " "$O"
  mx 'hs_unit_networks quadlet $(hs_units_in quadlet) | tr "\n" " "'; assert_eq "immich.network monitoring.network nextcloud.network " "$O"
}
test_what_every_module_requires_exists() {
  setup; mx 'for i in $(hs_mod_ids); do hs_mod_read $i; for r in $MOD_REQUIRES; do hs_mod_read $r >/dev/null 2>&1 || echo "$i requires missing $r"; done; done'; assert_eq "" "$O"
}
test_the_default_install_is_exactly_the_files_in_quadlet() {
  setup; mx 'for u in $(hs_services_closure quadlet "$SERVICES_ENABLED"); do echo "$u.container"; done; hs_unit_networks quadlet $(hs_services_closure quadlet "$SERVICES_ENABLED")'
  assert_eq "$(ls "$FAKE/quadlet" | sort | tr '\n' ' ')" "$(printf '%s\n' "$O" | sort | tr '\n' ' ')" "bootstrap.sh by default must install every file in quadlet/"
}

# ---- reality: what is installed ----
world() { UD="$SB/units"; mkdir -p "$UD"; : > "$SB/active"; : > "$SB/pkgs"
  stub systemctl 'u="${@: -1}"; case "$*" in *is-active*) grep -qxF "$u" "$SB/active"; exit $? ;; esac; exit 0'
  stub dpkg-query 'p="${@: -1}"; if grep -qxF "$p" "$SB/pkgs"; then printf "install ok installed"; exit 0; fi; exit 1'; }
have() { local u; for u in "$@"; do cp "$FAKE/quadlet/$u.container" "$UD/"; done; }
run_units() { local u; for u in "$@"; do echo "$u.service" >> "$SB/active"; done; }
state() { mx "hs_mod_state quadlet $UD $1"; }
test_a_container_module_is_absent_running_stopped_or_partial() {
  setup; world; state media; assert_eq absent "$O"
  have jellyfin; state media; assert_eq stopped "$O"; run_units jellyfin; state media; assert_eq running "$O"
  have prometheus; run_units prometheus; state monitoring; assert_eq partial "$O" "the other units are missing"
  have grafana loki alloy; state monitoring; assert_eq partial "$O" "installed but some are not running"; run_units grafana loki alloy; state monitoring; assert_eq running "$O"
  # the photo recognition is optional: a photos module without it is whole, not partial
  have immich-server; run_units immich-server; state photos; assert_eq running "$O" "optional unit left out on purpose"
  have immich-machine-learning; state photos; assert_eq partial "$O" "once present it must run too"; run_units immich-machine-learning; state photos; assert_eq running "$O"
}
test_a_system_module_is_found_when_only_its_package_is_there_and_installed_when_our_files_are() {
  setup; world; export HS_MODULES_DIR="$SB/mods"; cp -R "$FAKE/modules" "$SB/mods"
  state nas; assert_eq absent "$O"; echo samba >> "$SB/pkgs"; state nas; assert_eq found "$O" "a package alone is not ours"
  printf '[global]\n[Movies]\npath=/x\n' > "$HS_LC_SYSROOT/smb.conf"; sed -i "s#/etc/samba/smb.conf|#/smb.conf|#" "$SB/mods/nas/module.conf"; state nas; assert_eq installed "$O"
  state console; assert_eq absent "$O"; touch "$HS_LC_SYSROOT/listen.conf"; sed -i "s#DETECT_FILES=\"[^\"]*\"#DETECT_FILES=\"/listen.conf\"#" "$SB/mods/console/module.conf"; state console; assert_eq installed "$O"
  state backup; assert_eq absent "$O"; mkdir -p "$HOME/.config/systemd/user"; touch "$HOME/.config/systemd/user/homeserver-backup.timer"; state backup; assert_eq installed "$O" "a backup timer is ours"
}
test_a_command_alone_means_found() {
  setup; world; stub tailscale 'exit 0'; state remote; assert_eq found "$O"
}

# ---- receipts ----
rbody() { mx "hs_receipt_body quadlet $UD $1 ${2:-installer}"; }
test_a_receipt_names_what_is_installed_and_nothing_else() {
  setup; world; have jellyfin; mkdir -p "$HOME/homeserver/media/movies"; rbody media
  assert_out "MODULE=media"; assert_out "SOURCE=installer"; assert_out 'UNITS="jellyfin"'; assert_out 'IMAGES="ghcr.io/jellyfin/jellyfin:'; assert_out "FOLDERS=\"$HOME/homeserver/media/movies\""
  assert_out 'DROPINS=""'; assert_out 'SECRET_FILES=""'; assert_out 'PACKAGES_UNPROVEN=""'
}
test_a_receipt_lists_a_generated_drop_in_but_not_one_the_person_wrote() {
  setup; world; have grafana; mkdir -p "$UD/grafana.container.d"; printf '# Generated by scripts/render-units.sh from your settings\n[Container]\n' > "$UD/grafana.container.d/50-config.conf"; echo mine > "$UD/grafana.container.d/10-mine.conf"
  rbody monitoring; assert_out "$UD/grafana.container.d/50-config.conf"; assert_not_out "10-mine.conf"
}
test_an_inferred_receipt_does_not_claim_a_package_was_put_there_by_us() {
  setup; world; echo restic >> "$SB/pkgs"; touch "$HOME/.config" 2>/dev/null; mkdir -p "$HOME/.config/systemd/user"; touch "$HOME/.config/systemd/user/homeserver-backup.timer"
  rbody backup inferred; assert_out 'PACKAGES_PRESENT="restic"'; assert_out 'PACKAGES_UNPROVEN="restic"'; rbody backup installer; assert_out 'PACKAGES_UNPROVEN="restic"'
}
test_an_installer_receipt_knows_which_packages_it_added_and_which_were_already_there() {
  setup; world; printf '%s\n' restic samba >> "$SB/pkgs"; mkdir -p "$HOME/.config/homeserver/receipts"
  printf 'PRE_PACKAGES="samba"\n' > "$HOME/.config/homeserver/receipts/nas.pre"; printf 'PRE_PACKAGES=""\n' > "$HOME/.config/homeserver/receipts/backup.pre"
  rbody nas installer; assert_out 'PACKAGES_BEFORE="samba"'; assert_out 'PACKAGES_ADDED=""'; assert_out 'PACKAGES_UNPROVEN=""'
  rbody backup installer; assert_out 'PACKAGES_BEFORE=""'; assert_out 'PACKAGES_ADDED="restic"'; assert_out 'PACKAGES_UNPROVEN=""'
}
test_writing_a_receipt_is_idempotent_and_notices_a_change() {
  setup; world; have jellyfin; mx "hs_receipt_write quadlet $UD media installer"; assert_eq written "$O"; assert_file "$HOME/.config/homeserver/receipts/media.receipt"; assert_file_has "$HOME/.config/homeserver/receipts/media.receipt" "RECORDED_AT="
  local t; t=$(stat -c %Y "$HOME/.config/homeserver/receipts/media.receipt"); sleep 1; mx "hs_receipt_write quadlet $UD media installer"; assert_eq unchanged "$O"; assert_eq "$t" "$(stat -c %Y "$HOME/.config/homeserver/receipts/media.receipt")" "an unchanged receipt was rewritten"
  mkdir -p "$HOME/homeserver/media/tv"; mx "hs_receipt_write quadlet $UD media installer"; assert_eq written "$O"
}
test_a_receipt_can_be_read_back() {
  setup; world; have jellyfin; mx "hs_receipt_write quadlet $UD media inferred"; mx 'hs_receipt_get media SOURCE'; assert_eq inferred "$O"; mx 'hs_receipt_get media UNITS'; assert_eq jellyfin "$O"; mx 'hs_receipt_get nope SOURCE'; assert_eq "" "$O"
}

run_tests "$@"
