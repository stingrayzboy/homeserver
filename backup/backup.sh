#!/usr/bin/env bash
# Nightly backup to the USB drive with restic. Run by homeserver-backup.timer; safe to run by hand.
#   1. refuse to run unless the backup drive is really mounted (so a missing drive can never fill the SSD)
#   2. dump both databases (never copy a live Postgres folder) and check the dumps
#   3. restic backup of the whole server (see the list below), under `podman unshare` so files owned by containers are readable
#   4. keep RETAIN_DAILY daily, RETAIN_WEEKLY weekly and RETAIN_MONTHLY monthly snapshots (default 7, 4, 12; scripts/config.sh show)
#   5. write backup.prom for Prometheus (last success, status, size, free space)
# A restic warning about unreadable files counts as a FAILED backup (status 2), not a success.
set -uo pipefail
. "$(dirname "$0")/../lib/config.sh" && hs_config_load storage backup || exit 1   # the settings: see scripts/config.sh show
MOUNT="$BACKUP_MOUNT"
export RESTIC_REPOSITORY="$MOUNT/restic"
export RESTIC_PASSWORD_FILE
PROM_DIR="$BACKUP_PROM_DIR"
STATE="$BACKUP_STATE"
DUMPS="$BACKUP_DUMPS"
HS="$BACKUP_DATA_ROOT"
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

# ---- gentleness: the first backup is the heaviest thing this small server does -----------------------------------------------
# Never start while the system is being upgraded (the first real run froze the machine at the same moment unattended-upgrades was
# replacing systemd and util-linux; the cause was not proven, so the two simply never run together now).
upgrading() { # true while apt or dpkg is working. NOT "unattended-upgr": a helper with that name runs on every Ubuntu machine all the time.
  local u st
  for u in apt-daily.service apt-daily-upgrade.service; do
    st=$(systemctl show -p ActiveState --value "$u" 2>/dev/null); [ "$st" = activating ] || [ "$st" = active ] && return 0
  done
  pgrep -x apt-get >/dev/null || pgrep -x apt >/dev/null || pgrep -x dpkg >/dev/null || pgrep -f '/unattended-upgrade( |$)' >/dev/null
}
wait_for_upgrades() {
  local waited=0
  while upgrading; do
    [ "$waited" -ge 3600 ] && fail "an upgrade has been running for an hour; not starting the backup on top of it"
    [ "$waited" = 0 ] && log "a package upgrade is running: waiting for it to finish before backing up"
    sleep 30; waited=$((waited+30))
  done
}
# The hottest CPU core in whole degrees (BACKUP_TEMP_FILE overrides the sensor, for tests).
max_temp() {
  if [ -n "${BACKUP_TEMP_FILE:-}" ]; then cat "$BACKUP_TEMP_FILE" 2>/dev/null; return; fi
  local f best=0 v
  for f in /sys/class/hwmon/hwmon*/temp*_input; do
    [ "$(cat "$(dirname "$f")/name" 2>/dev/null)" = coretemp ] || continue
    v=$(cat "$f" 2>/dev/null) || continue; v=$((v/1000)); [ "$v" -gt "$best" ] && best=$v
  done
  [ "$best" -gt 0 ] && echo "$best"
}
# Pauses restic (SIGSTOP) when the CPU gets too hot and resumes it (SIGCONT) when it has cooled. A paused backup holds no extra load and loses nothing.
heat_guard() {
  local hi="$BACKUP_PAUSE_AT" lo="$BACKUP_RESUME_AT" every="$BACKUP_GUARD_INTERVAL" paused=0 t
  while sleep "$every"; do
    t=$(max_temp); [ -n "$t" ] || continue
    if [ "$paused" = 0 ] && [ "$t" -ge "$hi" ]; then pkill -STOP -x restic; paused=1; log "CPU at ${t}C: pausing the backup until it is below ${lo}C"
    elif [ "$paused" = 1 ] && [ "$t" -le "$lo" ]; then pkill -CONT -x restic; paused=0; log "CPU cooled to ${t}C: resuming the backup"; fi
  done
}

mountpoint -q "$MOUNT" && [ -f "$MOUNT/.homeserver-backup" ] || fail "the backup drive is not mounted at $MOUNT (or it is the wrong drive)"
[ -r "$RESTIC_PASSWORD_FILE" ] || fail "cannot read the restic password file $RESTIC_PASSWORD_FILE"
[ -f "$RESTIC_REPOSITORY/config" ] || fail "no restic repository at $RESTIC_REPOSITORY (run scripts/setup-backup.sh)"

wait_for_upgrades
# A crashed earlier run leaves its lock behind; `unlock` removes only locks whose process is gone.
restic unlock >/dev/null 2>&1 || true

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
heat_guard & guard=$!
trap 'kill "$guard" 2>/dev/null; pkill -CONT -x restic 2>/dev/null' EXIT
podman unshare restic backup --read-concurrency 1 --tag nightly --host homeserver \
  --exclude "$HS/appdata/*/postgres" --exclude "$HS/appdata/immich/model-cache" \
  --exclude "$HS/jellyfin/cache" --exclude "$HS/jellyfin/**/transcodes" --exclude "$HOME/.config/containers/auth.json" \
  "${paths[@]}"
rc=$?
kill "$guard" 2>/dev/null; pkill -CONT -x restic 2>/dev/null
status=0; [ "${hostwarn:-0}" = 1 ] && status=2
if [ "$rc" = 3 ]; then status=2; log "WARNING: restic could not read some files"
elif [ "$rc" != 0 ]; then fail "restic backup exited with $rc"; fi

if ! restic forget --tag nightly --group-by host,tags --keep-daily "$RETAIN_DAILY" --keep-weekly "$RETAIN_WEEKLY" --keep-monthly "$RETAIN_MONTHLY" --prune; then log "WARNING: pruning old snapshots failed"; [ "$status" = 0 ] && status=2; fi
[ "$status" = 0 ] && { last_ok=$(date +%s); echo "$last_ok" > "$STATE/last_success"; }
metrics "$status"; log "done, status $status, $(( $(date +%s) - start )) s"
exit "$status"
