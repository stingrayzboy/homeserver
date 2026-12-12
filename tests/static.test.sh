#!/usr/bin/env bash
# Checks on the repository itself: syntax, structure and the promises the docs make. No stubs needed; nothing runs.
. "$(dirname "$0")/lib.sh"
TEST_CWD="$REPO"
tracked() { git ls-files "$@" 2>/dev/null; }

test_every_shell_script_parses() {
  local f bad=""
  for f in $(tracked '*.sh') host/kodi/run-kodi host/kodi/display-connected host/kodi/wait-for-jellyfin; do
    case "$(head -1 "$f")" in *bash*) bash -n "$f" 2>/dev/null || bad="$bad $f" ;; *"/bin/sh"*) sh -n "$f" 2>/dev/null || bad="$bad $f" ;; *) bad="$bad $f(no shebang)" ;; esac
  done
  assert_eq "" "$bad" "scripts with a syntax error or no #! line"
}
test_scripts_that_are_run_are_executable() {
  local f bad=""
  for f in $(tracked 'scripts/*.sh' 'backup/*.sh' monitoring/gpu-metrics.sh host/kodi/run-kodi host/kodi/display-connected host/kodi/wait-for-jellyfin); do
    [ -x "$f" ] || bad="$bad $f"; done
  assert_eq "" "$bad" "scripts missing the executable bit"
}
test_kodi_launch_scripts_are_plain_sh() {   # they run as a boot service on a minimal system: no bash-only syntax
  local f
  for f in run-kodi display-connected wait-for-jellyfin; do
    assert_eq '#!/bin/sh' "$(head -1 host/kodi/$f)" "$f shebang"
    ! grep -nE '\[\[|\bmapfile\b|\bdeclare\b|\$\{[A-Za-z_]+//|<<<|\blocal -a\b' "host/kodi/$f" >/dev/null || _fail "$f uses bash-only syntax"
  done
  if command -v dash >/dev/null 2>&1; then for f in run-kodi display-connected wait-for-jellyfin; do dash -n "host/kodi/$f" || _fail "dash cannot parse $f"; done; fi
}
test_shellcheck_finds_no_errors() {
  require_cmd shellcheck || return 0
  local f out=""
  for f in $(tracked '*.sh') host/kodi/run-kodi host/kodi/display-connected host/kodi/wait-for-jellyfin; do
    out="$out$(shellcheck --severity=error -x "$f" 2>&1)"; done
  assert_eq "" "$out" "shellcheck errors"
}
test_no_script_prints_its_own_help_by_a_fixed_line_range() {
  # `sed -n '2,19p' "$0"` printed code as soon as someone added or removed a header line. Scripts print their leading comment block instead.
  local f hits=""
  for f in $(tracked '*.sh'); do grep -nE "sed -n '?[0-9]+,[0-9]+p'? \"\$0\"" "$f" >/dev/null && hits="$hits $f"; done
  assert_eq "" "$hits" "scripts that print a hard-coded line range of themselves"
}

# ---- container units ---------------------------------------------------------------------------------------------------------
test_every_unit_has_a_pinned_image_and_a_name() {
  local f img bad="" names
  for f in quadlet/*.container; do
    grep -q '^\[Container\]' "$f" || bad="$bad $f(no [Container])"
    img=$(sed -n 's/^Image=//p' "$f" | head -1)
    case "$img" in '') bad="$bad $f(no Image)" ;; *:latest|*:) bad="$bad $f(latest)" ;; *@sha256:*|*:[0-9v]*) ;; *) bad="$bad $f(unpinned:$img)" ;; esac
    grep -q '^ContainerName=' "$f" || bad="$bad $f(no ContainerName)"
  done
  assert_eq "" "$bad" "units with a problem"
  names=$(sed -n 's/^ContainerName=//p' quadlet/*.container | sort | uniq -d)
  assert_eq "" "$names" "duplicate container names"
}
test_container_names_match_file_names() {
  local f bad=""
  for f in quadlet/*.container; do [ "$(sed -n 's/^ContainerName=//p' "$f" | head -1)" = "$(basename "$f" .container)" ] || bad="$bad $f"; done
  assert_eq "" "$bad" "unit file name differs from ContainerName (systemctl --user restart <name> would not find it)"
}
test_no_unit_publishes_ports_to_the_whole_internet_by_accident() {
  # every PublishPort must be a plain host:container pair; an address (127.0.0.1:...) is allowed. Never a bare container port (random host port).
  local l bad=""
  while read -r l; do case "$l" in [0-9]*:[0-9]*|[0-9]*.[0-9]*.[0-9]*.[0-9]*:[0-9]*:[0-9]*) ;; *) bad="$bad [$l]" ;; esac; done < <(grep -h '^PublishPort=' quadlet/*.container optional/enabled.example 2>/dev/null | sed 's/^PublishPort=//; s#/\(tcp\|udp\)$##')
  assert_eq "" "$bad" "PublishPort lines of an unexpected shape"
}
test_networks_used_by_units_exist() {
  local f n bad=""
  for f in quadlet/*.container; do for n in $(sed -n 's/^Network=\(.*\)\.network$/\1/p' "$f"); do [ -f "quadlet/$n.network" ] || bad="$bad $f->$n"; done; done
  assert_eq "" "$bad" "units naming a network that has no .network file"
}
test_unit_dependencies_exist() {
  local f d bad="" all=" $(for f in quadlet/*.container; do printf '%s ' "$(basename "$f" .container).service"; done) "
  for f in quadlet/*.container; do
    for d in $(sed -n 's/^\(Requires\|After\|Wants\|BindsTo\)=//p' "$f"); do
      case "$d" in *.service) case "$all" in *" $d "*) ;; *) bad="$bad $f->$d" ;; esac ;; esac; done; done
  assert_eq "" "$bad" "units that depend on a service that has no unit file"
}
test_every_volume_source_is_under_the_home_folder() {
  # bootstrap creates folders from Volume=%h/... lines; an absolute host path would silently skip that and break on a fresh install
  local bad; bad=$(grep -hE '^Volume=' quadlet/*.container | grep -vE '^Volume=(%h/|[a-z0-9._-]+\.volume:)' | grep -vE '^Volume=(/:/host:|/(sys|run|proc|etc|dev|var/log)(/|:))' || true)
  assert_eq "" "$bad" "volumes whose host side is not under %h"
}
# what the default settings enable, worked out the way bootstrap.sh and check.sh do
default_expected() { bash -c '. lib/config.sh && hs_config_load services && . lib/render.sh && hs_services_expected quadlet'; }
test_check_sh_works_out_what_it_expects_and_the_defaults_expect_every_container_and_healthcheck() {
  local running healthy
  running=$(sed -n 's/^ContainerName=//p' quadlet/*.container | wc -l | tr -d ' ')
  healthy=$(grep -lE '^HealthCmd=' quadlet/*.container | wc -l | tr -d ' ')
  assert_eq "$running $healthy" "$(default_expected)" "the default settings expect a different number of containers or healthchecks than quadlet/ has"
  grep -q 'hs_services_expected' scripts/check.sh || _fail "check.sh does not work out its expectations from the enabled services"
  if grep -qE '\-ge [0-9]+ \]' scripts/check.sh; then _fail "check.sh has a hardcoded count again"; fi
}
test_bootstrap_starts_the_enabled_services_and_the_defaults_reach_every_unit() {
  local unit bad="" closure
  grep -q 'systemctl --user start \$SERVICES_ENABLED' scripts/bootstrap.sh || _fail "bootstrap.sh does not start SERVICES_ENABLED"
  closure=" $(bash -c '. lib/config.sh && hs_config_load services && . lib/render.sh && hs_services_closure quadlet "$SERVICES_ENABLED"' | tr '\n' ' ') "
  # every container is either enabled by default or pulled in (Requires=) by one that is: a unit that nothing reaches would never run
  for unit in $(cd quadlet && ls *.container | sed 's/\.container$//'); do case "$closure" in *" $unit "*) ;; *) bad="$bad $unit(never started)" ;; esac; done
  assert_eq "" "$bad" "units the default settings would never start"
  for unit in $(sed -n 's/^SERVICES_ENABLED="\([^"]*\)".*/\1/p' config/services.example.conf); do [ -f "quadlet/$unit.container" ] || bad="$bad $unit(no unit)"; done
  assert_eq "" "$bad" "default enabled services without a unit file"
}

# ---- secrets and what must stay out of git -----------------------------------------------------------------------------------
test_env_examples_hold_placeholders_not_passwords() {
  local f bad=""
  for f in env/*.example; do
    while IFS='=' read -r k v; do
      case "$k" in *PASSWORD*|*SECRET*|*TOKEN*|*KEY*) [ "$v" = CHANGE_ME ] || bad="$bad $f:$k" ;; esac
    done < <(grep -E '^[A-Z_]+=' "$f"); done
  assert_eq "" "$bad" "secret-looking keys that are not CHANGE_ME"
}
test_real_env_files_are_ignored_by_git() {
  grep -qxF 'env/*.env' .gitignore || _fail ".gitignore must ignore env/*.env"
  grep -qxF 'optional/enabled' .gitignore || _fail ".gitignore must ignore optional/enabled"
  assert_eq "" "$(tracked 'env/*.env' '*.env' | grep -v '\.example$')" "a real .env file is tracked"
}
test_no_secret_shaped_strings_in_tracked_files() {
  local hits
  hits=$(git grep -InE '(-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{30,}|gho_[A-Za-z0-9]{30,}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{32,}|tskey-[A-Za-z0-9-]{16,})' -- . ':!tests/static.test.sh' 2>/dev/null || true)
  assert_eq "" "$hits" "secret-shaped strings"
  hits=$(git grep -InE '^[A-Za-z_]*(PASSWORD|SECRET|TOKEN)[A-Za-z_]*=[^$"'"'"'[:space:]C][^[:space:]]{7,}' -- ':!*.md' ':!tests/' ':!scripts/' ':!backup/' 2>/dev/null | grep -v 'CHANGE_ME' || true)
  assert_eq "" "$hits" "assignments of a literal password"
}
test_download_stack_is_not_in_git() {
  local hits
  hits=$(git grep -IliE 'qbittorrent|radarr|sonarr|prowlarr' -- . ':!tests/' 2>/dev/null || true)
  assert_eq "" "$hits" "the download stack must stay local only: tracked files that mention it"
  assert_eq "" "$(tracked | grep -iE 'qbittorrent|radarr|sonarr|prowlarr|arr-first-setup' || true)" "tracked file names"
}
test_no_ai_attribution_in_history() {
  local n; n=$(git log --format=%B 2>/dev/null | grep -ciE '^co-authored-by:.*(claude|anthropic|copilot|gpt)|generated with.*(claude|ai)|🤖' || true)
  assert_eq 0 "$n" "commit messages with AI attribution"
}

# ---- the repo's own manifests ------------------------------------------------------------------------------------------------
test_drift_manifest_paths_exist_in_the_repo() {
  local p bad=""
  for p in $(sed -n "/^manifest='/,/'\$/p" scripts/drift.sh | sed "s/^manifest='//; s/'\$//" | cut -d'|' -f1); do [ -e "$p" ] || bad="$bad $p"; done
  assert_eq "" "$bad" "drift.sh compares files that no longer exist in the repo"
  [ "$(sed -n "/^manifest='/,/'\$/p" scripts/drift.sh | wc -l | tr -d ' ')" -ge 15 ] || _fail "the drift manifest looks too short"
}
test_every_installed_file_exists() {
  local p bad=""
  for p in $(grep -oE '"\$K/[A-Za-z0-9._-]+"|\$K/[A-Za-z0-9._-]+' scripts/setup-kodi.sh | tr -d '"' | sed 's#^\$K/#host/kodi/#' | sort -u); do [ -e "$p" ] || bad="$bad $p"; done
  assert_eq "" "$bad" "setup-kodi.sh installs files that do not exist"
  bad=""
  for p in $(grep -oE '\$root/(backup|systemd-user|host/system)/[A-Za-z0-9._$ {}-]+' scripts/setup-backup.sh | grep -v '\$f' | sed 's#^\$root/##' | sort -u); do [ -e "$p" ] || bad="$bad $p"; done
  for p in backup/backup.sh backup/restore.sh backup/verify.sh backup/restore-server.sh backup/host-snapshot.sh systemd-user/homeserver-backup.service systemd-user/homeserver-backup.timer systemd-user/homeserver-backup-verify.service systemd-user/homeserver-backup-verify.timer host/system/homeserver-host-snapshot.service host/system/homeserver-host-snapshot.timer; do [ -e "$p" ] || bad="$bad $p"; done
  assert_eq "" "$bad" "setup-backup.sh installs files that do not exist"
}
test_bootstrap_config_files_exist() {
  local p bad=""
  for p in monitoring/prometheus.yml monitoring/loki-config.yml monitoring/alloy.alloy monitoring/grafana/provisioning/datasources/datasources.yml monitoring/grafana/provisioning/dashboards/dashboards.yml monitoring/grafana/dashboards/performance.json monitoring/grafana/dashboards/logs.json host/quadlet-overrides.example/jellyfin.container.d/10-local.conf host/quadlet-overrides.example/jellyfin.container.d/20-gpu-intel-or-amd.conf.example; do [ -e "$p" ] || bad="$bad $p"; done
  assert_eq "" "$bad" "files bootstrap.sh installs that do not exist"
}

# ---- data files --------------------------------------------------------------------------------------------------------------
test_json_and_xml_files_are_well_formed() {
  require_cmd python3 || return 0
  local f bad=""
  for f in $(tracked '*.json'); do python3 -I -c 'import json,sys; json.load(open(sys.argv[1]))' "$f" 2>/dev/null || bad="$bad $f"; done
  for f in $(tracked '*.xml' '*.svg'); do python3 -I -c 'import sys,xml.dom.minidom as m; m.parse(sys.argv[1])' "$f" 2>/dev/null || bad="$bad $f"; done
  assert_eq "" "$bad" "malformed JSON/XML/SVG"
}
test_dashboards_have_the_fixed_ids_drift_sh_looks_up() {
  require_cmd python3 || return 0
  local f uid
  for f in performance logs; do
    uid=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["uid"])' monitoring/grafana/dashboards/$f.json)
    assert_eq "hs-$f" "$uid" "dashboard uid of $f.json (drift.sh checks hs-performance and hs-logs)"
  done
}
test_systemd_units_have_the_required_sections() {
  local f bad=""
  for f in systemd-user/*.service host/system/*.service host/kodi/kodi-appliance.service; do grep -q '^\[Service\]' "$f" && grep -q '^ExecStart=' "$f" || bad="$bad $f"; done
  for f in systemd-user/*.timer host/system/*.timer; do grep -q '^\[Timer\]' "$f" && grep -qE '^(OnCalendar|OnBootSec|OnUnitActiveSec)=' "$f" || bad="$bad $f"; done
  assert_eq "" "$bad" "unit files missing [Service]/ExecStart or [Timer]/schedule"
}
test_kodi_sudoers_allows_only_the_two_console_switches() {
  # the kodi user may switch to the text console and back, and do nothing else as root
  local rules; rules=$(grep -vE '^\s*(#|$)' host/kodi/kodi-debug.sudoers)
  assert_eq 'kodi ALL=(root) NOPASSWD: /usr/bin/chvt 2, /usr/bin/chvt 7' "$rules" "the whole sudoers rule"
  assert_not_contains "$rules" '*' "no wildcards"
  if command -v visudo >/dev/null 2>&1; then visudo -cf host/kodi/kodi-debug.sudoers >/dev/null 2>&1 || _fail "visudo rejects the sudoers rule"; fi
}
test_kodi_service_runs_the_installed_launcher() {
  assert_file_has host/kodi/kodi-appliance.service 'ExecStart=/usr/local/lib/kodi-appliance/run-kodi'
  assert_file_has host/kodi/kodi-appliance.service 'Restart=always'
  assert_file_has host/kodi/kodi-appliance.service 'User=kodi'
  assert_file_has scripts/setup-kodi.sh 'run-kodi'
}
test_networkd_dropin_keeps_netplans_command() {
  # replacing ExecStart would drop netplan's own --any --dns -o routable -i <nic> and break normal boots; the drop-in may only cap the wait
  assert_file_lacks host/kodi/networkd-wait-online.conf 'ExecStart' "must not replace the wait command"
  assert_file_has host/kodi/networkd-wait-online.conf 'TimeoutStartSec=15'
  assert_file_has host/kodi/networkd-wait-online.conf 'KillSignal=SIGKILL'
}
test_kodi_keymap_binds_the_debug_terminal_and_stepping() {
  assert_file_has host/kodi/appliance-remote.xml 'debug-terminal.py'
  assert_file_has host/kodi/appliance-remote.xml 'StepBack'
  assert_file_has host/kodi/appliance-remote.xml 'StepForward'
}
test_kodi_settings_keep_exposure_services_off() {
  local s
  for s in services.wsdiscovery services.zeroconf services.esenabled; do
    grep -A0 "id=\"$s\"" host/kodi/guisettings-appliance.xml | grep -q '>false<' || _fail "$s must be false in guisettings-appliance.xml"
  done
}

# ---- documentation ------------------------------------------------------------------------------------------------------------
test_markdown_links_between_files_resolve() {
  local f link target bad=""
  for f in README.md AGENTS.md CLAUDE.md $(tracked 'docs/*.md'); do
    [ -f "$f" ] || continue
    while read -r link; do
      case "$link" in http*|mailto:*|'#'*|'') continue ;; esac
      target="${link%%#*}"; target="${target%% *}"
      [ -e "$(dirname "$f")/$target" ] || bad="$bad $f->$link"
    done < <(grep -oE '\]\([^)]+\)' "$f" | sed 's/^](//; s/)$//')
  done
  assert_eq "" "$bad" "links to files that do not exist"
}

# ---- settings (docs/PLATFORM_PLAN.md) ----
config_keys() { git ls-files 'config/*.example.conf' | while read -r f; do grep -E '^[A-Z][A-Z0-9_]*=' "$f" | cut -d= -f1; done; }
code_files() { git ls-files | grep -vE '^(tests/|config/|docs/|README|AGENTS|CLAUDE)' | while read -r f; do [ -f "$f" ] && head -c 60 "$f" | grep -q '^#!' && echo "$f"; done; }
test_every_setting_in_the_example_files_is_read_by_some_script() {
  local k unused=""
  for k in $(config_keys); do
    case "$k" in SVC_*) continue ;; esac     # the per-container limits are read by name in lib/render.sh: see the next test
    # a setting is read by a script, or named by a "# @SETTING" marker in a tracked config file that the renderer fills in
    code_files | xargs grep -lw -- "$k" >/dev/null 2>&1 || grep -q "# @$k" monitoring/*.yml || unused="$unused $k"; done
  assert_eq "" "$unused" "settings that no script reads (remove them, or wire them up)"
}
test_every_container_has_a_memory_and_a_cpu_setting_and_nothing_else_has() {
  local u k bad="" want have
  for u in $(cd quadlet && ls *.container | sed 's/\.container$//'); do
    k="SVC_$(echo "$u" | tr 'a-z-' 'A-Z_')"; for t in MEMORY_MAX CPUS; do grep -q "^${k}_$t=" config/services.example.conf || bad="$bad ${k}_$t(missing)"; done
  done
  want=$(cd quadlet && ls *.container | wc -l | tr -d ' '); have=$(grep -c '^SVC_[A-Z_]*_MEMORY_MAX=' config/services.example.conf)
  assert_eq "$want" "$have" "memory settings versus container units"
  assert_eq "$want" "$(grep -c '^SVC_[A-Z_]*_CPUS=' config/services.example.conf)" "CPU settings versus container units"
  assert_eq "" "$bad" "container units without their limit settings"
  grep -q 'SVC_' lib/render.sh || _fail "lib/render.sh no longer reads the SVC_ settings"
  # the defaults must say what the tracked units already say, or the default settings would make drop-ins
  assert_eq "1g" "$(sed -n 's/^SVC_LOKI_MEMORY_MAX=\([^ ]*\).*/\1/p' config/services.example.conf)" "loki"; assert_eq "384m" "$(sed -n 's/^SVC_ALLOY_MEMORY_MAX=\([^ ]*\).*/\1/p' config/services.example.conf)" "alloy"
  assert_eq "" "$(grep -h '^PodmanArgs=' quadlet/*.container | sed -E 's/--memory=[^ ]+//g; s/--memory-swap=[^ ]+//g; s/--cpus=[^ ]+//g; s/[[:space:]]+//g' | sed '/^PodmanArgs=$/d')" "a tracked unit has PodmanArgs other than limits (the renderer would drop them)"
}
test_no_script_keeps_a_private_default_for_a_setting() {
  local k hits=""
  for k in $(config_keys); do hits="$hits$(code_files | grep -v '^lib/' | xargs grep -nE "\\$\\{$k:-" 2>/dev/null)"; done
  assert_eq "" "$hits" "a \${SETTING:-default} line: the default belongs in config/*.example.conf"
}
test_the_example_files_hold_no_secret_looking_names() {
  local k bad=""
  for k in $(config_keys); do case "$k" in *PASSWORD*|*SECRET*|*TOKEN*|*KEY*|*CREDENTIAL*) case "$k" in *_FILE|*_PATH|*_DIR) ;; *) bad="$bad $k" ;; esac ;; esac; done
  assert_eq "" "$bad" "secret-looking names in committed configuration"
}
test_only_the_example_files_are_committed_and_local_ones_are_ignored() {
  assert_eq "" "$(git ls-files config | grep -v '^config/[a-z]*\.example\.conf$')" "tracked files in config/ other than the examples"
  grep -qxF 'config/local/' .gitignore || _fail "config/local/ is not in .gitignore"
  [ -n "$(git ls-files 'config/*.example.conf')" ] || _fail "no example files are tracked"
}
test_every_script_that_loads_settings_uses_the_one_loader_and_fails_if_it_is_missing() {
  local f bad=""
  for f in $(git ls-files 'scripts/*.sh' 'backup/*.sh'); do
    [ "$f" = scripts/config.sh ] && continue   # the tool itself loads in its own way and is tested in config.test.sh
    grep -q 'hs_config_load' "$f" || continue
    grep -qE '^\. (lib/config\.sh|"\$\(dirname "\$0"\)/\.\./lib/config\.sh"|"\$here/\.\./lib/config\.sh") && hs_config_load [a-z ]+ \|\| exit 1' "$f" || bad="$bad $f"
  done
  assert_eq "" "$bad" "scripts that load settings without stopping when that fails"
}

test_every_port_setting_has_a_unit_and_check_sh_has_no_hardcoded_web_port() {
  local k u bad="" pairs="PORT_JELLYFIN:jellyfin PORT_IMMICH:immich-server PORT_NEXTCLOUD:nextcloud PORT_GRAFANA:grafana"
  for k in $pairs; do u=${k#*:}; k=${k%%:*}; grep -q "^$k=" config/network.example.conf || bad="$bad $k(no setting)"; [ -f "quadlet/$u.container" ] || bad="$bad $u(no unit)"
    grep -q "$k" lib/render.sh || bad="$bad $k(not in render.sh)"; grep -q "\$$k" scripts/check.sh || bad="$bad $k(check.sh)"; done
  assert_eq "" "$bad" "port settings that are not wired through"
  # the default of each port must be what the tracked unit publishes, or the default settings would make a drop-in
  assert_eq "8096" "$(sed -n 's/^PORT_JELLYFIN=\([0-9]*\).*/\1/p' config/network.example.conf)"; grep -q '^PublishPort=8096:8096' quadlet/jellyfin.container || _fail "jellyfin does not publish 8096"
  grep -q '^PublishPort=2283:2283' quadlet/immich-server.container || _fail "immich"; grep -q '^PublishPort=8081:80' quadlet/nextcloud.container || _fail "nextcloud"; grep -q '^PublishPort=3000:3000' quadlet/grafana.container || _fail "grafana"
  if grep -nE '(8096|2283|8081|3000)' scripts/check.sh | grep -v '^[0-9]*:#' | grep -q .; then _fail "check.sh has a hardcoded web port"; fi
  if grep -nE '127\.0\.0\.1:3000' scripts/drift.sh | grep -q .; then _fail "drift.sh has a hardcoded Grafana port"; fi
}
test_every_setting_marker_in_a_tracked_file_names_a_real_setting() {
  local m bad="" f
  for f in monitoring/prometheus.yml monitoring/loki-config.yml; do for m in $(grep -o '# @[A-Z_]*' "$f" | sed 's/# @//'); do grep -q "^$m=" config/*.example.conf || bad="$bad $f:$m"; done; done
  assert_eq "" "$bad" "markers without a setting"
  [ "$(grep -c '# @' monitoring/prometheus.yml)" = 1 ] && [ "$(grep -c '# @' monitoring/loki-config.yml)" = 1 ] || _fail "expected exactly one marked line in each monitoring file"
}
test_every_exposure_setting_has_a_unit_that_publishes_a_port() {
  local k u bad="" pairs="EXPOSE_JELLYFIN:jellyfin EXPOSE_IMMICH:immich-server EXPOSE_NEXTCLOUD:nextcloud EXPOSE_GRAFANA:grafana EXPOSE_LOKI:loki EXPOSE_ALLOY:alloy"
  for k in $pairs; do u=${k#*:}; k=${k%%:*}; grep -q "^$k=" config/network.example.conf || bad="$bad $k"; grep -q '^PublishPort=' "quadlet/$u.container" || bad="$bad $u(publishes nothing)"; grep -q "$k" lib/render.sh || bad="$bad $k(render.sh)"; done
  assert_eq "" "$bad" "exposure settings that are not wired through"
  assert_eq "127.0.0.1" "$(sed -n 's/^PublishPort=\([0-9.]*\):3100:3100/\1/p' quadlet/loki.container)" "loki's own binding must match EXPOSE_LOKI's default (localhost)"
}
test_every_module_manifest_is_wired_to_real_things() {
  local id d u bad="" k p
  for d in modules/*/; do
    id=$(basename "$d")
    [ -f "modules/$id/module.conf" ] || { bad="$bad $id(no module.conf)"; continue; }
    for u in $(sed -n 's/^UNITS="\(.*\)".*/\1/p' "modules/$id/module.conf"); do [ -f "quadlet/$u.container" ] || bad="$bad $id:$u(no unit)"; done
    for p in $(sed -n 's/^PORTS="\(.*\)".*/\1/p' "modules/$id/module.conf"); do grep -q "^$p=" config/network.example.conf || bad="$bad $id:$p(no port setting)"; done
    for k in $(sed -n 's/^SECRETS="\(.*\)".*/\1/p' "modules/$id/module.conf"); do [ -f "env/$k-server.env.example" ] || [ -f "env/$k.env.example" ] || bad="$bad $id:$k(no env template)"; done
  done
  assert_eq "" "$bad" "module manifests that point at something that is not there"
  assert_eq 9 "$(ls modules | wc -l | tr -d ' ')" "the number of modules: add the new one's tests"
}
test_the_install_scripts_that_run_on_the_mac_still_use_nothing_newer_than_bash_3_2_now_including_the_module_library() {
  local f bad=""
  for f in lib/modules.sh lib/render.sh; do
    grep -v '^[[:space:]]*#' "$f" | grep -nE 'declare +-[A-Za-z]*A|local +-[A-Za-z]*A|mapfile|readarray|\$\{[A-Za-z_]+(,,|\^\^|,|\^)\}|\$\{[A-Za-z_]+@[UuLQEPAa]\}|\[\[ +-v |coproc|&>>|\|&' >/dev/null && bad="$bad $f"
  done
  assert_eq "" "$bad" "Bash 4 only constructs in"
}
test_every_folder_a_modules_units_mount_is_accounted_for_in_its_manifest() {
  # so that removing a module can never leave a folder of it behind unnoticed: each mounted home folder is data, configuration, or the parent of data
  local d id u v ok bad="" w p
  for d in modules/*/; do
    id=$(basename "$d"); grep -q '^KIND=container' "modules/$id/module.conf" || continue
    for u in $(bash -c '. lib/config.sh; hs_config_load services; . lib/render.sh; . lib/modules.sh; hs_mod_units quadlet "$1"' _ "$id"); do
      for v in $(sed -n 's/^Volume=%h\/\([^:]*\):.*/\1/p' "quadlet/$u.container"); do
        [ "$v" = "homelab/monitoring/textfile" ] && continue            # the shared metrics folder belongs to no module
        ok=0
        for w in $(sed -n 's/^DATA_PATHS="\(.*\)".*/\1/p;s/^CONFIG_PATHS="\(.*\)".*/\1/p' "modules/$id/module.conf"); do
          case "$v" in "$w"|"$w"/*) ok=1 ;; esac; case "$w" in "$v"/*) ok=1 ;; esac
        done
        [ "$ok" = 1 ] || bad="$bad $id:$u:$v"
      done
    done
  done
  assert_eq "" "$bad" "folders a unit mounts that its module's DATA_PATHS or CONFIG_PATHS do not name (removal would leave them behind)"
}
test_the_paths_a_manifest_may_delete_are_all_inside_the_projects_folders() {
  local d id rel bad=""
  for d in modules/*/; do id=$(basename "$d")
    for rel in $(sed -n 's/^DATA_PATHS="\(.*\)".*/\1/p;s/^CONFIG_PATHS="\(.*\)".*/\1/p' "modules/$id/module.conf"); do
      case "$rel" in homeserver/?*|homelab/?*|backup-host) ;; *) bad="$bad $id:$rel" ;; esac; case "$rel" in *..*|/*) bad="$bad $id:$rel" ;; esac
    done
  done
  assert_eq "" "$bad" "manifest paths outside ~/homeserver, ~/homelab and ~/backup-host"
}
test_the_root_owned_paths_a_manifest_may_remove_are_specific_files_under_etc_or_usr_local() {
  local d id p bad="" f
  for d in modules/*/; do id=$(basename "$d"); f="modules/$id/module.conf"
    for p in $(sed -n 's/^SYS_FILES="\(.*\)".*/\1/p;s/^SYS_CONFIG="\(.*\)".*/\1/p' "$f"); do
      case "$p" in /etc/?*/?*|/etc/?*.*|/usr/local/?*/?*|/etc/kodi-appliance) ;; *) bad="$bad $id:$p" ;; esac
      case "$p" in *..*|*\**|*\?*|/etc/systemd/system|/etc/systemd|/etc/default|/etc/sudoers.d|/usr/local/lib|/usr/local/sbin|/usr/local/bin) bad="$bad $id:$p" ;; esac
    done
    for p in $(sed -n 's/^USER_UNIT_FILES="\(.*\)".*/\1/p' "$f"); do case "$p" in */*|..*) bad="$bad $id:$p" ;; esac; done
    for p in $(sed -n 's/^KEEP_PATHS="\(.*\)".*/\1/p' "$f"); do case "$p" in homeserver/?*|homelab/?*) ;; *) bad="$bad $id:$p" ;; esac; done
    # a system module that removes anything must say how it is installed, so install and remove stay a pair
    if grep -q '^KIND=system' "$f" && grep -qE '^SYS_(PACKAGES|FILES|CONFIG)="[^"]' "$f"; then
      i=$(sed -n 's/^INSTALLER="\(.*\)".*/\1/p' "$f"); [ -n "$i" ] && [ -x "scripts/$i" ] || bad="$bad $id:no-installer"
    fi
  done
  assert_eq "" "$bad" "root-owned paths a manifest may remove must be specific files or folders under /etc or /usr/local (not the shared folders themselves)"
}
test_the_readme_only_shows_commands_that_exist_and_links_that_resolve() {
  local bad="" sub l
  # every "dominara <word>" the README shows is a word the command knows (a case label in scripts/dominara)
  for sub in $(grep -o 'dominara [a-z]*' README.md | awk '{print $2}' | sort -u); do
    grep -qE "(^|[ |])${sub}([|)]| *\))" scripts/dominara || bad="$bad cmd:$sub"
  done
  # every local link points at something that is there
  for l in $(grep -oE '\]\((\.?/?[A-Za-z0-9_./-]+)(#[A-Za-z0-9_-]*)?\)' README.md | sed 's/^](//; s/)$//; s/#.*//' | sort -u); do
    case "$l" in http*|"") continue ;; esac
    [ -e "$l" ] || bad="$bad link:$l"
  done
  assert_eq "" "$bad" "README problems:"
}
run_tests "$@"
