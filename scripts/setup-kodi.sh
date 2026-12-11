#!/usr/bin/env bash
# Optional: turn this server into a TV box. Plug it into a TV or monitor and it starts Kodi full screen, driven by a USB remote.
# Installs Kodi, a dedicated "kodi" user, the remote keymap, the start-at-boot service and a debug terminal (Ctrl+Alt+T on a USB
# keyboard, back with Ctrl+Alt+F7). Read docs/KODI_APPLIANCE.md first; Jellyfin keeps running in Podman and is not touched. Run it ON THE SERVER as your normal user:
#   scripts/setup-kodi.sh                 install everything and start Kodi now and at every boot
#   scripts/setup-kodi.sh --no-autostart  install, but do not start it at boot (start by hand: sudo systemctl start kodi-appliance)
#   scripts/setup-kodi.sh --vm            a test VM (uses the VM's display adapter; a virtual monitor if it has none). Not for the real mini PC
#   scripts/setup-kodi.sh --undo          stop and remove the services; the kodi user and its settings stay
# Safe to run again. It asks for sudo for the system parts only.
set -euo pipefail
. "$(dirname "$0")/../lib/config.sh" && hs_config_load network || exit 1   # the settings: scripts/config.sh show
autostart=1; vm=0; undo=0
while [ $# -gt 0 ]; do
  case "$1" in
    --autostart) autostart=1 ;; --no-autostart) autostart=0 ;; --vm) vm=1 ;; --undo) undo=1 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
[ "$(id -u)" != 0 ] || { echo "Run as your normal user, not root (it uses sudo where needed)." >&2; exit 1; }
cd "$(dirname "$0")/.."
K=host/kodi; say() { printf '\n== %s\n' "$*"; }

if [ "$undo" = 1 ]; then
  say "Removing the Kodi service (Kodi itself, the kodi user and Jellyfin are left alone)"
  sudo systemctl disable --now kodi-appliance.service 2>/dev/null || true
  sudo rm -f /etc/systemd/system/kodi-appliance.service /etc/sudoers.d/kodi-debug /etc/systemd/system/systemd-networkd-wait-online.service.d/10-short-wait.conf && sudo systemctl daemon-reload
  sudo systemctl start getty@tty7.service 2>/dev/null || true
  echo "  done. Back to the normal console."; exit 0
fi

command -v podman >/dev/null && podman ps --format '{{.Names}}' | grep -qx jellyfin \
  || echo "NOTE: the jellyfin container is not running. Kodi can be installed anyway, but the library needs Jellyfin (scripts/bootstrap.sh)."

say "1/6 Packages (Kodi, Xorg, the Intel video driver and tools to test the remote)"
sudo NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y -qq kodi xorg xinit alsa-utils evtest vainfo curl
# The Intel driver only exists for Intel GPUs. On AMD install mesa-va-drivers yourself; on a VM there is no GPU at all.
if lspci 2>/dev/null | grep -qiE 'VGA.*Intel|Display.*Intel'; then sudo apt-get install -y -qq intel-media-va-driver; fi

say "2/6 The kodi user (no password, no sudo, no SSH; only video, audio and input access)"
if ! id kodi >/dev/null 2>&1; then sudo useradd --create-home --shell /usr/sbin/nologin --groups audio,video,input,render kodi; echo "  created"; else echo "  exists"; fi
# nologin is right for a service user, but 'sudo -u kodi' commands and Kodi's own add-ons that run scripts need a real shell path to exist.
sudo -u kodi mkdir -p /home/kodi/.kodi/userdata/keymaps

say "3/6 Remote keymap and starting settings"
sudo install -o kodi -g kodi -m 644 "$K/appliance-remote.xml" /home/kodi/.kodi/userdata/keymaps/appliance-remote.xml
if ! sudo test -e /home/kodi/.kodi/userdata/guisettings.xml; then
  sudo install -o kodi -g kodi -m 644 "$K/guisettings-appliance.xml" /home/kodi/.kodi/userdata/guisettings.xml; echo "  starting settings installed"
else echo "  Kodi already has its own settings; left alone"; fi

say "4/6 Jellyfin for Kodi: the official add-on repository (downloaded once, needs internet now, not later)"
R=/home/kodi/.kodi/addons/repository.jellyfin.kodi
if sudo test -d "$R"; then echo "  already there"
elif sudo -u kodi curl -fsSL -m 60 -o /home/kodi/jellyfin-repo.zip https://kodi.jellyfin.org/repository.jellyfin.kodi.zip; then
  sudo -u kodi python3 -I -c 'import zipfile; zipfile.ZipFile("/home/kodi/jellyfin-repo.zip").extractall("/home/kodi/.kodi/addons")'
  sudo rm -f /home/kodi/jellyfin-repo.zip; echo "  installed (Kodi asks once to enable it: answer Yes)"
else echo "  could not download it (no internet?). Run this script again when online; the rest still works."; fi

say "5/6 The start-at-boot service (installed, enabled only with --autostart)"
sudo install -d /usr/local/lib/kodi-appliance /etc/kodi-appliance
sudo install -m 755 "$K/wait-for-jellyfin" "$K/display-connected" "$K/run-kodi" /usr/local/lib/kodi-appliance/
sudo install -m 644 "$K/debug-terminal.py" /usr/local/lib/kodi-appliance/debug-terminal.py
sudo install -m 644 "$K/kodi-appliance.service" /etc/systemd/system/
# Lets Kodi (Ctrl+Alt+T) switch to the text console, and nothing else. Checked before it is installed so a typo cannot break sudo.
sudo install -m 440 "$K/kodi-debug.sudoers" /etc/sudoers.d/kodi-debug.new
sudo visudo -cf /etc/sudoers.d/kodi-debug.new >/dev/null && sudo mv /etc/sudoers.d/kodi-debug.new /etc/sudoers.d/kodi-debug || { sudo rm -f /etc/sudoers.d/kodi-debug.new; echo "sudoers check failed" >&2; exit 1; }
if [ "$vm" = 1 ]; then
  # A VM usually has a display adapter (Hyper-V: hyperv_drm), so Kodi shows in the VM window like on real hardware. Only a machine with
  # no display device at all gets a virtual monitor, which nobody can see.
  if ls /dev/dri/card* >/dev/null 2>&1; then echo 'KODI_X_ARGS=' | sudo tee /etc/default/kodi-appliance >/dev/null; echo "  VM mode: using the VM's display adapter"
  else
    sudo apt-get install -y -qq xserver-xorg-video-dummy
    sudo install -m 644 "$K/xorg-vm-dummy.conf" /etc/kodi-appliance/xorg-vm-dummy.conf
    echo 'KODI_X_ARGS="-config /etc/kodi-appliance/xorg-vm-dummy.conf"' | sudo tee /etc/default/kodi-appliance >/dev/null
    echo "  VM mode: no display adapter, so a virtual (invisible) 1080p monitor"
  fi
elif [ ! -e /etc/default/kodi-appliance ]; then sudo install -m 644 "$K/kodi-appliance.default" /etc/default/kodi-appliance; fi
# Kodi's start script waits for Jellyfin at JELLYFIN_URL (default http://127.0.0.1:<the shipped port>). Only when PORT_JELLYFIN differs from the shipped
# default is a line written; it is marked, so it can be taken out again if the port goes back. The Jellyfin add-on's own server address, inside Kodi, is yours to change.
mark="# set by setup-kodi.sh from PORT_JELLYFIN"; defport=$(sed -n 's/^PORT_JELLYFIN=\([0-9]*\).*/\1/p' config/network.example.conf)
if [ "$PORT_JELLYFIN" != "$defport" ]; then
  sudo sed -i "/^$mark/,+1d" /etc/default/kodi-appliance; printf '%s\nJELLYFIN_URL=http://127.0.0.1:%s\n' "$mark" "$PORT_JELLYFIN" | sudo tee -a /etc/default/kodi-appliance >/dev/null
  echo "  Kodi's start script will wait for Jellyfin on port $PORT_JELLYFIN (the add-on inside Kodi needs the new address typed in once)"
elif sudo grep -q "^$mark" /etc/default/kodi-appliance 2>/dev/null; then sudo sed -i "/^$mark/,+1d" /etc/default/kodi-appliance; echo "  Jellyfin is back on its usual port: the JELLYFIN_URL line was removed"; fi
sudo rm -f /etc/systemd/system/kodi-appliance.service.d/vm.conf   # old VM-only workaround, now part of run-kodi
# Without a network cable, boot waits the full 2 minutes for "network online", which also holds back Jellyfin and Kodi. Cap it at 15 s.
if systemctl cat systemd-networkd-wait-online.service >/dev/null 2>&1; then
  sudo install -d /etc/systemd/system/systemd-networkd-wait-online.service.d
  sudo install -m 644 "$K/networkd-wait-online.conf" /etc/systemd/system/systemd-networkd-wait-online.service.d/10-short-wait.conf
  echo "  boot no longer waits more than 15 s for a network"
fi
sudo systemctl daemon-reload

say "6/6 Start-up"
if [ "$autostart" = 1 ]; then
  sudo systemctl enable --now kodi-appliance.service
  echo "  Kodi starts now and at every boot. Debug terminal: Ctrl+Alt+T on a USB keyboard (Ctrl+Alt+F7 returns to Kodi). Back out with: scripts/setup-kodi.sh --undo"
else echo "  not started. Try it by hand: sudo systemctl start kodi-appliance. Make it permanent: run this script again without --no-autostart."; fi
echo; echo "Done. Jellyfin was not touched."
