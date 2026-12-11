#!/usr/bin/env bash
# Storage preflight: is ALL of the server's storage actually available before anything is installed? Read-only; changes nothing.
#   scripts/preflight.sh            check, print one line per finding, exit 0 only if every check passes
#   scripts/preflight.sh --help
# scripts/bootstrap.sh runs this first and stops if it fails (to skip it on purpose: bootstrap.sh --skip-storage-check).
# It checks, for the disk that holds / and your home folder (and ~/homeserver, ~/homelab if they point somewhere else):
#   1. nothing is wasted underneath: no unassigned space in the LVM volume group, no unpartitioned space at the end of the disk,
#      and the filesystem fills its volume (the Ubuntu installer's default leaves HALF the disk unused: README step 1);
#   2. the filesystem is not mounted read-only (a disk with errors is remounted read-only by the kernel);
#   3. there is enough free space for the images and data (default 20 GB; PREFLIGHT_MIN_FREE_GB);
#   4. every drive listed in /etc/fstab is mounted (a missing drive silently turns its folder into an empty folder on the system disk);
#   5. the data folders exist or can be created, and are not broken links to a missing drive.
# Settings (scripts/config.sh show): PREFLIGHT_MIN_FREE_GB (20), PREFLIGHT_MAX_UNUSED_MB (1024: unused space tolerated), PREFLIGHT_FSTAB (/etc/fstab),
# HOST_HOSTNAME (empty: not checked). Change them in ~/.config/homeserver/storage.conf, or with an environment variable of the same name.
set -u
case "${1:-}" in
  -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
  "") ;;
  *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
esac
. "$(dirname "$0")/../lib/config.sh" && hs_config_load host storage || exit 1   # the settings: scripts/config.sh show
min_free_gb="$PREFLIGHT_MIN_FREE_GB"; max_unused_mb="$PREFLIGHT_MAX_UNUSED_MB"; fstab="$PREFLIGHT_FSTAB"
if [ -t 1 ]; then G=$'\033[32m'; R=$'\033[31m'; Y=$'\033[33m'; N=$'\033[0m'; else G=""; R=""; Y=""; N=""; fi
fails=0
ok()   { printf '  %s✔%s %s\n' "$G" "$N" "$*"; }
bad()  { printf '  %s✘%s %s\n' "$R" "$N" "$1"; shift; for l in "$@"; do printf '      %s\n' "$l"; done; fails=$((fails+1)); }
note() { printf '  %s·%s %s\n' "$Y" "$N" "$*"; }
gb()   { awk -v b="$1" 'BEGIN { printf "%.1f", b/1073741824 }'; }
limit=$((max_unused_mb * 1048576))

echo "Storage preflight"
# the filesystems to look at: the one under / and under the folders the services will use
paths="/ $HOME"; for p in "$HOME/homeserver" "$HOME/homelab"; do [ -e "$p" ] || [ -L "$p" ] && paths="$paths $p"; done
seen=" "
for p in $paths; do
  if [ -L "$p" ] && [ ! -e "$p" ]; then bad "$p is a link to somewhere that does not exist" "A drive is probably missing. Plug it in and mount it, or remove the link: ls -l $p"; continue; fi
  line="$(findmnt -no TARGET,SOURCE,FSTYPE,OPTIONS --target "$(readlink -f "$p" 2>/dev/null || echo "$p")" 2>/dev/null | head -1)"
  [ -n "$line" ] || { bad "cannot tell which disk $p is on (findmnt gave nothing)"; continue; }
  set -- $line; mp="$1"; src="${2%%\[*}"; fst="$3"; opts="$4"
  case "$seen" in *" $mp "*) continue ;; esac; seen="$seen$mp "
  echo; echo "$mp  ($src, $fst)"

  # 2. read-only
  if printf '%s' ",$opts," | grep -q ',ro,'; then
    bad "$mp is mounted READ-ONLY" "The kernel does this after disk errors. Look at: dmesg | tail -30, then reboot or fix the disk before going on."
  else ok "writable"; fi

  # 3. free space (only where the services will keep their data)
  if [ "$mp" = "$(findmnt -no TARGET --target "$HOME" 2>/dev/null | head -1)" ]; then
    avail_kb="$(df -Pk "$mp" 2>/dev/null | awk 'NR==2 {print $4}')"
    if [ -z "$avail_kb" ]; then bad "cannot read the free space of $mp"
    elif [ "$avail_kb" -lt $((min_free_gb * 1048576)) ]; then
      bad "only $(gb $((avail_kb * 1024))) GB free; the images and data need at least $min_free_gb GB" "Free space or add storage first. (Lower the bar only if you mean it: PREFLIGHT_MIN_FREE_GB=<gb>.)"
    else ok "$(gb $((avail_kb * 1024))) GB free (at least $min_free_gb GB needed)"; fi
  fi

  # 1. nothing wasted underneath (only for real block devices; tmpfs, NFS and the like have nothing underneath)
  case "$src" in /dev/*) ;; *) note "not a local disk ($fst): storage layers not checked"; continue ;; esac
  inv="$(lsblk -s -nbrpo NAME,SIZE,TYPE "$src" 2>/dev/null)"
  if [ -z "$inv" ]; then note "lsblk cannot describe $src: storage layers not checked"; continue; fi
  devsize="$(printf '%s\n' "$inv" | awk 'NR==1 {print $2}')"
  # 1a. the filesystem fills its volume
  case "$fst" in ext2|ext3|ext4|xfs)
    fssize_kb="$(df -Pk "$mp" 2>/dev/null | awk 'NR==2 {print $2}')"
    if [ -n "$fssize_kb" ] && [ -n "$devsize" ]; then
      fssize=$((fssize_kb * 1024)); gap=$((devsize - fssize))
      # an ext4 filesystem always loses a few percent to its own structures, so only a bigger gap than that counts
      if [ "$gap" -gt "$limit" ] && [ $((fssize * 100)) -lt $((devsize * 93)) ]; then
        fix="sudo resize2fs $src"; [ "$fst" = xfs ] && fix="sudo xfs_growfs $mp"
        bad "the filesystem is $(gb "$fssize") GB but its volume is $(gb "$devsize") GB: $(gb "$gap") GB is not used" "Grow it:  $fix"
      else ok "the filesystem fills its volume"; fi
    fi ;;
  esac
  # 1b/1c. walk down the layers: LVM volume group space, then the unpartitioned end of the disk
  printf '%s\n' "$inv" | awk 'NR>1' | while read -r name size type; do
    case "$type" in part|disk|crypt|dm|md*|raid*) ;; *) continue ;; esac
    tree="$(lsblk -nbrpo NAME,SIZE,TYPE "$name" 2>/dev/null)"
    lv_sum="$(printf '%s\n' "$tree" | awk 'NR>1 && $3=="lvm" {s+=$2} END {print s+0}')"
    part_sum="$(printf '%s\n' "$tree" | awk 'NR>1 && $3=="part" {s+=$2} END {print s+0}')"
    # the volume group lives in a partition (or on a whole disk with no partitions); a disk that is cut into partitions is judged below
    if [ "$lv_sum" -gt 0 ] && { [ "$type" != disk ] || [ "$part_sum" = 0 ]; }; then
      un=$((size - lv_sum))
      if [ "$un" -gt "$limit" ]; then
        lv="$src"; case "$src" in /dev/mapper/*|/dev/*/*) ;; *) lv="/dev/<vg>/<lv>" ;; esac
        echo "BAD|$(gb "$un") GB of the LVM volume group on $name is not assigned to any volume (the disk is bigger than the volume on it)|Use all of it:  sudo lvextend -r -l +100%FREE $lv"
      else echo "OK|no unassigned space in the LVM volume group on $name"; fi
    fi
    if [ "$type" = disk ] && [ "$part_sum" -gt 0 ]; then
      un=$((size - part_sum))
      if [ "$un" -gt "$limit" ]; then
        last="$(printf '%s\n' "$tree" | awk 'NR>1 && $3=="part" {n=$1} END {print n}')"; num="${last##*[!0-9]}"
        echo "BAD|$(gb "$un") GB at the end of the disk $name is not in any partition|Grow its last partition ($last), then the layers above it:  sudo growpart $name ${num:-N}   (package: cloud-guest-utils)"
      else echo "OK|every GB of the disk $name is in a partition"; fi
    fi
  done > "${TMPDIR:-/tmp}/.hs-preflight.$$"
  while IFS='|' read -r kind msg fix; do
    if [ "$kind" = OK ]; then ok "$msg"; else bad "$msg" "$fix"; fi
  done < "${TMPDIR:-/tmp}/.hs-preflight.$$"; rm -f "${TMPDIR:-/tmp}/.hs-preflight.$$"
done

# 4. every fstab drive is mounted
echo; echo "Drives in $fstab"
n=0
if [ -r "$fstab" ]; then
  while read -r spec mp fst opts rest; do
    case "$spec" in ""|\#*) continue ;; esac
    case "$mp" in /*) ;; *) continue ;; esac            # swap and "none"
    case ",$opts," in *,noauto,*) continue ;; esac
    n=$((n+1))
    case ",$opts," in *,x-systemd.automount,*) ok "$mp mounts itself when first used (automount)"; continue ;; esac
    if findmnt -n --mountpoint "$mp" >/dev/null 2>&1; then ok "$mp is mounted"
    elif printf ',%s,' "$opts" | grep -q ',nofail,'; then note "$mp is in fstab but not mounted (marked nofail: the system boots without it)"
    else bad "$mp is in $fstab but NOT mounted" "A drive is missing or failed. Check the cable and power, then: sudo mount $mp   (see: lsblk -f, dmesg | tail -30)"; fi
  done < "$fstab"
  [ "$n" -gt 0 ] || ok "no extra drives to mount"
else note "$fstab not readable: drives not checked"; fi

# the host name, when the settings say what it should be
if [ -n "$HOST_HOSTNAME" ]; then
  echo; echo "Host name"
  now="$(hostname 2>/dev/null)"
  if [ "$now" = "$HOST_HOSTNAME" ]; then ok "this machine is called $now, as HOST_HOSTNAME says"
  else bad "this machine is called \"$now\" but HOST_HOSTNAME says \"$HOST_HOSTNAME\"" "Rename it (sudo hostnamectl set-hostname $HOST_HOSTNAME) or correct HOST_HOSTNAME (scripts/config.sh show). This check never renames anything."; fi
fi

# 5. the data folders
echo; echo "Data folders"
for p in "$HOME/homeserver" "$HOME/homelab"; do
  if [ -d "$p" ] && [ -w "$p" ]; then ok "$p exists and is writable"
  elif [ -e "$p" ]; then bad "$p exists but is not a writable folder" "ls -ld $p"
  elif [ -w "$HOME" ]; then ok "$p will be created (home folder is writable)"
  else bad "cannot create $p: your home folder is not writable"; fi
done

echo
if [ "$fails" = 0 ]; then echo "Storage is fully available."; exit 0; fi
echo "$fails problem(s) above. Fix them first, so every service starts with all the space it should have; then run this again." >&2
exit 1
