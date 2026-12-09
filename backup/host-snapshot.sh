#!/usr/bin/env bash
# Runs as ROOT, nightly at 03:15 (homeserver-host-snapshot.timer), so the normal-user backup at 03:30 can include what only root can read:
# /etc (Samba, fstab, SMART, SSH, network, sudoers, the subuid maps), the Samba password database, the Tailscale identity,
# and plain-text facts about the machine (packages, disks, network). Output: ~/backup-host, private to the owner.
# Installed to /usr/local/sbin by scripts/setup-backup.sh (root-owned: a file you can edit must never run as root).
#   homeserver-host-snapshot <user>
set -euo pipefail
OWNER="${1:?usage: homeserver-host-snapshot <user>}"
HOME_DIR="$(getent passwd "$OWNER" | cut -d: -f6 || true)"; [ -d "$HOME_DIR" ] || { echo "no such user: $OWNER" >&2; exit 1; }
OUT="${HOST_SNAPSHOT_DIR:-$HOME_DIR/backup-host}"
umask 077
install -d -m 700 -o "$OWNER" -g "$(id -gn "$OWNER")" "$OUT"
tmp="$(mktemp -d "$OUT/.tmp.XXXXXX")"; trap 'rm -rf "$tmp"' EXIT
tar_ok() { local rc=0; "$@" || rc=$?; [ "$rc" = 0 ] || [ "$rc" = 1 ]; }        # tar exits 1 when a file changed while it was read: fine
tar_ok tar -C / -czf "$tmp/etc.tar.gz" etc
extra=(); for p in var/lib/samba/private var/lib/tailscale var/spool/cron usr/local; do [ -e "/$p" ] && extra+=("$p"); done
tar_ok tar -C / -czf "$tmp/state.tar.gz" "${extra[@]}"
mkdir "$tmp/info"
run() { local f="$1"; shift; { "$@" > "$tmp/info/$f" 2>&1; } || true; }
run os-release.txt cat /etc/os-release;  run uname.txt uname -a;           run hostnamectl.txt hostnamectl
run packages-manual.txt apt-mark showmanual;  run packages-all.txt dpkg --get-selections
run snaps.txt snap list;                 run disks.txt lsblk -f;           run lvm.txt lvs
run network.txt ip -br address;          run enabled-units.txt systemctl list-unit-files --state=enabled
run firewall.txt ufw status verbose;     run linger.txt loginctl show-user "$OWNER"
run podman-images.txt sudo -u "$OWNER" podman images --digests
echo "$(date +%s)" > "$tmp/STAMP"
chown -R "$OWNER:$(id -gn "$OWNER")" "$tmp"
mkdir -p "$OUT/info"; rm -rf "$OUT/info"; mv "$tmp/info" "$OUT/info"
mv -f "$tmp/etc.tar.gz" "$tmp/state.tar.gz" "$OUT/"; mv -f "$tmp/STAMP" "$OUT/STAMP"
echo "host snapshot written to $OUT ($(du -sh "$OUT" | cut -f1))"
