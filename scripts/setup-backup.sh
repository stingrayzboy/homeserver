#!/usr/bin/env bash
# One-time backup setup. Run it ON THE SERVER, as your normal user, at the keyboard (it asks for your sudo password).
#   scripts/setup-backup.sh                       find the USB drive, show what is on it, ask before erasing it
#   scripts/setup-backup.sh --device /dev/sdb     name the drive yourself
#   options: --mount DIR        where the drive is mounted (default /mnt/backup)
#            --generate         make the encryption password without asking; it is NOT printed unless --print
#            --print            show a generated password on screen (default when a person is at the keyboard)
#            --erase DEVICE     skip the typed question; DEVICE must equal --device (for tests, never for your real drive)
#
# What it does, in order:
#   1. the drive: shows it, shows what is already on it, and ERASES it only after you type the confirmation;
#      makes one ext4 partition, mounts it by UUID at /mnt/backup (fstab, "nofail": a missing drive never blocks boot)
#   2. installs restic
#   3. makes the backup's encryption password (typed or generated, shown once) and starts the encrypted repository
#   4. installs the backup, restore, verify and restore-server scripts, the nightly (03:30) and weekly (Sunday 05:30) timers, and the
#      root-level snapshot of /etc and friends (03:15)
# It is safe to run again: a drive already set up, a password that exists and a repository that exists are left alone.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$here/.."
. "$(dirname "$0")/../lib/config.sh" && hs_config_load storage backup || exit 1   # the settings: scripts/config.sh show
MOUNT="$BACKUP_MOUNT"; DEVICE=""; generate=0; print=0; erase=""
while [ $# -gt 0 ]; do
  case "$1" in
    --device) DEVICE="$2"; shift ;; --mount) MOUNT="$2"; shift ;; --generate) generate=1 ;; --print) print=1 ;; --erase) erase="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, not root: the backup belongs to you. It uses sudo only where needed." >&2; exit 1; }
person=0; if [ -t 0 ] && [ -t 1 ]; then person=1; fi
say() { printf '%s\n' "$*"; }; rule() { say "------------------------------------------------------------------------"; }
PWF="$RESTIC_PASSWORD_FILE"

# ---------------------------------------------------------------- 1. the drive
rule; say "1. The backup drive"; rule
if mountpoint -q "$MOUNT" && [ -f "$MOUNT/.homeserver-backup" ]; then
  say "Already set up: $MOUNT is mounted and marked as the backup drive. Leaving it alone."
else
  if [ -z "$DEVICE" ]; then
    mapfile -t usb < <(lsblk -dpno NAME,TRAN | awk '$2=="usb"{print $1}')
    [ "${#usb[@]}" -eq 1 ] || { echo "I found ${#usb[@]} USB disks; name the one to use with --device /dev/sdX. (lsblk shows them.)" >&2; exit 1; }
    DEVICE="${usb[0]}"
  fi
  [ -b "$DEVICE" ] || { echo "$DEVICE is not a disk." >&2; exit 1; }
  case "$(lsblk -dno TYPE "$DEVICE")" in disk|loop) ;; *) false ;; esac || { echo "$DEVICE is not a whole disk (name the disk, not a partition)." >&2; exit 1; }
  # never touch a disk that holds the running system or anything mounted
  if lsblk -rno MOUNTPOINTS "$DEVICE" | grep -q .; then
    echo "$DEVICE (or a partition or volume on it) is in use:" >&2; lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS "$DEVICE" >&2
    echo "Unmount it first, and make sure this is the drive you mean." >&2; exit 1
  fi
  sudo -n true 2>/dev/null || sudo -v      # ask for the sudo password now, in plain view
  say "This is the drive I will use:"; lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MODEL,TRAN "$DEVICE"; say ""
  # look inside, read-only
  peek=$(mktemp -d); found=0
  for part in $(lsblk -lnpo NAME,FSTYPE "$DEVICE" | awk 'NF==2{print $1}'); do
    if sudo mount -o ro "$part" "$peek" 2>/dev/null; then
      found=1; say "Contents of $part (read-only look):"; ls -A "$peek" | head -15 | sed 's/^/    /'
      say "    ($(ls -A "$peek" | wc -l) item(s) at the top level, $(df -h --output=used "$peek" | tail -1 | tr -d ' ') used)"; sudo umount "$peek"
    fi
  done; rmdir "$peek"
  [ "$found" = 1 ] || say "(I could not read any file system on it: it is new, empty or damaged.)"
  say ""; say "Everything on $DEVICE will be ERASED and cannot be recovered."
  if [ -n "$erase" ]; then [ "$erase" = "$DEVICE" ] || { echo "--erase does not match --device." >&2; exit 1; }
  else
    [ "$person" = 1 ] || { echo "No person at the keyboard to confirm. Run this yourself (ssh -t)." >&2; exit 1; }
    read -r -p "Type  ERASE $(basename "$DEVICE")  to go on, anything else cancels: " ans
    [ "$ans" = "ERASE $(basename "$DEVICE")" ] || { say "Cancelled. Nothing was changed."; exit 1; }
  fi
  say "Partitioning and formatting (a few seconds)..."
  sudo wipefs -a "$DEVICE" >/dev/null
  printf 'label: gpt\n,,L\n' | sudo sfdisk -q "$DEVICE"
  sudo partprobe "$DEVICE" 2>/dev/null || true; sudo udevadm settle
  case "$DEVICE" in *[0-9]) PART="${DEVICE}p1" ;; *) PART="${DEVICE}1" ;; esac
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -b "$PART" ] && break; sleep 1; done; [ -b "$PART" ] || { echo "The new partition $PART did not appear." >&2; exit 1; }
  sudo mkfs.ext4 -q -F -L hs-backup -m 1 "$PART"
  uuid=$(sudo blkid -s UUID -o value "$PART")
  sudo mkdir -p "$MOUNT"
  sudo sed -i "\|# homeserver-backup\$|d" /etc/fstab
  echo "UUID=$uuid $MOUNT ext4 defaults,noatime,nofail,x-systemd.device-timeout=15 0 2 # homeserver-backup" | sudo tee -a /etc/fstab >/dev/null
  sudo systemctl daemon-reload; sudo mount "$MOUNT"
  sudo chown "$(id -un):$(id -gn)" "$MOUNT"; touch "$MOUNT/.homeserver-backup"
  say "Drive ready: $PART mounted at $MOUNT (by UUID, so it survives device names changing)."
fi

# ---------------------------------------------------------------- 2. restic
rule; say "2. restic"; rule
if command -v restic >/dev/null; then say "Already installed: $(restic version | head -1)"; else sudo apt-get install -y restic >/dev/null && say "Installed: $(restic version | head -1)"; fi

# ---------------------------------------------------------------- 3. password and repository
rule; say "3. The backup password and repository"; rule
umask 077; mkdir -p "$(dirname "$PWF")"; chmod 700 "$(dirname "$PWF")"
if [ -s "$PWF" ]; then say "A backup password already exists at $PWF. Keeping it."
else
  pw=""; src=generated
  if [ "$person" = 1 ] && [ "$generate" = 0 ]; then
    say "The backup is encrypted with a password. LOSE IT AND THE BACKUP CANNOT BE READ, even by me."
    say "Type your own (12+ characters), or press Enter to have a strong random one generated and shown once."
    while :; do
      printf '  > '; IFS= read -rs a; printf '\n'
      [ -z "$a" ] && break
      [ "${#a}" -ge 12 ] || { say "  Too short: use at least 12 characters."; continue; }
      printf '  Type it again to confirm\n  > '; IFS= read -rs b; printf '\n'
      [ "$a" = "$b" ] && { pw="$a"; src=you; break; } || say "  They did not match."
    done
  fi
  [ -n "$pw" ] || pw="$(openssl rand -hex 24)"
  printf '%s\n' "$pw" > "$PWF"; chmod 600 "$PWF"
  if [ "$src" = generated ]; then
    if [ "$person" = 1 ] || [ "$print" = 1 ]; then
      say ""; say "  GENERATED BACKUP PASSWORD (shown only now):"; say ""; say "    $pw"; say ""
    else say "  A password was generated but NOT printed (no person at the keyboard). Read it from $PWF."; fi
  fi
  if [ "$person" = 1 ] && [ "$generate" = 0 ]; then
    say "  Save it in your password manager NOW. A copy only on this server is lost if this server's SSD dies."
    while :; do read -r -p "  Type  saved  when it is in your password manager: " ok; [ "$ok" = saved ] && break; done
  fi
fi
export RESTIC_REPOSITORY="$MOUNT/restic" RESTIC_PASSWORD_FILE="$PWF"
if [ -f "$RESTIC_REPOSITORY/config" ]; then say "Repository already exists at $RESTIC_REPOSITORY."
else restic init >/dev/null && say "Created the encrypted repository at $RESTIC_REPOSITORY."; fi

# ---------------------------------------------------------------- 4. scripts and timers
rule; say "4. Scripts and timers"; rule
install -d "$HOME/homelab/backup" "$HOME/homelab/lib" "$HOME/homelab/config" "$HOME/.config/systemd/user" "$HOME/homelab/monitoring/textfile"
# the scripts below run from ~/homelab, outside this checkout, so the settings loader and the defaults travel with them (the same layout: backup/ lib/ config/)
install -m 644 "$root/lib/config.sh" "$HOME/homelab/lib/config.sh"
for f in "$root"/config/*.example.conf; do install -m 644 "$f" "$HOME/homelab/config/$(basename "$f")"; done
for f in backup restore verify restore-server; do install -m 755 "$root/backup/$f.sh" "$HOME/homelab/backup/$f.sh"; done
# the root-level half: a nightly snapshot of /etc and other files only root can read. The script is installed root-owned: a file you can edit must never run as root.
sudo install -m 755 -o root -g root "$root/backup/host-snapshot.sh" /usr/local/sbin/homeserver-host-snapshot
for f in homeserver-host-snapshot.service homeserver-host-snapshot.timer; do
  t=$(mktemp); sed "s/YOUR_USER/$(id -un)/g" "$root/host/system/$f" > "$t"; sudo install -m 644 -o root -g root "$t" "/etc/systemd/system/$f"; rm -f "$t"; done
sudo systemctl daemon-reload; sudo systemctl enable --now homeserver-host-snapshot.timer >/dev/null 2>&1
sudo systemctl start homeserver-host-snapshot.service && say "Host snapshot written to ~/backup-host ($(du -sh "$HOME/backup-host" | cut -f1))."
for f in homeserver-backup.service homeserver-backup.timer homeserver-backup-verify.service homeserver-backup-verify.timer; do
  install -m 644 "$root/systemd-user/$f" "$HOME/.config/systemd/user/$f"; done
systemctl --user daemon-reload; systemctl --user enable --now homeserver-backup.timer homeserver-backup-verify.timer >/dev/null 2>&1
say "Installed in ~/homelab/backup. Next runs:"; systemctl --user list-timers 'homeserver-backup*' --no-pager | sed -n '1,4p' | sed 's/^/    /'
rule; say "Done. Start the first backup now (it runs in the background; the first one is slow on a 5400 rpm USB drive):"
say "    systemctl --user start --no-block homeserver-backup.service"
say "    journalctl --user -u homeserver-backup -f"
