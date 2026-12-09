#!/usr/bin/env bash
# Shared pretend-world for the backup tests: a "mounted drive", a password file, fake restic and podman. Sourced after lib.sh.
bk_world() {
  M="$SB/mnt"; mkdir -p "$M/restic" "$SB/prom" "$SB/state" "$SB/dumps" "$SB/host" "$HOME/homeserver/data" "$HOME/homeserver/media" "$HOME/homeserver/shared"
  touch "$M/restic/config" "$M/.homeserver-backup"; echo "test-restic-password" > "$SB/pw"; chmod 600 "$SB/pw"
  date +%s > "$SB/host/STAMP"
  export BACKUP_MOUNT="$M" BACKUP_PROM_DIR="$SB/prom" BACKUP_STATE="$SB/state" BACKUP_DUMPS="$SB/dumps" BACKUP_DATA_ROOT="$HOME/homeserver" \
         BACKUP_HOST_DIR="$SB/host" RESTIC_PASSWORD_FILE="$SB/pw" BACKUP_GUARD_INTERVAL=1
  local real_sleep; real_sleep="$(PATH="$ORIG_PATH" command -v sleep)"; export REAL_SLEEP="$real_sleep"
  stub sleep 'exec "$REAL_SLEEP" 0.02'
  stub mountpoint '[ -e "$SB/notmounted" ] && exit 1; exit 0'
  stub systemctl 'case "$*" in *ActiveState*) echo inactive ;; esac; exit 0'
  stub pgrep '[ -n "$PGREP_ALWAYS" ] && exit 0; if [ -e "$SB/pgrep_once" ]; then rm -f "$SB/pgrep_once"; exit 0; fi; exit 1'
  stub pkill 'exit 0'
  stub podman 'case "$1" in
    exec) case "$*" in
      *pg_dumpall*) [ -n "$ROLES_FAIL" ] && exit 1; echo "-- PostgreSQL database cluster dump complete" ;;
      *pg_dump*)    [ -n "$DUMP_FAIL" ] && exit 1; if [ -n "$DUMP_INCOMPLETE" ]; then echo "-- cut off"; else echo "-- PostgreSQL database dump complete"; fi ;;
      *psql*) cat > /dev/null ;;
    esac ;;
    unshare) shift; exec "$@" ;;
  esac; exit 0'
  stub restic 'echo "env RESTIC_REPOSITORY=$RESTIC_REPOSITORY RESTIC_PASSWORD_FILE=$RESTIC_PASSWORD_FILE" >> "$CALLS"
    case "$1" in
      backup) if [ -n "$RESTIC_HEAT" ]; then echo 95 > "$BACKUP_TEMP_FILE"; "$REAL_SLEEP" 0.5; echo 70 > "$BACKUP_TEMP_FILE"; "$REAL_SLEEP" 0.5; fi; exit "${RESTIC_BACKUP_RC:-0}" ;;
      forget) exit "${RESTIC_FORGET_RC:-0}" ;;
      snapshots) echo "[{},{},{}]" ;;
    esac; exit 0'
}
