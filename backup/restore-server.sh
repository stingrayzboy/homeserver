#!/usr/bin/env bash
# Rebuild a whole server from the backup. Run as your NORMAL user (it uses sudo where needed) on a fresh Ubuntu LTS install that has
# the SAME user name, with the backup drive attached. With no --apply it only shows the plan and changes nothing.
#
#   restore-server.sh --mode disaster                the plan for replacing a dead SSD in THIS machine
#   restore-server.sh --mode disaster --apply        do it
#   restore-server.sh --mode clone --apply           an ADDITIONAL server: same software, settings and data, NEW machine identity
#
#   disaster  also restores the SSH host keys, hostname and Tailscale identity, so the machine looks unchanged to everything else
#   clone     leaves those out (SSH host keys, hostname, Tailscale, machine-id), so the copy cannot collide with the original:
#             give it its own name, join Tailscale as a new device and give it its own address. A copy of the data is just that, a COPY:
#             two servers do not share photos, accounts or databases (see the README, "Scaling out").
#   Neither mode restores /etc/fstab, /etc/netplan or the passwd files: the new install's own are right for the new disk. The old ones are
#   in ~/restore-host-reference for you to read.
#
# Options:  --password-file FILE   the backup password (default ~/homeserver/appdata/backup/restic-password). It is NOT in the backup of the
#                                  server you lost: put it there from your password manager, mode 600
#           --mount DIR            where the backup drive is (default /mnt/backup; mounted by its label hs-backup if it is not)
#           --repo-dir DIR         use a copy of the restic repository from this folder instead (for a clone with its own copy)
#           --snapshot ID          default latest
#           --skip a,b             skip phases: packages,data,host,databases,services
#           --root DIR             put the /etc files under DIR instead of / (tests only)
#           --force                go on although ~/homeserver already has files in it
set -euo pipefail
. "$(dirname "$0")/../lib/config.sh" && hs_config_load storage backup || exit 1   # the settings: see scripts/config.sh show
MODE=""; APPLY=0; FORCE=0; REPO_DIR=""; SNAP=latest; SKIP=""; ROOT=/
MOUNT="$BACKUP_MOUNT"; PWF="$RESTIC_PASSWORD_FILE"
here="$(cd "$(dirname "$0")" && pwd)"
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="$2"; shift ;; --apply) APPLY=1 ;; --force) FORCE=1 ;; --mount) MOUNT="$2"; shift ;; --repo-dir) REPO_DIR="$2"; shift ;;
    --snapshot) SNAP="$2"; shift ;; --skip) SKIP="$2"; shift ;; --root) ROOT="$2"; shift ;; --password-file) PWF="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
case "$MODE" in disaster|clone) ;; *) echo "Say what you are doing: --mode disaster (replace this machine's disk) or --mode clone (an additional server)." >&2; exit 2 ;; esac
[ "$(id -u)" != 0 ] || { echo "Run as your normal user, not root." >&2; exit 1; }
skip() { case ",$SKIP," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
say() { printf '%s\n' "$*"; }; rule() { say "------------------------------------------------------------------------"; }
step() { rule; say "$*"; rule; }
act() { if [ "$APPLY" = 1 ]; then "$@"; else say "    (plan) $*"; fi; }
SUDO=sudo; OWN="--same-owner --numeric-owner"; [ "$ROOT" = / ] || { SUDO=""; OWN="--no-same-owner"; }

step "Preflight"
if [ -n "$REPO_DIR" ]; then REPO="$REPO_DIR"
else
  if ! mountpoint -q "$MOUNT"; then
    say "The backup drive is not mounted at $MOUNT. Trying its label (hs-backup)..."
    [ -e /dev/disk/by-label/hs-backup ] || { echo "No drive labelled hs-backup. Attach the backup drive, or give --repo-dir." >&2; exit 1; }
    MOUNTED_BY_US=1
    [ "$APPLY" = 1 ] && { sudo mkdir -p "$MOUNT"; sudo mount -o ro /dev/disk/by-label/hs-backup "$MOUNT"; } || say "    (plan) sudo mount -o ro /dev/disk/by-label/hs-backup $MOUNT"
  fi
  REPO="$MOUNT/restic"
fi
[ -s "$PWF" ] || { echo "No backup password at $PWF. Create that file (mode 600) with the password from your password manager, or use --password-file." >&2; exit 1; }
[ "$(stat -c %a "$PWF")" = 600 ] || { echo "$PWF must be mode 600 (chmod 600 it)." >&2; exit 1; }
[ -f "$REPO/config" ] || [ "$APPLY" = 0 ] || { echo "No restic repository at $REPO." >&2; exit 1; }
export RESTIC_REPOSITORY="$REPO" RESTIC_PASSWORD_FILE="$PWF"
if [ -f "$REPO/config" ]; then
  restic snapshots --json "$SNAP" > /tmp/.rs.$$ 2>/dev/null || { rm -f /tmp/.rs.$$; echo "Cannot open the backup (wrong password, or no snapshot '$SNAP')." >&2; exit 1; }
  info=$(python3 - /tmp/.rs.$$ <<'PY'
import json,sys
s=json.load(open(sys.argv[1]))[-1]
print(s["short_id"], s["time"][:19].replace("T"," "), s.get("hostname",""), " ".join(s["paths"]))
PY
  ); rm -f /tmp/.rs.$$
  say "Backup: snapshot $(echo "$info" | cut -d' ' -f1) from $(echo "$info" | cut -d' ' -f2-3), taken on host $(echo "$info" | cut -d' ' -f4)"
  case "$info" in *"$HOME/homeserver"*) ;; *) echo "That backup holds a different home folder than $HOME. Create the same user name first." >&2; exit 1 ;; esac
fi
if [ -n "$(ls -A "$HOME/homeserver" 2>/dev/null)" ] && [ "$FORCE" = 0 ] && ! skip data; then
  echo "$HOME/homeserver already has files in it. This script is for a fresh install; it will not write over a live server (--force overrides, or --skip data)." >&2; exit 1; fi
say "Mode: $MODE.  $([ "$APPLY" = 1 ] && echo 'APPLYING.' || echo 'Plan only: nothing is changed. Add --apply to do it.')"
if [ "$APPLY" = 1 ]; then read -r -p "Type  REBUILD  to go on: " ans; [ "$ans" = REBUILD ] || { say "Cancelled."; exit 1; }; fi

if ! skip packages; then
  step "1. Packages"
  PK="podman samba smbclient smartmontools rsync ffmpeg vainfo restic openssh-server unattended-upgrades"
  lspci 2>/dev/null | grep -qiE 'vga|display' && lspci | grep -iE 'vga|display' | grep -qi intel && PK="$PK intel-media-va-driver"
  act sudo apt-get install -y $PK
  command -v tailscale >/dev/null || say "    Tailscale is not installed. Install it yourself (curl -fsSL https://tailscale.com/install.sh | sh) and, for a clone, run: sudo tailscale up"
fi

if ! skip data; then
  step "2. Data and settings (everything under ~/homeserver, ~/homelab and your unit files)"
  say "    This is about 200 GB on the original server: expect an hour or more from a 5400 rpm USB drive."
  act mkdir -p "$HOME/homeserver" "$HOME/homelab"
  if [ "$APPLY" = 1 ]; then
    rlog=$(mktemp); podman unshare restic restore "$SNAP" --target / 2>&1 | tee "$rlog" || true
    grep -q '^Summary: Restored' "$rlog" || { echo "The restore did not finish." >&2; exit 1; }
    # restic also tries to set the owner of the folders ABOVE your home (/home); that belongs to the real root and is expected to fail.
    # Any other error means files are missing: stop.
    bad=""; while read -r p; do if [ "${HOME#"$p"/}" = "$HOME" ]; then bad="$bad $p"; fi; done < <(grep '^ignoring error for ' "$rlog" | sed -E 's/^ignoring error for ([^:]+):.*/\1/')
    rm -f "$rlog"; [ -z "$bad" ] || { echo "Restore errors on: $bad" >&2; exit 1; }
  else say "    (plan) podman unshare restic restore $SNAP --target /"; fi
fi

if ! skip host; then
  step "3. Machine settings from /etc ($MODE mode)"
  HOSTDIR="$HOME/backup-host"
  if [ "$APPLY" = 1 ] && [ ! -f "$HOSTDIR/etc.tar.gz" ]; then echo "No $HOSTDIR/etc.tar.gz: was the data phase skipped, or is this backup older than the host snapshot?" >&2; exit 1; fi
  common="etc/samba etc/smartd.conf etc/ssh/sshd_config.d etc/containers/systemd etc/systemd/system/homeserver-host-snapshot.service etc/systemd/system/homeserver-host-snapshot.timer etc/systemd/system/timers.target.wants/homeserver-host-snapshot.timer etc/apt/apt.conf.d/20auto-upgrades etc/apt/apt.conf.d/50unattended-upgrades"
  ident="etc/ssh/ssh_host_ecdsa_key etc/ssh/ssh_host_ecdsa_key.pub etc/ssh/ssh_host_ed25519_key etc/ssh/ssh_host_ed25519_key.pub etc/ssh/ssh_host_rsa_key etc/ssh/ssh_host_rsa_key.pub etc/hostname"
  wanted="$common"; [ "$MODE" = disaster ] && wanted="$common $ident"
  say "    From etc.tar.gz: $wanted"
  stwanted="var/lib/samba/private var/spool/cron usr/local/sbin/homeserver-host-snapshot"; [ "$MODE" = disaster ] && stwanted="$stwanted var/lib/tailscale"
  say "    From state.tar.gz: $stwanted"
  say "    Not restored in either mode (read them in ~/restore-host-reference): fstab, netplan, passwd, shadow, group, sudoers, machine-id, subuid, subgid, and the rest of /etc (the new install's own is right)."
  if [ "$APPLY" = 1 ]; then
    ref="$HOME/restore-host-reference"; mkdir -p "$ref/etc" "$ref/info"; tar -xzf "$HOSTDIR/etc.tar.gz" -C "$ref" 2>/dev/null || true
    cp -r "$HOSTDIR/info/." "$ref/info/" 2>/dev/null || true
    [ -d "$ROOT" ] || $SUDO mkdir -p "$ROOT"
    pick() { local tarball="$1"; shift; local list=() p; for p in "$@"; do tar -tzf "$tarball" "$p" >/dev/null 2>&1 && list+=("$p"); done; printf '%s\n' "${list[@]}"; }
    mapfile -t L1 < <(pick "$HOSTDIR/etc.tar.gz" $wanted); mapfile -t L2 < <(pick "$HOSTDIR/state.tar.gz" $stwanted)
    systemctl is-active --quiet smbd 2>/dev/null && sudo systemctl stop smbd || true
    [ "${#L1[@]}" -gt 0 ] && [ -n "${L1[0]}" ] && $SUDO tar -xzf "$HOSTDIR/etc.tar.gz" -C "$ROOT" $OWN "${L1[@]}"
    [ "${#L2[@]}" -gt 0 ] && [ -n "${L2[0]}" ] && $SUDO tar -xzf "$HOSTDIR/state.tar.gz" -C "$ROOT" $OWN "${L2[@]}"
    say "    restored: ${L1[*]} ${L2[*]}"
    if [ "$ROOT" = / ]; then
      sudo systemctl daemon-reload
      systemctl list-unit-files smbd.service >/dev/null 2>&1 && sudo systemctl enable --now smbd >/dev/null 2>&1 || true
      [ "$MODE" = disaster ] && { sudo systemctl restart ssh 2>/dev/null || true; sudo systemctl restart tailscaled 2>/dev/null || true; }
    fi
    # the data's ownership depends on the subuid range: warn if this install gave the user a different one
    old=$(grep "^$(id -un):" "$ref/etc/subuid" 2>/dev/null || true); new=$(grep "^$(id -un):" /etc/subuid 2>/dev/null || true)
    [ -z "$old" ] || [ "$old" = "$new" ] || say "    WARNING: this install's subuid range ($new) differs from the old one ($old). Container-owned files would have the wrong owner: fix /etc/subuid first."
  fi
fi

if ! skip services; then
  step "4. Start the services"
  act sudo loginctl enable-linger "$(id -un)"
  act systemctl --user daemon-reload
  # the databases start empty and are filled from the dumps; everything else follows
  # Folders the units mount but the backup leaves out (live Postgres folders, caches that rebuild themselves) do not exist yet:
  # create every host folder a unit mounts, or those containers refuse to start ("statfs ...: no such file or directory").
  if [ "$APPLY" = 1 ]; then
    for u in "$HOME"/.config/containers/systemd/*.container; do
      sed -n 's/^Volume=%h\/\([^:]*\).*/\1/p' "$u"
    done | sort -u | while read -r d; do [ -e "$HOME/$d" ] || { mkdir -p "$HOME/$d"; say "    created $HOME/$d"; }; done
  else say "    (plan) create every folder the units mount that the backup leaves out (postgres, caches)"; fi
  act systemctl --user start immich-database nextcloud-database
  [ "$APPLY" = 1 ] && for _ in $(seq 1 60); do [ "$(podman inspect -f '{{.State.Health.Status}}' immich-database 2>/dev/null)" = healthy ] && [ "$(podman inspect -f '{{.State.Health.Status}}' nextcloud-database 2>/dev/null)" = healthy ] && break; sleep 3; done
fi

if ! skip databases; then
  step "5. Databases from the dumps"
  for n in immich nextcloud; do act "$here/restore.sh" db "$n" "$SNAP" --load --yes; done
fi

if ! skip services; then
  step "6. Start everything else"
  for u in jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy node-exporter; do
    act systemctl --user start "$u" || say "    !! $u did not start: see  journalctl --user -u $u"
  done
  act systemctl --user enable --now homeserver-backup.timer homeserver-backup-verify.timer
  if [ "$APPLY" = 1 ]; then sleep 90; podman ps --format '{{.Names}}\t{{.Status}}' | sort; fi
fi
step "Done"
if [ "$APPLY" = 1 ]; then
  say "Next: scripts/drift.sh from your computer; open Jellyfin, Immich and Nextcloud and look at a photo and a file; run ~/homelab/backup/verify.sh."
  [ "$MODE" = clone ] && say "A clone: set its hostname (sudo hostnamectl set-hostname ...), join Tailscale (sudo tailscale up), give it its own address, and install a fresh SSH host identity (it already has its own)."
  if [ "${MOUNTED_BY_US:-0}" = 1 ]; then   # the drive was mounted read-only for the rebuild: give it back to the nightly backup
    sudo mount -o remount,rw "$MOUNT"
    grep -q '# homeserver-backup$' /etc/fstab || echo "LABEL=hs-backup $MOUNT ext4 defaults,noatime,nofail,x-systemd.device-timeout=15 0 2 # homeserver-backup" | sudo tee -a /etc/fstab >/dev/null
    sudo systemctl daemon-reload
    say "The backup drive is mounted read-write again and in /etc/fstab, so tonight's backup continues the same repository."
  fi
fi
