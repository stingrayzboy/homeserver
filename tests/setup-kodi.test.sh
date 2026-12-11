#!/usr/bin/env bash
# scripts/setup-kodi.sh: installs Kodi as a TV appliance. sudo, apt-get, systemctl, useradd and friends are stand-ins that log;
# nothing is installed and no service is touched. What the script decides to do, and in which order, is real.
. "$(dirname "$0")/lib.sh"
SK="$REPO/scripts/setup-kodi.sh"

setup() {
  stub sudo 'case "$*" in
      *visudo*) [ -n "$VISUDO_FAIL" ] && exit 1 ;;
      "test -e"*) exit "${KODI_SETTINGS_EXIST:-1}" ;;
      "test -d"*) exit "${KODI_REPO_EXIST:-1}" ;;
      "grep -q"*) exit "${KODI_MARK_EXISTS:-1}" ;;
      "-u kodi curl"*) [ -n "$CURL_FAIL" ] && exit 22 ;;
    esac; exit 0'
  stub id 'if [ "$1" = -u ]; then echo "${FAKE_UID:-1000}"; elif [ "$1" = kodi ]; then exit "${KODI_USER_EXISTS:-1}"; else exec /usr/bin/id "$@"; fi'
  stub podman 'echo jellyfin'; stub lspci 'echo "00:02.0 VGA compatible controller: Intel Corporation"'
  stub systemctl 'case "$*" in "cat systemd-networkd-wait-online.service") exit "${HAS_NETWORKD:-0}" ;; esac; exit 0'
  stub apt-get 'exit 0'; stub visudo 'exit 0'
}
# The script asks the real file system whether /etc/default/kodi-appliance exists (no sudo), so on a box that already has Kodi set up the answer
# would depend on the machine. Run a copy that asks about a sandbox file instead; everything else is unchanged.
sk() { [ -d "${FAKE:-/nonexistent}/lib" ] || mkrepo; sed "s#\[ ! -e /etc/default/kodi-appliance \]#[ ! -e \"$SB/kodi-appliance.default.exists\" ]#" "$SK" > "$FAKE/scripts/setup-kodi.sh"; run bash "$FAKE/scripts/setup-kodi.sh" "$@"; }

test_help_and_unknown_option() {
  require_linux || return 0; setup; sk --help; assert_rc 0; assert_out "--no-autostart"; assert_out "--vm"; assert_out "--undo"
  assert_not_out "set -euo pipefail" "help printed code"; assert_not_out 'autostart=1; vm=0'
  sk --bogus; assert_rc 2; assert_err "unknown option"; assert_not_called '^sudo'
}
test_refuses_root() { require_linux || return 0; setup; export FAKE_UID=0; sk; assert_rc 1; assert_err "not root"; assert_not_called '^sudo'; }
test_a_default_install_goes_through_the_six_steps_and_starts_kodi() {
  require_linux || return 0; setup; sk; assert_rc 0
  assert_out "1/6 Packages"; assert_out "6/6 Start-up"; assert_out "Jellyfin was not touched"
  assert_called 'apt-get install -y -qq kodi xorg xinit alsa-utils evtest vainfo curl'
  assert_called 'sudo systemctl enable --now kodi-appliance.service'
}
test_no_autostart_installs_but_does_not_enable() {
  require_linux || return 0; setup; sk --no-autostart; assert_rc 0; assert_not_called 'enable --now kodi-appliance'; assert_out "not started"
  assert_called 'install -m 644 host/kodi/kodi-appliance.service /etc/systemd/system/'
}
test_the_kodi_user_is_a_login_less_service_account() {
  require_linux || return 0; setup; sk; assert_rc 0; assert_called 'useradd --create-home --shell /usr/sbin/nologin --groups audio,video,input,render kodi'
  assert_not_called 'sudo usermod'; assert_not_called 'passwd'; assert_not_called 'sudoers.d/kodi$'
}
test_an_existing_kodi_user_is_reused() { require_linux || return 0; setup; export KODI_USER_EXISTS=0; sk; assert_rc 0; assert_not_called 'useradd'; assert_out "exists"; }
test_intel_driver_only_on_intel_gpus() {
  require_linux || return 0; setup; sk; assert_called 'install -y -qq intel-media-va-driver'
  setup; : > "$CALLS"; stub lspci 'echo "00:02.0 VGA compatible controller: NVIDIA"'; sk; assert_not_called 'intel-media-va-driver'
}
test_the_keymap_is_installed_and_existing_kodi_settings_are_kept() {
  require_linux || return 0; setup; sk; assert_called 'install -o kodi -g kodi -m 644 host/kodi/appliance-remote.xml /home/kodi/.kodi/userdata/keymaps/appliance-remote.xml'
  assert_called 'guisettings-appliance.xml /home/kodi/.kodi/userdata/guisettings.xml'
  setup; : > "$CALLS"; export KODI_SETTINGS_EXIST=0; sk; assert_not_called 'guisettings-appliance.xml'; assert_out "left alone"
}
test_the_jellyfin_addon_repo_is_downloaded_once_and_unpacked_safely() {
  require_linux || return 0; setup; sk; assert_called 'curl -fsSL -m 60 -o /home/kodi/jellyfin-repo.zip https://kodi.jellyfin.org/repository.jellyfin.kodi.zip'
  assert_called 'python3 -I -c import zipfile'; assert_called 'rm -f /home/kodi/jellyfin-repo.zip'
  setup; : > "$CALLS"; export KODI_REPO_EXIST=0; sk; assert_not_called '^sudo -u kodi curl'; assert_out "already there"
}
test_no_internet_for_the_addon_repo_is_not_fatal() { require_linux || return 0; setup; export CURL_FAIL=1; sk; assert_rc 0; assert_out "could not download it"; assert_called 'enable --now kodi-appliance'; }
test_scripts_and_service_are_installed_to_the_right_places() {
  require_linux || return 0; setup; sk; assert_rc 0
  assert_called 'install -m 755 host/kodi/wait-for-jellyfin host/kodi/display-connected host/kodi/run-kodi /usr/local/lib/kodi-appliance/'
  assert_called 'install -m 644 host/kodi/debug-terminal.py /usr/local/lib/kodi-appliance/debug-terminal.py'
}
test_the_sudoers_rule_is_checked_before_it_goes_live() {
  require_linux || return 0; setup; sk; assert_rc 0
  assert_called 'install -m 440 host/kodi/kodi-debug.sudoers /etc/sudoers.d/kodi-debug.new'; assert_called 'visudo -cf /etc/sudoers.d/kodi-debug.new'
  assert_called 'mv /etc/sudoers.d/kodi-debug.new /etc/sudoers.d/kodi-debug'; assert_before 'visudo -cf' 'mv /etc/sudoers.d/kodi-debug.new'
}
test_a_bad_sudoers_rule_is_removed_and_stops_the_install() {
  require_linux || return 0; setup; export VISUDO_FAIL=1; sk; assert_rc 1; assert_err "sudoers check failed"
  assert_called 'rm -f /etc/sudoers.d/kodi-debug.new'; assert_not_called 'mv /etc/sudoers.d/kodi-debug.new'; assert_not_called 'enable --now kodi-appliance'
}
test_the_boot_wait_is_capped_only_where_the_unit_exists() {
  require_linux || return 0; setup; sk; assert_called 'install -m 644 host/kodi/networkd-wait-online.conf /etc/systemd/system/systemd-networkd-wait-online.service.d/10-short-wait.conf'
  assert_out "no longer waits more than 15 s"
  setup; : > "$CALLS"; export HAS_NETWORKD=1; sk; assert_rc 0; assert_not_called 'networkd-wait-online.conf'
}
test_a_normal_install_writes_the_default_settings_but_never_over_existing_ones() {
  require_linux || return 0; setup; sk; assert_called 'install -m 644 host/kodi/kodi-appliance.default /etc/default/kodi-appliance'
}
test_existing_default_settings_are_left_alone() {
  require_linux || return 0; setup; : > "$SB/kodi-appliance.default.exists"; sk; assert_rc 0
  assert_not_called 'kodi-appliance.default /etc/default/kodi-appliance'; assert_not_called 'tee /etc/default/kodi-appliance'
}
test_vm_mode_uses_the_display_adapter_or_a_dummy_screen() {
  require_linux || return 0; setup; sk --vm; assert_rc 0
  if ls /dev/dri/card* >/dev/null 2>&1; then assert_out "using the VM's display adapter"; assert_not_called 'xserver-xorg-video-dummy'
  else assert_out "a virtual (invisible) 1080p monitor"; assert_called 'xserver-xorg-video-dummy'; assert_called 'xorg-vm-dummy.conf /etc/kodi-appliance/xorg-vm-dummy.conf'; fi
  assert_called 'tee /etc/default/kodi-appliance'
}
test_the_old_vm_workaround_is_cleaned_up() { require_linux || return 0; setup; sk; assert_called 'rm -f /etc/systemd/system/kodi-appliance.service.d/vm.conf'; }
test_undo_removes_the_service_and_nothing_else() {
  require_linux || return 0; setup; sk --undo; assert_rc 0; assert_out "Back to the normal console"
  assert_called 'systemctl disable --now kodi-appliance.service'; assert_called 'rm -f /etc/systemd/system/kodi-appliance.service /etc/sudoers.d/kodi-debug /etc/systemd/system/systemd-networkd-wait-online.service.d/10-short-wait.conf'
  assert_called 'start getty@tty7.service'; assert_not_called 'apt-get'; assert_not_called 'userdel'; assert_not_called 'purge'; assert_not_called 'rm -rf'
}
test_warns_when_jellyfin_is_not_running_but_carries_on() {
  require_linux || return 0; setup; stub podman 'echo something-else'; sk; assert_rc 0; assert_out "the jellyfin container is not running"
}
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- the Jellyfin port (phase 2b) ----
test_with_the_default_port_the_defaults_file_gets_no_jellyfin_address() {
  require_linux || return 0; setup; sk; assert_rc 0; assert_not_called 'JELLYFIN_URL'; assert_not_called 'sed -i'
}
test_a_different_jellyfin_port_is_written_for_the_start_script_and_marked() {
  require_linux || return 0; setup; usercfg network 'PORT_JELLYFIN=8920'; sk; assert_rc 0; assert_out "Kodi's start script will wait for Jellyfin on port 8920"
  assert_called 'tee -a /etc/default/kodi-appliance'; assert_file_has "$CALLS" 'sed -i /^# set by setup-kodi.sh from PORT_JELLYFIN/,+1d /etc/default/kodi-appliance'
}
test_going_back_to_the_default_port_takes_the_line_out_again() {
  require_linux || return 0; setup; export KODI_MARK_EXISTS=0; sk; assert_rc 0; assert_out "Jellyfin is back on its usual port: the JELLYFIN_URL line was removed"
}
run_tests "$@"
