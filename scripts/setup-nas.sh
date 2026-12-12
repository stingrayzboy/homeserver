#!/usr/bin/env bash
# Share this server's folders on your network (Samba) and let the disks warn you about their health (SMART).
#   scripts/setup-nas.sh            install and start it
# Run as your normal user: it asks for sudo for the system parts only. Safe to run again: a smb.conf that already shares your folders is left alone.
# Windows and Mac then see the server as a drive with Movies, TV, Music, Shared and Home Videos folders. To remove it again: scripts/module.sh remove nas
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$here/.."
[ "$(id -u)" != 0 ] || { echo "Run as your normal user, not root (it uses sudo where needed)." >&2; exit 1; }
say() { printf '%s\n' "$*"; }
say "1/3 Packages: samba, smbclient, smartmontools"
sudo NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y -qq samba smbclient smartmontools
say "2/3 Your folders as shares"
if sudo grep -q '^\[Movies\]' /etc/samba/smb.conf 2>/dev/null; then say "  /etc/samba/smb.conf already shares them: left alone"
else
  # the file the package made is kept beside it, so removing this module can put it back
  if [ -f /etc/samba/smb.conf ] && [ ! -e /etc/samba/smb.conf.before-homeserver ]; then sudo cp -p /etc/samba/smb.conf /etc/samba/smb.conf.before-homeserver; fi
  sudo install -m 644 "$root/host/smb.conf.example" /etc/samba/smb.conf
  sudo sed -i "s/YOUR_USER/$(id -un)/g" /etc/samba/smb.conf
  sudo testparm -s >/dev/null 2>&1 || { echo "  the new smb.conf did not pass testparm: look at it with  sudo testparm -s" >&2; exit 1; }
  say "  written"
fi
say "3/3 Starting"
sudo systemctl enable --now smbd.service smartmontools.service >/dev/null 2>&1 || true
sudo systemctl restart smbd.service
if [ -t 0 ] && [ -t 1 ]; then say "Choose the Samba password (it is separate from your login password):"; sudo smbpasswd -a "$(id -un)"
else say "Set the Samba password yourself:  sudo smbpasswd -a $(id -un)"; fi
say "Done. Connect from a Mac or PC to  smb://$(hostname -I 2>/dev/null | awk '{print $1}')  (Windows: \\\\that-address)."
