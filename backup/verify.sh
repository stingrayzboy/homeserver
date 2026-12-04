#!/usr/bin/env bash
# Weekly proof that the backup can actually be restored. Run by homeserver-backup-verify.timer; safe to run by hand.
#   1. restic check, reading a random 10% of the stored data, or ALL of it on the first Sunday of the month (VERIFY_SUBSET to change)
#   2. the latest database dumps restore and are complete
#   3. a random sample of files (VERIFY_SAMPLE, default 20) is restored and compared byte for byte with the live copy
#      (files that changed since the snapshot are skipped, not counted as wrong)
# Writes backup_verify.prom. Nothing live is touched: restores go to a scratch folder that is deleted afterwards.
set -uo pipefail
MOUNT="${BACKUP_MOUNT:-/mnt/backup}"
export RESTIC_REPOSITORY="$MOUNT/restic"
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$HOME/homeserver/appdata/backup/restic-password}"
PROM_DIR="${BACKUP_PROM_DIR:-$HOME/homelab/monitoring/textfile}"
STATE="${BACKUP_STATE:-$HOME/homelab/backup}"
DUMPS="${BACKUP_DUMPS:-$HOME/backup-dumps}"
HS="${BACKUP_DATA_ROOT:-$HOME/homeserver}"
SAMPLE="${VERIFY_SAMPLE:-20}"
# a random tenth of the stored data each week; everything on the first Sunday of the month (the timer is on Sundays)
if [ "$(date +%-d)" -le 7 ]; then SUBSET="${VERIFY_SUBSET:-100%}"; else SUBSET="${VERIFY_SUBSET:-10%}"; fi
mkdir -p "$STATE"; log() { echo "$(date -Is) $*"; }
checked=0; mism=0; dumps_ok=0; status=1

metrics() {
  [ -d "$PROM_DIR" ] || return 0
  local f="$PROM_DIR/backup_verify.prom"
  { echo "# HELP homeserver_backup_verify_status 0 = the backup restored and matched, 1 = a problem"
    echo "# TYPE homeserver_backup_verify_status gauge";            echo "homeserver_backup_verify_status $status"
    echo "# TYPE homeserver_backup_verify_timestamp_seconds gauge";  echo "homeserver_backup_verify_timestamp_seconds $(date +%s)"
    echo "# TYPE homeserver_backup_verify_files_compared gauge";     echo "homeserver_backup_verify_files_compared $checked"
    echo "# TYPE homeserver_backup_verify_files_different gauge";    echo "homeserver_backup_verify_files_different $mism"
    echo "# TYPE homeserver_backup_verify_dumps_ok gauge";           echo "homeserver_backup_verify_dumps_ok $dumps_ok"
  } > "$f.tmp" && mv -f "$f.tmp" "$f" && chmod 644 "$f"
}
fail() { log "VERIFY FAILED: $*"; status=1; metrics; exit 1; }

mountpoint -q "$MOUNT" && [ -f "$MOUNT/.homeserver-backup" ] || fail "the backup drive is not mounted"
tmp=$(mktemp -d "$STATE/verify.XXXXXX"); trap 'podman unshare rm -rf "$tmp"' EXIT

log "restic check (reading $SUBSET of the data)"
restic check --read-data-subset="$SUBSET" || fail "restic check found a problem"

log "restoring the database dumps from the latest snapshot"
podman unshare restic restore latest --target "$tmp/dumps" --include "$DUMPS" >/dev/null || fail "could not restore the dumps"
n=0
for d in "$tmp/dumps$DUMPS"/*.sql.gz; do
  [ -e "$d" ] || fail "no dumps in the snapshot"
  gzip -t "$d" && gzip -dc "$d" | tail -c 400 | grep -q 'dump complete' || fail "$(basename "$d") is damaged or incomplete"
  n=$((n+1))
done
dumps_ok=$n; log "$n dump(s) restored and complete"

log "restoring and comparing up to $SAMPLE random files"
res=$(podman unshare python3 - "$tmp/files" "$SAMPLE" "$HS/data" "$HS/media" "$HS/shared" <<'PY'
import json, os, random, re, subprocess, sys, datetime
def ts(t): return datetime.datetime.fromisoformat(re.sub(r"(\.\d{6})\d*", r"\1", t).replace("Z", "+00:00")).timestamp()
target, sample, roots = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
roots = [r for r in roots if os.path.isdir(r)]
out = subprocess.run(["restic", "ls", "--json", "--recursive", "latest"] + roots, capture_output=True, text=True)
if out.returncode: print("ERR restic ls failed"); sys.exit()
snap_time, files = None, []
for line in out.stdout.splitlines():
    try: o = json.loads(line)
    except ValueError: continue
    if o.get("struct_type") == "snapshot": snap_time = ts(o["time"])
    elif o.get("type") == "file" and 0 < o.get("size", 0) <= 50_000_000: files.append(o)
if not files: print("OK 0 0"); sys.exit()
pick = random.sample(files, min(sample, len(files)))
args = ["restic", "restore", "latest", "--target", target]
for f in pick: args += ["--include", f["path"]]
if subprocess.run(args, capture_output=True).returncode: print("ERR restore failed"); sys.exit()
compared = diff = 0
for f in pick:
    live, back = f["path"], target + f["path"]
    try: st = os.stat(live)
    except OSError: continue                       # deleted since: not a backup problem
    if st.st_size != f["size"] or st.st_mtime > snap_time: continue   # changed since the snapshot
    compared += 1
    if subprocess.run(["cmp", "-s", live, back]).returncode: diff += 1; print("DIFF", live, file=sys.stderr)
print("OK", compared, diff)
PY
)
case "$res" in
  OK*) set -- $res; checked=$2; mism=$3 ;;
  *) fail "sample restore: $res" ;;
esac
log "compared $checked file(s); $mism different"
[ "$mism" = 0 ] || fail "$mism restored file(s) differ from the live copy"
status=0; metrics; log "verify OK"
