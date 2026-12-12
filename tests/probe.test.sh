#!/usr/bin/env bash
# lib/probe.sh and scripts/probe.sh: the hardware step. Facts are read from saved copies of real kinds of machine (tests/fixtures/machines/*: /proc, /sys, /dev
# and the output of lspci, ss, ip, df, uname and systemd-detect-virt), so every rule is tested against a machine that is not this one.
. "$(dirname "$0")/lib.sh"
FX="$TESTS_DIR/fixtures/machines"
# PR machine [option]: the probe script on a saved machine
PR() { local m="$1"; shift; run bash "$REPO/scripts/probe.sh" --root "$FX/$m/root" --fixture "$FX/$m" "$@"; }
# has LEVEL ID : the decisions contain that level and id
has() { printf '%s\n' "$O" | grep -q "^$1|$2|" || _fail "no $1 decision called $2 in: $(printf '%s' "$O" | cut -d'|' -f1,2 | tr '\n' ' ')"; }
lacks() { ! printf '%s\n' "$O" | grep -q "^[a-z]*|$1|" || _fail "unexpected decision $1"; }

# ---- the facts ----
test_the_facts_of_the_owners_real_build_are_read_from_its_files() {
  PR elitedesk-before; assert_rc 0
  assert_out "ARCH=x86_64"; assert_out "CPU_CORES=6"; assert_out "INTEL_GEN=8"; assert_out "MEM_MB=7421"; assert_out "DISK_FREE_GB=151"; assert_out "VIRT=none"
  assert_out 'GPU_VENDORS="intel"'; assert_out "GPU_RENDER_NODE=yes"; assert_out "HUC=not_running"; assert_out "NETWORK=wired"; assert_out "THERMAL_MAX_C=52"; assert_out 'PORTS_IN_USE="22"'
  assert_out 'CPU_MODEL="Intel(R) Core(TM) i5-8500T CPU @ 2.10GHz"'
}
test_the_intel_generation_comes_from_the_model_name_in_both_styles() {
  PR wifi-laptop; assert_out "INTEL_GEN=11"; PR old-pc; assert_out "INTEL_GEN=4"; PR amd-desktop; assert_out "INTEL_GEN="; assert_not_out "INTEL_GEN=5"
}
test_a_virtual_machine_a_phone_sized_board_and_two_graphics_chips_are_read_correctly() {
  PR vm-small; assert_out "VIRT=microsoft"; assert_out 'GPU_VENDORS="other"'; assert_out "GPU_RENDER_NODE=no"
  PR raspberry-pi; assert_out "ARCH=aarch64"; assert_out "CPU_CORES=4"; assert_out 'GPU_VENDORS="none"'
  PR two-gpus; assert_out 'GPU_VENDORS="intel nvidia"'
  PR wifi-laptop; assert_out "NETWORK=wireless"; assert_out "HUC=unknown"
}
test_network_names_that_are_not_real_connections_are_ignored() {
  PR elitedesk-before; assert_out "NETWORK=wired"; assert_not_out "podman"
}
test_nothing_is_guessed_when_a_file_cannot_be_read() {
  run env HS_PROBE_ROOT="$SB/empty" HS_PROBE_FIXTURE="$SB/empty" bash -c ". '$REPO/lib/probe.sh'; hs_probe_facts"; assert_rc 0
  assert_out "ARCH=unknown"; assert_out "MEM_MB=0"; assert_out "HUC=unknown"; assert_out 'GPU_VENDORS="none"'; assert_out "NETWORK=none"
}

# ---- the decisions ----
test_the_owners_machine_is_fine_and_offers_the_low_power_encoder() {
  PR elitedesk-before --decide; assert_rc 0
  has ok arch; has ok memory; has ok disk; has ok gpu; has warn huc; has ok network; has ok thermal; has ok ports
  assert_out "set:HOST_GPU=intel"; assert_out "offer:huc-lowpower"; assert_out "about 8 GB of memory"; lacks virtual
}
test_once_the_low_power_encoder_is_running_it_is_not_offered_again() {
  PR elitedesk-after --decide; has ok huc; assert_not_out "offer:huc-lowpower"
}
test_a_port_that_is_already_in_use_stops_the_install_before_anything_changes() {
  PR elitedesk-port-clash --decide; assert_rc 1; has refuse ports; assert_out "8096 3000"; assert_out "PORT_"
}
test_a_port_held_by_a_module_that_is_already_installed_is_ours_and_not_a_clash() {
  local home="$SB/h2"; mkdir -p "$home/.config/containers/systemd"; cp "$REPO/quadlet/jellyfin.container" "$home/.config/containers/systemd/"
  run env HOME="$home" HS_PROBE_ROOT="$FX/elitedesk-port-clash/root" HS_PROBE_FIXTURE="$FX/elitedesk-port-clash" bash "$REPO/scripts/probe.sh" --decide
  assert_rc 1; assert_out "port 3000"; assert_not_out "8096 3000"; assert_not_out "port 8096"
}
test_a_virtual_machine_skips_the_graphics_steps_and_says_why() {
  PR vm-small --decide; assert_rc 0; has info virtual; has warn memory; has warn disk; lacks gpu; lacks huc
  assert_out "drop:immich-machine-learning"; assert_out "about 4 GB"; assert_out "(microsoft)"
}
test_amd_graphics_are_used_but_called_experimental_and_plenty_of_memory_needs_no_ceilings() {
  PR amd-desktop --decide; has warn gpu; assert_out "set:HOST_GPU=amd"; assert_out "only tested Intel"; assert_out "plenty, so no memory ceilings"; lacks huc
}
test_nvidia_is_explained_and_left_out_exactly_as_the_guide_does() {
  PR nvidia-box --decide; has info gpu; assert_out "set:HOST_GPU=none"; assert_out "extra steps"; lacks huc
}
test_two_graphics_chips_make_the_wizard_ask() {
  PR two-gpus --decide; has warn gpu; assert_out "offer:choose-gpu"
}
test_wifi_only_and_a_hot_machine_get_a_warning_each_and_an_unreadable_encoder_is_not_guessed() {
  PR wifi-laptop --decide; has warn network; has warn thermal; has info huc; assert_out "offer:throttle"; assert_out "78 degrees"; assert_out "reserve this computer's address"; assert_not_out "offer:huc-lowpower"
}
test_an_arm_computer_is_allowed_with_a_warning_and_an_unknown_processor_is_refused() {
  PR raspberry-pi --decide; assert_rc 0; has warn arch; has info gpu
  PR riscv-board --decide; assert_rc 1; has refuse arch; assert_out "riscv64"
}
test_an_old_small_machine_gets_every_warning_and_is_refused_for_lack_of_disk() {
  PR old-pc --decide; assert_rc 1; has refuse disk; has warn memory; has info huc; assert_out "too old to be sure"; assert_out "Only 15 GB"; assert_not_out "offer:huc-lowpower"
}
test_every_decision_line_has_a_level_an_id_a_reason_and_an_effect() {
  local m d bad=""; for d in "$FX"/*/; do m="$(basename "$d")"; PR "$m" --decide; printf '%s\n' "$O" | awk -F'|' 'NF!=4 || $1 !~ /^(ok|info|warn|refuse)$/ || $3=="" || $4=="" {print FILENAME": "$0; bad=1} END {exit bad}' || bad="$bad $m"; done
  assert_eq "" "$bad" "malformed decision lines in:"
}
test_the_report_explains_in_words_and_says_what_it_would_set() {
  PR elitedesk-before --report; assert_rc 0; assert_out "What I found:"; assert_out "What I would do about it:"; assert_out "[ok] Intel graphics found"; assert_out "(set:HOST_GPU=intel)"
}
test_the_probe_changes_nothing_and_needs_no_administrator_rights() {
  local before; before="$(find "$FX" -type f | sort | xargs cat | wc -c)"; PR elitedesk-before --report; assert_eq "$before" "$(find "$FX" -type f | sort | xargs cat | wc -c)" "fixtures untouched"
  ! grep -nE '(^|[ ;|(])sudo( |$)' "$REPO/lib/probe.sh" "$REPO/scripts/probe.sh" | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' | grep -q . || _fail "the probe calls sudo"
}
test_the_probe_reads_the_real_machine_when_no_fixture_is_given() {
  require_linux || return 0
  run bash "$REPO/scripts/probe.sh"; assert_rc 0; assert_out "ARCH="; assert_out "MEM_MB="; assert_not_out "MEM_MB=0"
}
test_unknown_options_are_refused() { run bash "$REPO/scripts/probe.sh" --nope; assert_rc 2; assert_err "unknown option"; }
run_tests "$@"
