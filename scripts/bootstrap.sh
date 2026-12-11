#!/usr/bin/env bash
# Sets up everything the services need, then starts them. Run it ON THE SERVER, as your normal user, from a clone of this repo:
#   scripts/bootstrap.sh                 folders, owners, configs, units, Jellyfin settings, passwords, then start and check
#   scripts/bootstrap.sh --no-start      everything except pulling images and starting
#   scripts/bootstrap.sh --no-secrets    leave the password files to you (see setup-secrets.sh)
#   scripts/bootstrap.sh --address IP    the address you use to reach this server (default: its first address)
#   scripts/bootstrap.sh --skip-storage-check   go on even though scripts/preflight.sh found a storage problem (not recommended)
# The first thing it does is run scripts/preflight.sh: all of the disk must be usable, every drive in /etc/fstab mounted, enough free space.
# Safe to run again: it never overwrites passwords or your own Jellyfin settings. Takes about 5 to 15 minutes, mostly image downloads.
set -euo pipefail
start=1; secrets=1; address=""; storage_check=1
while [ $# -gt 0 ]; do
  case "$1" in
    --no-start) start=0 ;; --no-secrets) secrets=0 ;; --address) address="$2"; shift ;; --skip-storage-check) storage_check=0 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
[ "$(id -u)" != 0 ] || { echo "Run as your normal user, not root." >&2; exit 1; }
cd "$(dirname "$0")/.."
# the settings (scripts/config.sh show); a mistake in a settings file stops here, before anything is changed
. lib/config.sh && hs_config_load host storage backup || exit 1
say() { printf '\n== %s\n' "$*"; }
command -v podman >/dev/null || { echo "Podman is not installed. Do the 'base packages' step first (README, step 2)." >&2; exit 1; }
# A test run with another HOME must not touch the real systemd or start anything.
real=$(getent passwd "$(id -un)" | cut -d: -f6); live=1; [ "$HOME" = "$real" ] || { live=0; start=0; echo "(test mode: HOME is not your real home; systemd is left alone)"; }
# Everything the services need must be there BEFORE anything is installed: half a disk or a missing drive shows up later as a full disk.
if [ "$live" = 0 ]; then echo "(test mode: the storage check is skipped)"
elif [ "$storage_check" = 0 ]; then echo "WARNING: storage check skipped (--skip-storage-check). If a disk is only partly used or a drive is missing, services can run out of space later."
else
  say "0/6 Storage"
  scripts/preflight.sh || { echo "Storage is not fully available, so nothing was changed. Fix what is listed above and run this again (or, if you are sure, add --skip-storage-check)." >&2; exit 1; }
fi
[ "$live" = 0 ] || [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" = yes ] || echo "NOTE: services will not start at boot until you run: sudo loginctl enable-linger $(id -un)"
address="${address:-$HOST_ADDRESS}"
if [ -z "$address" ]; then
  # the first private LAN address: not Podman's or Docker's bridge (10.88-89, 172.17) and not Tailscale's (100.64-127)
  for a in $( (hostname -I 2>/dev/null || true) ); do
    case "$a" in 192.168.*|10.*|172.1[6-9].*|172.2?.*|172.3[01].*) case "$a" in 10.88.*|10.89.*|172.17.*) continue ;; esac; address="$a"; break ;; esac
  done
  [ -n "$address" ] || address="$( (hostname -I 2>/dev/null || true) | awk '{print $1}')"; address="${address:-127.0.0.1}"
fi
echo "Using $address as this server's address (Nextcloud and Jellyfin are set up with it). Wrong? Ctrl-C and run again with --address <the right one>."

say "1/6 Folders"
H="$HOME/homeserver"; L="$HOME/homelab/monitoring"
mkdir -p "$H"/{data/photos,data/nextcloud,media/{movies,tv,music,homevideos},shared,appdata/{immich,nextcloud,grafana}} \
         "$L"/{prometheus,grafana-provisioning/{datasources,dashboards,plugins,alerting}}
# plus every other folder a unit mounts (not the config FILES, which are copied below)
for d in $(grep -h '^Volume=%h/' quadlet/*.container | sed 's/^Volume=%h\///; s/:.*//' | grep -vE '\.(yml|yaml|alloy)$' | sort -u); do mkdir -p "$HOME/$d"; done
echo "  done"

say "2/6 Owners (Prometheus, Grafana and Loki write as their own users inside their containers)"
podman unshare chown -R 65534:65534 "$L/prometheus/data"
podman unshare chown -R 472:0 "$L/grafana"
podman unshare chown -R 10001:10001 "$L/loki"
echo "  done"

say "3/6 Configs and dashboards"
install -m 644 monitoring/prometheus.yml "$L/prometheus/prometheus.yml"
install -m 644 monitoring/loki-config.yml monitoring/alloy.alloy "$L/"
P="$L/grafana-provisioning"
install -m 644 monitoring/grafana/provisioning/datasources/datasources.yml "$P/datasources/"
install -m 644 monitoring/grafana/provisioning/dashboards/dashboards.yml monitoring/grafana/dashboards/performance.json monitoring/grafana/dashboards/logs.json "$P/dashboards/"
echo "  done"

say "4/6 Service files"
U="$HOME/.config/containers/systemd"; mkdir -p "$U"
# copy only the files whose content differs, so running this again does not touch unchanged units: a newer file time makes drift.sh say
# "started before its unit file changed: restart it" for every container. Never touches the *.d drop-in folders.
for f in quadlet/*; do [ -f "$f" ] || continue; cmp -s "$f" "$U/${f##*/}" 2>/dev/null || cp "$f" "$U/"; done
D="$U/jellyfin.container.d"
if [ ! -e "$D/10-local.conf" ]; then
  mkdir -p "$D"; cp host/quadlet-overrides.example/jellyfin.container.d/10-local.conf "$D/"; sed -i "s/SERVER_IP/$address/g" "$D/10-local.conf"
  echo "  Jellyfin will announce itself as http://$address:8096"
fi
if [ ! -e "$D/20-gpu.conf" ] && [ -e /dev/dri/renderD128 ]; then
  if command -v lspci >/dev/null && lspci 2>/dev/null | grep -iE 'vga|3d|display' | grep -qi nvidia; then echo "  NVIDIA GPU found: needs extra steps, see docs/HARDWARE_ACCELERATION.md (not set up)"
  else cp host/quadlet-overrides.example/jellyfin.container.d/20-gpu-intel-or-amd.conf.example "$D/20-gpu.conf"; echo "  GPU found (/dev/dri/renderD128): hardware transcoding is allowed for Jellyfin"; fi
fi
if [ -e /dev/dri/renderD128 ] && ! id -nG | tr ' ' '\n' | grep -qx render; then
  echo "  NOTE: you are not in the 'render' group, so Jellyfin cannot use the GPU yet. Run:  sudo usermod -aG render,video $(id -un)   then reboot (once, at the end)."
fi
# the weekly auto-update schedule (Sunday 04:00 instead of daily); the timer itself is switched on when the services start, below
T="$HOME/.config/systemd/user/podman-auto-update.timer.d"; mkdir -p "$T"; cp systemd-user/podman-auto-update.timer.d/schedule.conf "$T/"
echo "  done"

say "5/6 Passwords"
if [ "$secrets" = 1 ]; then scripts/setup-secrets.sh --address "$address"; else echo "  skipped (--no-secrets)"; fi

say "6/6 Check"
miss=0
for d in $(grep -h '^Volume=%h/' quadlet/*.container | sed 's/^Volume=%h\///; s/:.*//' | sort -u); do [ -e "$HOME/$d" ] || { echo "  MISSING: ~/$d"; miss=1; }; done
for f in $(grep -h '^EnvironmentFile=%h/' quadlet/*.container | sed 's/^EnvironmentFile=%h\///' | sort -u); do [ -s "$HOME/$f" ] || { echo "  MISSING password file: ~/$f"; miss=1; }; done
[ "$miss" = 0 ] && echo "  every folder, config and password file the services need is in place" || { echo "  fix the lines above, then run this again" >&2; exit 1; }
[ "$live" = 1 ] && systemctl --user daemon-reload

if [ "$start" = 1 ]; then
  say "Downloading images (about 7 GB the first time) and starting"
  imgs=$(grep -h '^Image=' "$U"/*.container | sed 's/^Image=//' | sort -u); n=$(echo "$imgs" | wc -l); i=0
  for img in $imgs; do i=$((i+1)); echo "  [$i/$n] downloading ${img%%@*}"; podman pull -q "$img" >/dev/null || { echo "  FAILED to download $img: check your internet connection and run this script again." >&2; exit 1; }; done
  systemctl --user start jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy
  systemctl --user enable --now podman-auto-update.timer && echo "  Jellyfin will update itself weekly (Sunday 04:00); the others stay on their pinned versions" || echo "  NOTE: could not switch on the weekly update timer: systemctl --user enable --now podman-auto-update.timer"
  echo "  started. Waiting for them to become healthy (up to 5 minutes)..."
  for _ in $(seq 1 30); do [ "$(podman ps --format '{{.Status}}' | grep -c '(healthy)')" -ge 11 ] && break; sleep 10; done
  scripts/check.sh || true
else
  echo; echo "Next: systemctl --user daemon-reload && systemctl --user start jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy && systemctl --user enable --now podman-auto-update.timer"
  echo "Then: scripts/check.sh"
fi
