#!/usr/bin/env bash
# Nightly backup to the USB drive with restic. Run by homeserver-backup.timer; safe to run by hand.
#   1. refuse to run unless the backup drive is really mounted (so a missing drive can never fill the SSD)
#   2. dump both databases (never copy a live Postgres folder) and check the dumps
#   3. restic backup of the whole server (see the list below), under `podman unshare` so files owned by containers are readable
#   4. keep 7 daily, 4 weekly, 12 monthly snapshots
#   5. write backup.prom for Prometheus (last success, status, size, free space)
# A restic warning about unreadable files counts as a FAILED backup (status 2), not a success.
set -uo pipefail
MOUNT="${BACKUP_MOUNT:-/mnt/backup}"
export RESTIC_REPOSITORY="$MOUNT/restic"
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$HOME/homeserver/appdata/backup/restic-password}"
PROM_DIR="${BACKUP_PROM_DIR:-$HOME/homelab/monitoring/textfile}"
STATE="${BACKUP_STATE:-$HOME/homelab/backup}"
DUMPS="${BACKUP_DUMPS:-$HOME/backup-dumps}"
HS="${BACKUP_DATA_ROOT:-$HOME/homeserver}"
mkdir -p "$STATE" "$DUMPS"
start=$(date +%s)
last_ok=$(cat "$STATE/last_success" 2>/dev/null || echo 0)
log() { echo "$(date -Is) $*"; }

metrics() { # metrics STATUS   (0 ok, 1 failed, 2 finished with warnings)
  [ -d "$PROM_DIR" ] || return 0
  local now mounted=0 f="$PROM_DIR/backup.prom"; now=$(date +%s)
  mountpoint -q "$MOUNT" && mounted=1
  {
    echo "# HELP homeserver_backup_last_run_status 0 = ok, 1 = failed, 2 = finished but with warnings (counts as failed)"
    echo "# TYPE homeserver_backup_last_run_status gauge"
    echo "homeserver_backup_last_run_status $1"
    echo "# TYPE homeserver_backup_last_run_timestamp_seconds gauge"
    echo "homeserver_backup_last_run_timestamp_seconds $now"
    echo "# TYPE homeserver_backup_last_success_timestamp_seconds gauge"
    echo "homeserver_backup_last_success_timestamp_seconds $last_ok"
    echo "# TYPE homeserver_backup_duration_seconds gauge"
    echo "homeserver_backup_duration_seconds $((now - start))"
    echo "# TYPE homeserver_backup_drive_mounted gauge"
    echo "homeserver_backup_drive_mounted $mounted"
    if [ "$mounted" = 1 ]; then
      echo "# TYPE homeserver_backup_drive_free_bytes gauge"
      echo "homeserver_backup_drive_free_bytes $(df -B1 --output=avail "$MOUNT" | tail -1 | tr -d ' ')"
      if [ -f "$RESTIC_REPOSITORY/config" ]; then
        echo "# TYPE homeserver_backup_repo_bytes gauge"
        echo "homeserver_backup_repo_bytes $(du -sb "$RESTIC_REPOSITORY" 2>/dev/null | cut -f1)"
        local n; n=$(restic snapshots --json 2>/dev/null | python3 -c 'import sys,json;print(len(json.load(sys.stdin)))' 2>/dev/null)
        [ -n "$n" ] && { echo "# TYPE homeserver_backup_snapshots gauge"; echo "homeserver_backup_snapshots $n"; }
      fi
    fi
  } > "$f.tmp" 2>/dev/null && mv -f "$f.tmp" "$f" && chmod 644 "$f"
}
fail() { log "FAILED: $*"; metrics 1; exit 1; }

mountpoint -q "$MOUNT" && [ -f "$MOUNT/.homeserver-backup" ] || fail "the backup drive is not mounted at $MOUNT (or it is the wrong drive)"
[ -r "$RESTIC_PASSWORD_FILE" ] || fail "cannot read the restic password file $RESTIC_PASSWORD_FILE"
[ -f "$RESTIC_REPOSITORY/config" ] || fail "no restic repository at $RESTIC_REPOSITORY (run scripts/setup-backup.sh)"

dump() { # dump CONTAINER NAME
  local c="$1" n="$2" out="$DUMPS/$2.sql.gz" rc
  podman exec "$c" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' | gzip > "$out.tmp"
  rc=("${PIPESTATUS[@]}")
  if [ "${rc[0]}" != 0 ] || [ "${rc[1]}" != 0 ]; then rm -f "$out.tmp"; fail "dumping the $n database failed"; fi
  if ! gzip -t "$out.tmp" 2>/dev/null || ! gzip -dc "$out.tmp" | tail -c 400 | grep -q 'dump complete'; then rm -f "$out.tmp"; fail "the $n dump is incomplete"; fi
  mv -f "$out.tmp" "$out"; log "dumped $n ($(du -h "$out" | cut -f1))"
}
dump_roles() { # dump_roles CONTAINER NAME: database users and their password hashes. A normal dump leaves them out, and Nextcloud's
               # tables belong to a role it created itself (oc_admin), so a rebuilt database server cannot load the dump without them.
  local c="$1" n="$2" out="$DUMPS/$2-roles.sql.gz" rc
  podman exec "$c" sh -c 'pg_dumpall -U "$POSTGRES_USER" --globals-only' | gzip > "$out.tmp"
  rc=("${PIPESTATUS[@]}")
  if [ "${rc[0]}" != 0 ] || [ "${rc[1]}" != 0 ] || ! gzip -t "$out.tmp" 2>/dev/null || ! gzip -dc "$out.tmp" | tail -c 400 | grep -q 'dump complete'; then
    rm -f "$out.tmp"; fail "dumping the $n database roles failed"; fi
  mv -f "$out.tmp" "$out"
}
dump immich-database immich;          dump_roles immich-database immich
dump nextcloud-database nextcloud;    dump_roles nextcloud-database nextcloud

# Everything needed to rebuild the whole server, not just the irreplaceable files:
#   ~/homeserver  data, appdata (env files, Nextcloud app), media (movies, TV, music, home videos), shared, jellyfin
#   ~/homelab     monitoring configs, Grafana, Prometheus and Loki history, these backup scripts
#   ~/backup-dumps, ~/backup-host   the database dumps above, and the nightly root snapshot of /etc and friends (host-snapshot.sh)
#   unit files and SSH keys that are not in git (machine-specific drop-ins, authorized_keys)
# Left out on purpose: the live Postgres folders (the dumps replace them), caches that rebuild themselves, container images (pinned by digest, pulled again).
HOST_DIR="${BACKUP_HOST_DIR:-$HOME/backup-host}"
if [ -r "$HOST_DIR/STAMP" ]; then
  hage=$(( $(date +%s) - $(cat "$HOST_DIR/STAMP") ))
  [ "$hage" -gt 129600 ] && log "WARNING: the host snapshot of /etc is $((hage/3600)) hours old (is homeserver-host-snapshot.timer running?)" && hostwarn=1
else log "WARNING: no host snapshot of /etc yet (run scripts/setup-backup.sh again, or: sudo systemctl start homeserver-host-snapshot)"; hostwarn=1; fi
paths=(); for p in "$HS" "$HOME/homelab" "$DUMPS" "$HOST_DIR" "$HOME/.config/containers" "$HOME/.config/systemd/user" "$HOME/.ssh"; do
  [ -e "$p" ] && paths+=("$p") || log "skipping $p (not there)"
done
log "backing up: ${paths[*]}"
podman unshare restic backup --tag nightly --host homeserver \
  --exclude "$HS/appdata/*/postgres" --exclude "$HS/appdata/immich/model-cache" \
  --exclude "$HS/jellyfin/cache" --exclude "$HS/jellyfin/**/transcodes" --exclude "$HOME/.config/containers/auth.json" \
  "${paths[@]}"
rc=$?
status=0; [ "${hostwarn:-0}" = 1 ] && status=2
if [ "$rc" = 3 ]; then status=2; log "WARNING: restic could not read some files"
elif [ "$rc" != 0 ]; then fail "restic backup exited with $rc"; fi

if ! restic forget --tag nightly --group-by host,tags --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --prune; then log "WARNING: pruning old snapshots failed"; [ "$status" = 0 ] && status=2; fi
[ "$status" = 0 ] && { last_ok=$(date +%s); echo "$last_ok" > "$STATE/last_success"; }
metrics "$status"; log "done, status $status, $(( $(date +%s) - start )) s"
exit "$status"
