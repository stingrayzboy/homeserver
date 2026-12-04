#!/usr/bin/env bash
# Look inside the backup and get things back. Never overwrites live data on its own.
#   restore.sh list                                  snapshots in the backup
#   restore.sh ls   <snapshot|latest> [path]         what a snapshot holds
#   restore.sh get  <snapshot|latest> <folder> [path-in-backup ...]
#                                                    restore into a NEW or EMPTY folder (then copy back what you need)
#   restore.sh db   <immich|nextcloud> [snapshot]    fetch a database dump into ~/restore-<time>/ and print what to run
#   restore.sh db   <immich|nextcloud> [snapshot] --load
#                                                    REPLACE the live database with that dump (asks you to type a confirmation)
set -euo pipefail
MOUNT="${BACKUP_MOUNT:-/mnt/backup}"
export RESTIC_REPOSITORY="$MOUNT/restic"
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$HOME/homeserver/appdata/backup/restic-password}"
DUMPS="${BACKUP_DUMPS:-$HOME/backup-dumps}"
HS="${BACKUP_DATA_ROOT:-$HOME/homeserver}"
mountpoint -q "$MOUNT" && [ -f "$MOUNT/.homeserver-backup" ] || { echo "The backup drive is not mounted at $MOUNT." >&2; exit 1; }
cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  list) restic snapshots ;;
  ls)   [ $# -ge 1 ] || { sed -n 2,12p "$0"; exit 2; }; snap="$1"; shift; podman unshare restic ls -l "$snap" "$@" ;;
  get)
    [ $# -ge 2 ] || { sed -n 2,12p "$0"; exit 2; }
    snap="$1"; dest="$2"; shift 2
    case "$(realpath -m "$dest")/" in "$(realpath -m "$HS")"/*|"$MOUNT"/*) echo "Choose a scratch folder outside $HS and $MOUNT, then copy files back yourself." >&2; exit 1 ;; esac
    if [ -e "$dest" ] && [ -n "$(ls -A "$dest" 2>/dev/null)" ]; then echo "$dest is not empty; use a new or empty folder." >&2; exit 1; fi
    mkdir -p "$dest"; inc=(); for p in "$@"; do inc+=(--include "$p"); done
    podman unshare restic restore "$snap" --target "$dest" "${inc[@]}"
    echo "Restored into $dest (full original paths are kept under it). Copy back only what you need, e.g.:"
    echo "  podman unshare cp -a $dest$HS/data/<path> $HS/data/<path>   (podman unshare keeps the original owner)" ;;
  db)
    name="${1:-}"; [ $# -gt 0 ] && shift; snap=latest; load=0
    for a in "$@"; do if [ "$a" = --load ]; then load=1; else snap="$a"; fi; done
    case "$name" in immich) ctr=immich-database; svc=immich-server ;; nextcloud) ctr=nextcloud-database; svc=nextcloud ;; *) sed -n 2,12p "$0"; exit 2 ;; esac
    out="$HOME/restore-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$out"
    podman unshare restic restore "$snap" --target "$out" --include "$DUMPS/$name.sql.gz" >/dev/null
    dump="$out$DUMPS/$name.sql.gz"; [ -s "$dump" ] || { echo "No $name dump in snapshot $snap." >&2; exit 1; }
    gzip -t "$dump" && gzip -dc "$dump" | tail -c 400 | grep -q 'dump complete' || { echo "That dump is damaged or incomplete." >&2; exit 1; }
    echo "Dump restored and checked: $dump"
    if [ "$load" = 0 ]; then
      echo "Nothing was changed. To REPLACE the live $name database with it:  $0 db $name $snap --load"; exit 0
    fi
    echo "This STOPS $svc, DELETES the live $name database and loads the dump above. Everything written since that snapshot is lost."
    read -r -p "Type  REPLACE $name  to go on: " ans; [ "$ans" = "REPLACE $name" ] || { echo "Cancelled."; exit 1; }
    systemctl --user stop "$svc.service"
    podman exec "$ctr" sh -c 'psql -U "$POSTGRES_USER" -d postgres -q -c "DROP DATABASE \"$POSTGRES_DB\" WITH (FORCE)" -c "CREATE DATABASE \"$POSTGRES_DB\" OWNER \"$POSTGRES_USER\""'
    gzip -dc "$dump" | podman exec -i "$ctr" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 >/dev/null'
    systemctl --user start "$svc.service"
    echo "Loaded. $svc is starting: check 'podman ps' in a minute." ;;
  *) sed -n 2,12p "$0"; exit 2 ;;
esac
