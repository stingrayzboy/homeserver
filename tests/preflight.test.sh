#!/usr/bin/env bash
# scripts/preflight.sh: "is ALL the storage available?" The disk layout is pretend: lsblk, findmnt and df are stand-ins that print what
# a test describes (a healthy machine, half the LVM unused, an unpartitioned disk tail, a missing drive...). The script itself is real.
. "$(dirname "$0")/lib.sh"
P="$REPO/scripts/preflight.sh"
GiB=1073741824

# A healthy machine: /dev/sda = 1 GiB EFI + 2 GiB /boot + 100 GiB LVM partition holding one 100 GiB volume mounted on /, ext4 filling it.
world() {
  W="$SB/w"; mkdir -p "$W"
  echo "/ /dev/mapper/vg-root ext4 rw,relatime" > "$W/root_line"
  echo "/dev/mapper/vg-root $((100*1048576)) $((20*1048576)) $((80*1048576)) 20% /" > "$W/df__"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sda3 $((100*GiB)) part" "/dev/sda $((103*GiB)) disk" > "$W/inv"
  printf '%s\n' "/dev/sda3 $((100*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$W/tree.sda3"
  printf '%s\n' "/dev/sda $((103*GiB)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((2*GiB)) part" "/dev/sda3 $((100*GiB)) part" \
                "/dev/mapper/vg-root $((100*GiB)) lvm" > "$W/tree.sda"
  printf '%s\n' "/" "/boot" > "$W/mounted"
  printf '%s\n' "# <file system> <mount point> <type> <options> <dump> <pass>" \
    "/dev/disk/by-id/dm-uuid-LVM-x / ext4 defaults 0 1" "/dev/disk/by-uuid/aaaa /boot ext4 defaults 0 1" "/swap.img none swap sw 0 0" > "$SB/fstab"
  export PREFLIGHT_FSTAB="$SB/fstab"
  # findmnt: "-no TARGET,SOURCE,FSTYPE,OPTIONS --target X" -> a line (a per-path file wins over the root line); "-no TARGET --target X" -> its mount point;
  #          "-n --mountpoint M" -> success when M is in the mounted list.
  stub findmnt 'case "$*" in
      "-no TARGET,SOURCE,FSTYPE,OPTIONS --target "*) t="${@: -1}"; f="$SB/w/line.$(echo "$t" | tr / _)"; if [ -e "$f" ]; then cat "$f"; else cat "$SB/w/root_line"; fi ;;
      "-no TARGET --target "*) t="${@: -1}"; f="$SB/w/line.$(echo "$t" | tr / _)"; if [ -e "$f" ]; then cut -d" " -f1 "$f"; else cut -d" " -f1 "$SB/w/root_line"; fi ;;
      "-n --mountpoint "*) grep -qxF -- "${@: -1}" "$SB/w/mounted" ;;
      *) exit 1 ;;
    esac'
  # df -Pk MOUNTPOINT: header + the line prepared for that mount point
  stub df 'mp="${@: -1}"; echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; cat "$SB/w/df_$(echo "$mp" | tr / _)" 2>/dev/null || exit 1'
  # lsblk -s ... DEV -> the inverse listing; lsblk ... DEV -> the tree prepared for that device (file named after the device)
  stub lsblk 'last="${@: -1}"; case "$*" in *" -s "*|"-s "*) cat "$SB/w/inv" ;; *) cat "$SB/w/tree.${last##*/}" 2>/dev/null || exit 1 ;; esac'
}
# the LVM partition is EXTRA bytes bigger than the volume on it (and the disk with it), all three listings consistent
pv_bigger_by() {
  local x="$1"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sda3 $((100*GiB+x)) part" "/dev/sda $((103*GiB+x)) disk" > "$SB/w/inv"
  printf '%s\n' "/dev/sda3 $((100*GiB+x)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda3"
  printf '%s\n' "/dev/sda $((103*GiB+x)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((2*GiB)) part" "/dev/sda3 $((100*GiB+x)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda"
}
pf() { run bash "$P" "$@"; }
no_changes() { assert_not_called '^(sudo|lvextend|vgextend|growpart|resize2fs|xfs_growfs|mount|umount|parted|fdisk|mkfs)'; }

test_a_fully_available_machine_passes() {
  require_linux || return 0; world; pf; assert_rc 0; assert_out "Storage is fully available"
  assert_out "writable"; assert_out "80.0 GB free"; assert_out "the filesystem fills its volume"; assert_out "no unassigned space in the LVM volume group on /dev/sda3"
  assert_out "every GB of the disk /dev/sda is in a partition"; assert_out "/boot is mounted"; assert_not_out "✘"
}
test_it_only_reads_never_changes_anything() { require_linux || return 0; world; pf; no_changes; assert_called '^lsblk'; assert_called '^findmnt'; }

# ---- unused space underneath (the Ubuntu installer default leaves half the disk out of the volume) ----
test_unassigned_lvm_space_is_a_failure_with_the_exact_fix() {
  require_linux || return 0; world
  printf '%s\n' "/dev/sda3 $((200*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda3"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sda3 $((200*GiB)) part" "/dev/sda $((203*GiB)) disk" > "$SB/w/inv"
  printf '%s\n' "/dev/sda $((203*GiB)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((2*GiB)) part" "/dev/sda3 $((200*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda"
  pf; assert_rc 1; assert_out "100.0 GB of the LVM volume group on /dev/sda3 is not assigned to any volume"
  assert_out "sudo lvextend -r -l +100%FREE /dev/mapper/vg-root"; assert_err "1 problem(s)"; assert_not_out "Storage is fully available"; no_changes
}
test_a_small_amount_of_unassigned_space_is_tolerated() {
  require_linux || return 0; world
  pv_bigger_by $((500*1048576)); pf; assert_rc 0; assert_out "no unassigned space"
}
test_the_tolerance_can_be_set() {
  require_linux || return 0; world
  pv_bigger_by $((500*1048576)); PREFLIGHT_MAX_UNUSED_MB=100 pf; assert_rc 1; assert_out "0.5 GB of the LVM volume group on /dev/sda3 is not assigned to any volume"
}
test_space_after_the_last_partition_is_a_failure_with_the_exact_fix() {
  require_linux || return 0; world
  printf '%s\n' "/dev/sda $((153*GiB)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((2*GiB)) part" "/dev/sda3 $((100*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sda3 $((100*GiB)) part" "/dev/sda $((153*GiB)) disk" > "$SB/w/inv"
  pf; assert_rc 1; assert_out "50.0 GB at the end of the disk /dev/sda is not in any partition"; assert_out "sudo growpart /dev/sda 3"; no_changes
}
test_both_problems_are_reported_together() {
  require_linux || return 0; world
  printf '%s\n' "/dev/sda3 $((200*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda3"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sda3 $((200*GiB)) part" "/dev/sda $((253*GiB)) disk" > "$SB/w/inv"
  printf '%s\n' "/dev/sda $((253*GiB)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((2*GiB)) part" "/dev/sda3 $((200*GiB)) part" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sda"
  pf; assert_rc 1; assert_out "not assigned to any volume"; assert_out "not in any partition"; assert_err "2 problem(s)"
}
test_a_whole_disk_volume_group_is_judged_too() {
  require_linux || return 0; world
  echo "/ /dev/mapper/vg-root ext4 rw" > "$SB/w/root_line"
  printf '%s\n' "/dev/mapper/vg-root $((100*GiB)) lvm" "/dev/sdb $((300*GiB)) disk" > "$SB/w/inv"
  printf '%s\n' "/dev/sdb $((300*GiB)) disk" "/dev/mapper/vg-root $((100*GiB)) lvm" > "$SB/w/tree.sdb"
  pf; assert_rc 1; assert_out "200.0 GB of the LVM volume group on /dev/sdb is not assigned to any volume"
}
test_a_plain_partition_without_lvm_is_checked_as_well() {
  require_linux || return 0; world
  echo "/ /dev/sda2 ext4 rw" > "$SB/w/root_line"; echo "/dev/sda2 $((100*1048576)) $((20*1048576)) $((80*1048576)) 20% /" > "$SB/w/df__"
  printf '%s\n' "/dev/sda2 $((100*GiB)) part" "/dev/sda $((160*GiB)) disk" > "$SB/w/inv"
  printf '%s\n' "/dev/sda $((160*GiB)) disk" "/dev/sda1 $((1*GiB)) part" "/dev/sda2 $((100*GiB)) part" > "$SB/w/tree.sda"
  pf; assert_rc 1; assert_out "59.0 GB at the end of the disk /dev/sda is not in any partition"; assert_not_out "LVM volume group"
}
test_a_filesystem_smaller_than_its_volume_says_how_to_grow_it() {
  require_linux || return 0; world
  echo "/dev/mapper/vg-root $((60*1048576)) $((20*1048576)) $((40*1048576)) 33% /" > "$SB/w/df__"
  pf; assert_rc 1; assert_out "the filesystem is 60.0 GB but its volume is 100.0 GB: 40.0 GB is not used"; assert_out "sudo resize2fs /dev/mapper/vg-root"
  echo "/ /dev/mapper/vg-root xfs rw" > "$SB/w/root_line"; pf; assert_out "sudo xfs_growfs /"; assert_not_out "resize2fs"
}
test_the_few_percent_a_filesystem_keeps_for_itself_is_not_a_problem() {
  require_linux || return 0; world
  echo "/dev/mapper/vg-root $((96*1048576)) $((10*1048576)) $((80*1048576)) 11% /" > "$SB/w/df__"; pf; assert_rc 0; assert_out "the filesystem fills its volume"
}

# ---- the other mandatory checks ----
test_a_read_only_filesystem_is_a_failure() {
  require_linux || return 0; world; echo "/ /dev/mapper/vg-root ext4 ro,relatime,errors=remount-ro" > "$SB/w/root_line"
  pf; assert_rc 1; assert_out "/ is mounted READ-ONLY"; assert_out "dmesg"
}
test_errors_remount_ro_alone_is_not_read_only() {
  require_linux || return 0; world; echo "/ /dev/mapper/vg-root ext4 rw,relatime,errors=remount-ro,rootflags=ro" > "$SB/w/root_line"
  pf; assert_rc 0; assert_not_out "READ-ONLY"
}
test_too_little_free_space_is_a_failure() {
  require_linux || return 0; world; echo "/dev/mapper/vg-root $((100*1048576)) $((90*1048576)) $((10*1048576)) 90% /" > "$SB/w/df__"
  pf; assert_rc 1; assert_out "only 10.0 GB free; the images and data need at least 20 GB"
  PREFLIGHT_MIN_FREE_GB=5 pf; assert_rc 0; assert_out "10.0 GB free (at least 5 GB needed)"
}
test_a_drive_in_fstab_that_is_not_mounted_is_a_failure() {
  require_linux || return 0; world; echo "UUID=bbbb /mnt/media ext4 defaults 0 2" >> "$SB/fstab"
  pf; assert_rc 1; assert_out "/mnt/media is in $SB/fstab but NOT mounted"; assert_out "sudo mount /mnt/media"
  echo /mnt/media >> "$SB/w/mounted"; pf; assert_rc 0; assert_out "/mnt/media is mounted"
}
test_a_nofail_drive_is_only_a_note() {
  require_linux || return 0; world; echo "UUID=bbbb /mnt/usb ext4 defaults,nofail 0 2" >> "$SB/fstab"
  pf; assert_rc 0; assert_out "/mnt/usb is in fstab but not mounted (marked nofail"
}
test_noauto_swap_comments_and_automount_entries_are_not_flagged() {
  require_linux || return 0; world
  printf '%s\n' "UUID=cccc /mnt/cold ext4 defaults,noauto 0 0" "#UUID=dddd /mnt/old ext4 defaults 0 2" "" "server:/share /mnt/nas nfs defaults,x-systemd.automount 0 0" >> "$SB/fstab"
  pf; assert_rc 0; assert_not_out "/mnt/cold"; assert_not_out "/mnt/old"; assert_out "/mnt/nas mounts itself when first used"
}
test_an_unreadable_fstab_is_a_note_not_a_failure() {
  require_linux || return 0; world; PREFLIGHT_FSTAB="$SB/nope" pf; assert_rc 0; assert_out "not readable: drives not checked"
}
test_a_link_to_a_missing_drive_is_a_failure() {
  require_linux || return 0; world; mkdir -p "$HOME"; ln -s /mnt/missing-drive/homeserver "$HOME/homeserver"
  pf; assert_rc 1; assert_out "$HOME/homeserver is a link to somewhere that does not exist"
}
test_a_data_folder_on_another_drive_is_checked_as_well() {
  require_linux || return 0; world; mkdir -p "$SB/bigdrive"; ln -s "$SB/bigdrive" "$HOME/homeserver"
  echo "$SB/bigdrive /dev/mapper/vg-root ext4 ro" > "$SB/w/line.$(echo "$SB/bigdrive" | tr / _)"
  echo "/dev/mapper/vg-root $((100*1048576)) $((20*1048576)) $((80*1048576)) 20% $SB/bigdrive" > "$SB/w/df_$(echo "$SB/bigdrive" | tr / _)"
  pf; assert_rc 1; assert_out "$SB/bigdrive is mounted READ-ONLY"; assert_out "$SB/bigdrive  (/dev/mapper/vg-root"
}
test_a_remote_or_virtual_filesystem_skips_the_layer_checks() {
  require_linux || return 0; world; echo "/ server:/export nfs4 rw,relatime" > "$SB/w/root_line"
  pf; assert_rc 0; assert_out "not a local disk (nfs4): storage layers not checked"; assert_not_called '^lsblk'
}
test_a_disk_lsblk_cannot_describe_is_a_note() {
  require_linux || return 0; world; : > "$SB/w/inv"; pf; assert_rc 0; assert_out "lsblk cannot describe /dev/mapper/vg-root: storage layers not checked"
}
test_a_btrfs_subvolume_source_is_cleaned_up() {
  require_linux || return 0; world; echo "/ /dev/mapper/vg-root[/@] btrfs rw" > "$SB/w/root_line"; pf; assert_rc 0; assert_out "(/dev/mapper/vg-root, btrfs)"
}
test_an_unwritable_data_folder_is_a_failure() {
  require_linux || return 0; [ "$(id -u)" != 0 ] || { skip "root can write anywhere"; return 0; }
  world; mkdir -p "$HOME/homeserver" "$HOME/homelab"; chmod 555 "$HOME/homeserver"
  pf; chmod 755 "$HOME/homeserver"; assert_rc 1; assert_out "$HOME/homeserver exists but is not a writable folder"
}
test_missing_data_folders_are_fine_when_home_is_writable() {
  require_linux || return 0; world; pf; assert_rc 0; assert_out "$HOME/homeserver will be created"; assert_out "$HOME/homelab will be created"
}

test_help_prints_usage_only_and_unknown_options_are_refused() {
  require_linux || return 0; world; pf --help; assert_rc 0; assert_out "Storage preflight"; assert_out "PREFLIGHT_MIN_FREE_GB"
  assert_not_out "set -u" "help printed code"; assert_not_called '^lsblk'
  pf --bogus; assert_rc 2; assert_err "unknown option"
}

# a settings file for this (pretend) machine: usercfg GROUP LINE...
usercfg() { local g="$1"; shift; mkdir -p "$HOME/.config/homeserver"; printf '%s\n' "$@" > "$HOME/.config/homeserver/$g.conf"; }

# ---- settings ----
test_the_free_space_bar_comes_from_the_settings() {
  require_linux || return 0; world; echo "/dev/mapper/vg-root $((100*1048576)) $((90*1048576)) $((10*1048576)) 90% /" > "$SB/w/df__"
  pf; assert_rc 1; usercfg storage 'PREFLIGHT_MIN_FREE_GB=5'; pf; assert_rc 0; assert_out "10.0 GB free (at least 5 GB needed)"
}
test_an_environment_variable_beats_the_settings_file_for_the_bar() {
  require_linux || return 0; world; echo "/dev/mapper/vg-root $((100*1048576)) $((90*1048576)) $((10*1048576)) 90% /" > "$SB/w/df__"; usercfg storage 'PREFLIGHT_MIN_FREE_GB=5'
  PREFLIGHT_MIN_FREE_GB=50 pf; assert_rc 1; assert_out "at least 50 GB"
}
test_a_host_name_in_the_settings_is_checked_and_never_changed() {
  require_linux || return 0; world; stub hostname 'echo homeserver'; stub hostnamectl 'exit 0'
  pf; assert_rc 0; assert_not_out "Host name"
  usercfg host 'HOST_HOSTNAME=homeserver'; pf; assert_rc 0; assert_out "this machine is called homeserver, as HOST_HOSTNAME says"
  usercfg host 'HOST_HOSTNAME=other'; pf; assert_rc 1; assert_out 'this machine is called "homeserver" but HOST_HOSTNAME says "other"'; assert_out "hostnamectl set-hostname other"; assert_not_called '^hostnamectl'
}
test_a_mistake_in_the_settings_stops_the_check_with_the_line() {
  require_linux || return 0; world; usercfg storage 'PREFLIGHT_FSTAB=relative'; pf; assert_rc 1; assert_err "storage.conf:1: PREFLIGHT_FSTAB=relative must be an absolute path"; assert_not_out "Storage preflight"
}

run_tests "$@"
