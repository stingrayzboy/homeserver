#!/usr/bin/env bash
# Push quadlet/ and the auto-update timer drop-in to the server. Dry run by default.
#   scripts/deploy.sh            show what would change
#   scripts/deploy.sh --apply    copy, reload systemd, restart only the units that changed
# Uses your SSH key (ssh-copy-id first). Never puts a password on a command line.
set -euo pipefail
HOST="${HOMESERVER:?set HOMESERVER=<user>@<server-ip>, for example: export HOMESERVER=me@192.168.1.50}"
cd "$(dirname "$0")/.."
DEST_Q='.config/containers/systemd'
DEST_T='.config/systemd/user/podman-auto-update.timer.d'

echo "== changes (rsync dry run) =="
rsync -ain --delete --checksum quadlet/ "$HOST:$DEST_Q/" | grep -v '^\.' || echo "(quadlet: no changes)"
rsync -ain --checksum systemd-user/podman-auto-update.timer.d/ "$HOST:$DEST_T/" | grep -v '^\.' || echo "(timer: no changes)"

[ "${1:-}" = "--apply" ] || { echo; echo "Dry run only. Re-run with --apply."; exit 0; }

# Every env file the units reference must exist on the server before they restart.
need=$(grep -h '^EnvironmentFile=' quadlet/*.container | sed 's/^EnvironmentFile=%h\///' | sort -u)
missing=$(ssh "$HOST" 'cd ~; for f in '"$(echo $need)"'; do [ -s "$f" ] || echo "$f"; done')
[ -z "$missing" ] || { echo "Missing env files on the server (create them from env/*.example):"; echo "$missing"; exit 1; }

changed=$(rsync -ai --delete --checksum quadlet/ "$HOST:$DEST_Q/" | awk '/^[<>c]f/ {print $2}')
ssh "$HOST" "mkdir -p $DEST_T"
rsync -a --checksum systemd-user/podman-auto-update.timer.d/ "$HOST:$DEST_T/"
ssh "$HOST" 'systemctl --user daemon-reload'
for f in $changed; do
  unit="${f%.container}.service"; [[ $f == *.container ]] || continue
  echo "restart $unit"; ssh "$HOST" "systemctl --user restart $unit"
done
ssh "$HOST" 'systemctl --user enable --now podman-auto-update.timer; systemctl --user list-timers podman-auto-update.timer --no-legend'
echo "== container health =="; ssh "$HOST" "podman ps --format '{{.Names}}\t{{.Status}}'"
