#!/usr/bin/env bash
# Push quadlet/ and the auto-update timer drop-in to the server. Dry run by default.
#   export HOMESERVER=<user>@<server-ip>
#   scripts/deploy.sh            show what would change
#   scripts/deploy.sh --apply    back up, copy, pre-pull images, reload, restart the changed units once
# Uses your SSH key (ssh-copy-id first). Never puts a password on a command line.
# If the secret files (database and admin passwords) are missing on the server, --apply creates them first: you are asked for
# each one, or press Enter to have a strong password generated and shown once (scripts/setup-secrets.sh).
# Machine-specific settings go in ~/.config/containers/systemd/<unit>.container.d/*.conf on the
# server (see host/quadlet-overrides.example). Those folders are never touched or deleted here.
set -euo pipefail
. "$(dirname "$0")/../lib/config.sh" && hs_config_load host || exit 1   # the settings: scripts/config.sh show
HOST="$HOMESERVER"
[ -n "$HOST" ] || { echo "$0: set HOMESERVER=<user>@<server-ip>, for example: export HOMESERVER=me@192.168.1.50 (or HOMESERVER=... in ~/.config/homeserver/host.conf)" >&2; exit 1; }
cd "$(dirname "$0")/.."
DEST_Q='.config/containers/systemd'
DEST_T='.config/systemd/user/podman-auto-update.timer.d'
RSYNC_Q=(--checksum --delete --exclude='*.d/' --exclude='*.d')

# The units to deploy: everything in quadlet/ plus the optional ones you switched on in optional/enabled (a local file, not committed:
# one name per line, each with an optional/<name>.container). Nothing optional is ever deployed unless you list it.
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
cp -a quadlet/. "$stage/"
if [ -f optional/enabled ]; then
  while read -r n _; do
    case "$n" in ''|'#'*) continue ;; esac
    [ -f "optional/$n.container" ] || { echo "optional/enabled lists '$n' but optional/$n.container does not exist" >&2; exit 1; }
    cp "optional/$n.container" "$stage/"; echo "(optional service switched on: $n)"
  done < optional/enabled
fi

echo "== changes (rsync dry run) =="
changes=$(rsync -ain "${RSYNC_Q[@]}" "$stage/" "$HOST:$DEST_Q/" | grep -v -e '^\.' -e 'created directory' -e '^cd+++' || true)
[ -n "$changes" ] && echo "$changes" || echo "(quadlet: no changes)"
rsync -ain --checksum systemd-user/podman-auto-update.timer.d/ "$HOST:$DEST_T/" | grep -v '^\.' || echo "(timer: no changes)"

[ "${1:-}" = "--apply" ] || { echo; echo "Dry run only. Re-run with --apply."; exit 0; }

# Every env file the units reference must exist on the server before they restart.
need=$(grep -h '^EnvironmentFile=' "$stage"/*.container | sed 's/^EnvironmentFile=%h\///' | sort -u)
missing=$(ssh "$HOST" 'cd ~; for f in '"$(echo $need)"'; do [ -s "$f" ] || echo "$f"; done')
if [ -n "$missing" ]; then
  echo "These secret files do not exist on the server yet:"; echo "$missing" | sed 's/^/  ~\//'
  # Create them ON the server (the passwords are typed or generated there and never travel in a command line).
  # With a person at the keyboard you are asked for each one, or press Enter to have a strong password generated and shown once.
  # Without one (an agent, CI) they are generated and NOT printed; the script says where to read them.
  rdir=$(ssh "$HOST" 'mktemp -d')
  scp -q scripts/setup-secrets.sh env/*.example "$HOST:$rdir/"
  if [ -t 0 ] && [ -t 1 ]; then
    ssh -t "$HOST" "bash $rdir/setup-secrets.sh --templates $rdir"
  else
    ssh "$HOST" "bash $rdir/setup-secrets.sh --generate --templates $rdir"
  fi
  ssh "$HOST" "rm -rf $rdir"
  missing=$(ssh "$HOST" 'cd ~; for f in '"$(echo $need)"'; do [ -s "$f" ] || echo "$f"; done')
  [ -z "$missing" ] || { echo "Still missing after setup:"; echo "$missing"; exit 1; }
fi

# Keep a copy of what is there now. To roll back: rsync -a --delete --exclude="*.d" it back, then daemon-reload and restart the units (docs/RUNBOOK.md).
backup=".config/containers/systemd.bak-$(date +%Y%m%d-%H%M%S)"
ssh "$HOST" "cp -a $DEST_Q $backup && echo 'backup: ~/$backup'"
# Keep the newest 5 rollback copies; each deploy makes one and they would otherwise pile up.
ssh "$HOST" 'ls -dt ~/.config/containers/systemd.bak-* 2>/dev/null | tail -n +6 | xargs -r rm -rf'


changed=$(rsync -ai "${RSYNC_Q[@]}" "$stage/" "$HOST:$DEST_Q/" | awk '/^[<>c]f/ {print $2}')
ssh "$HOST" "mkdir -p $DEST_T"
rsync -a --checksum systemd-user/podman-auto-update.timer.d/ "$HOST:$DEST_T/"
ssh "$HOST" 'systemctl --user daemon-reload'

units=""
for f in $changed; do [[ $f == *.container ]] && units="$units ${f%.container}.service"; done
[ -n "$units" ] || { echo "No container units changed. Nothing to restart."; exit 0; }

# Create the host folders a changed unit mounts. A missing one makes Podman refuse to start the container
# ("statfs ...: no such file or directory"), which is how the browser desktop first failed to start.
for f in $changed; do
  [[ $f == *.container ]] || continue
  for d in $(sed -n 's/^Volume=%h\/\([^:]*\).*/\1/p' "$stage/$f"); do ssh "$HOST" "mkdir -p \"\$HOME/$d\""; done
done

# Pull the images first, so a registry outage cannot stop a service from coming back.
for f in $changed; do
  [[ $f == *.container ]] || continue
  img=$(grep -h '^Image=' "$stage/$f" | head -1 | sed 's/^Image=//')
  echo "pre-pull: $img"; ssh "$HOST" "podman image exists '$img' || podman pull -q '$img' >/dev/null"
done

# One command: systemd stops and starts each unit and its dependencies once, in order.
echo "restart:$units"
start=$(date +%s); ssh "$HOST" "systemctl --user restart$units"; echo "restart took $(( $(date +%s) - start ))s"
echo "== container health =="; ssh "$HOST" "podman ps --format '{{.Names}}\t{{.Status}}'"
