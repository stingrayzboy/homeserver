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
. lib/config.sh && hs_config_load host storage backup services network monitoring || exit 1
. lib/render.sh
. lib/modules.sh
hs_services_validate quadlet || exit 1      # a service name that does not exist: stop before anything is changed
hs_services_require || exit 1               # and at least one must be chosen
hs_optional_validate . || exit 1
scripts/render-units.sh validate || exit 1   # a setting that cannot be met (for example Tailscale with no Tailscale address): stop now, before anything is changed
opt_units=$(hs_optional_units . | tr '\n' ' ')   # SERVICES_OPTIONAL and the older optional/enabled file
# What is wanted: the services you enabled and what they need (their database and cache), and the modules they belong to. Everything below installs
# only that. With the default settings that is every module, which is exactly what this script always did.
want_units=$(hs_services_closure quadlet "$SERVICES_ENABLED")
active_mods=$(hs_mod_active quadlet "$SERVICES_ENABLED" | tr '\n' ' ')
has() { printf '%s\n' "$want_units" | grep -qx "$1"; }                       # is this tracked unit wanted?
hasmod() { case " $active_mods " in *" $1 "*) return 0 ;; esac; return 1; }  # is this module wanted?
unit_file() { if [ -f "quadlet/$1.container" ]; then echo "quadlet/$1.container"; else echo "optional/$1.container"; fi; }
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
mkdir -p "$H/shared"
for m in $active_mods; do hs_mod_read "$m"; for f in $MOD_FOLDERS; do mkdir -p "$H/$f"; done; for f in $MOD_HOMELAB; do mkdir -p "$HOME/homelab/$f"; done; done
hasmod monitoring && mkdir -p "$L"/{prometheus,grafana-provisioning/{datasources,dashboards,plugins,alerting}}
# plus every other folder a wanted unit mounts (not the config FILES, which are copied below)
for d in $(for u in $want_units $opt_units; do grep -h '^Volume=%h/' "$(unit_file "$u")"; done | sed 's/^Volume=%h\///; s/:.*//' | grep -vE '\.(yml|yaml|alloy)$' | sort -u); do mkdir -p "$HOME/$d"; done
echo "  done"

say "2/6 Owners (Prometheus, Grafana and Loki write as their own users inside their containers)"
has prometheus && podman unshare chown -R 65534:65534 "$L/prometheus/data"
has grafana && podman unshare chown -R 472:0 "$L/grafana"
has loki && podman unshare chown -R 10001:10001 "$L/loki"
echo "  done"

say "3/6 Configs and dashboards"
# the two files that hold a setting (the scrape interval, Loki's retention) are filled in from your settings; only a changed file is written
if has prometheus; then scripts/render-units.sh install monitoring/prometheus.yml "$L/prometheus/prometheus.yml" || exit 1; fi
if has loki; then scripts/render-units.sh install monitoring/loki-config.yml "$L/loki-config.yml" || exit 1; fi
if has alloy; then install -m 644 monitoring/alloy.alloy "$L/"; fi
if has grafana; then
  P="$L/grafana-provisioning"
  install -m 644 monitoring/grafana/provisioning/datasources/datasources.yml "$P/datasources/"
  install -m 644 monitoring/grafana/provisioning/dashboards/dashboards.yml monitoring/grafana/dashboards/performance.json monitoring/grafana/dashboards/logs.json "$P/dashboards/"
fi
echo "  done"

say "4/6 Service files"
U="$HOME/.config/containers/systemd"; mkdir -p "$U"
# copy only the files whose content differs, so running this again does not touch unchanged units: a newer file time makes drift.sh say
# "started before its unit file changed: restart it" for every container. Never touches the *.d drop-in folders.
for f in $(for u in $want_units; do echo "quadlet/$u.container"; done) $(for n in $(hs_unit_networks quadlet $want_units); do echo "quadlet/$n"; done); do [ -f "$f" ] || continue; cmp -s "$f" "$U/${f##*/}" 2>/dev/null || cp "$f" "$U/"; done
for n in $opt_units; do cmp -s "optional/$n.container" "$U/$n.container" 2>/dev/null || cp "optional/$n.container" "$U/"; echo "  optional service installed: $n"; done
# the drop-ins that carry your settings (limits, which units update themselves): none with the default settings; see scripts/config.sh show
D="$U/jellyfin.container.d"
if ! has jellyfin; then :   # no Jellyfin chosen: nothing of it is set up
elif [ ! -e "$D/10-local.conf" ]; then
  mkdir -p "$D"; cp host/quadlet-overrides.example/jellyfin.container.d/10-local.conf "$D/"; sed -i "s/SERVER_IP:8096/$address:$PORT_JELLYFIN/g; s/SERVER_IP/$address/g" "$D/10-local.conf"
  echo "  Jellyfin will announce itself as http://$address:$PORT_JELLYFIN"
else
  # the file is yours and is never rewritten, except for the port when PORT_JELLYFIN changed: only that number, only on that line
  cur=$(sed -n 's/^Environment=JELLYFIN_PublishedServerUrl=http:\/\/[^:]*:\([0-9]*\).*/\1/p' "$D/10-local.conf" | head -1)
  if [ -n "$cur" ] && [ "$cur" != "$PORT_JELLYFIN" ]; then
    sed -i -E "s#^(Environment=JELLYFIN_PublishedServerUrl=http://[^:]+):[0-9]+#\1:$PORT_JELLYFIN#" "$D/10-local.conf"
    echo "  Jellyfin now announces port $PORT_JELLYFIN (was $cur) in $D/10-local.conf"
  fi
fi
# HOST_GPU: auto = use the GPU if there is one (never NVIDIA: it needs extra steps), none = add nothing, intel or amd = add it when the device exists
gpu="$HOST_GPU"
if ! has jellyfin; then :
elif [ "$gpu" = none ]; then
  echo "  HOST_GPU=none: no GPU settings are added for Jellyfin"
else
  if [ ! -e "$D/20-gpu.conf" ] && [ -e /dev/dri/renderD128 ]; then
    if [ "$gpu" = auto ] && command -v lspci >/dev/null && lspci 2>/dev/null | grep -iE 'vga|3d|display' | grep -qi nvidia; then echo "  NVIDIA GPU found: needs extra steps, see docs/HARDWARE_ACCELERATION.md (not set up)"
    else cp host/quadlet-overrides.example/jellyfin.container.d/20-gpu-intel-or-amd.conf.example "$D/20-gpu.conf"; echo "  GPU found (/dev/dri/renderD128): hardware transcoding is allowed for Jellyfin"; fi
  elif [ "$gpu" != auto ] && [ ! -e /dev/dri/renderD128 ]; then
    echo "  HOST_GPU=$gpu, but there is no /dev/dri/renderD128 on this machine: no GPU settings were added"
  fi
  if [ -e /dev/dri/renderD128 ] && ! id -nG | tr ' ' '\n' | grep -qx render; then
    echo "  NOTE: you are not in the 'render' group, so Jellyfin cannot use the GPU yet. Run:  sudo usermod -aG render,video $(id -un)   then reboot (once, at the end)."
  fi
fi
# the weekly auto-update schedule (Sunday 04:00 instead of daily); the timer itself is switched on when the services start, below
T="$HOME/.config/systemd/user/podman-auto-update.timer.d"; mkdir -p "$T"; cp systemd-user/podman-auto-update.timer.d/schedule.conf "$T/"
# now the drop-ins that carry your settings (limits, ports, who may reach a port, update units, Prometheus retention, timer schedules): none with the defaults
scripts/render-units.sh apply --units quadlet --dest "$U" || exit 1
echo "  done"

say "5/6 Passwords"
need=""; hasmod photos && need="$need,immich"; hasmod files && need="$need,nextcloud"; hasmod monitoring && need="$need,grafana"; need="${need#,}"
if [ "$secrets" != 1 ]; then echo "  skipped (--no-secrets)"
elif [ -z "$need" ]; then echo "  none of the modules you chose needs a password file"
else scripts/setup-secrets.sh --address "$address" --only "$need"; fi

say "6/6 Check"
miss=0
for d in $(for u in $want_units $opt_units; do grep -h '^Volume=%h/' "$(unit_file "$u")"; done | sed 's/^Volume=%h\///; s/:.*//' | sort -u); do [ -e "$HOME/$d" ] || { echo "  MISSING: ~/$d"; miss=1; }; done
for f in $(for u in $want_units $opt_units; do grep -h '^EnvironmentFile=%h/' "$(unit_file "$u")"; done | sed 's/^EnvironmentFile=%h\///' | sort -u); do [ -s "$HOME/$f" ] || { echo "  MISSING password file: ~/$f"; miss=1; }; done
[ "$miss" = 0 ] && echo "  every folder, config and password file the services need is in place" || { echo "  fix the lines above, then run this again" >&2; exit 1; }
[ "$live" = 1 ] && systemctl --user daemon-reload
# record what is installed, as receipts: removing a module later touches only what its receipt names (scripts/module.sh status shows them)
# (not in test mode: it asks systemd what is running)
# shellcheck disable=SC2086
if [ "$live" = 1 ]; then scripts/module.sh adopt --refresh --source installer --units quadlet --installed "$U" $active_mods >/dev/null 2>&1 || echo "  (could not record the receipts: scripts/module.sh adopt does it later)"; fi

if [ "$start" = 1 ]; then
  say "Downloading images (about 7 GB the first time) and starting"
  imgs=$(for u in $want_units $opt_units; do sed -n 's/^Image=//p' "$U/$u.container"; done | sort -u); n=$(echo "$imgs" | wc -l | tr -d ' '); i=0
  for img in $imgs; do i=$((i+1)); echo "  [$i/$n] downloading ${img%%@*}"; podman pull -q "$img" >/dev/null || { echo "  FAILED to download $img: check your internet connection and run this script again." >&2; exit 1; }; done
  # shellcheck disable=SC2086
  systemctl --user start $SERVICES_ENABLED $opt_units
  if [ -n "$UPDATE_UNITS" ]; then upd="$UPDATE_UNITS will update itself weekly (Sunday 04:00); the others stay on their pinned versions"; else upd="no service is set to update itself (UPDATE_UNITS)"; fi
  systemctl --user enable --now podman-auto-update.timer && echo "  $upd" || echo "  NOTE: could not switch on the weekly update timer: systemctl --user enable --now podman-auto-update.timer"
  echo "  started. Waiting for them to become healthy (up to 5 minutes)..."
  set -- $(hs_services_expected quadlet); want_healthy="$2"
  for _ in $(seq 1 30); do [ "$(podman ps --format '{{.Status}}' | grep -c '(healthy)')" -ge "$want_healthy" ] && break; sleep 10; done
  # never stop anything that is not in the list: say so, and leave the decision to the owner
  for u in $(hs_units_in quadlet); do
    case " $(echo $want_units) " in *" $u "*) continue ;; esac
    if systemctl --user is-active --quiet "$u" 2>/dev/null; then echo "  NOTE: $u is running but is not in SERVICES_ENABLED. It is left running. To stop it: systemctl --user stop $u"; fi
  done
  scripts/check.sh || true
else
  echo; echo "Next: systemctl --user daemon-reload && systemctl --user start $SERVICES_ENABLED && systemctl --user enable --now podman-auto-update.timer"
  echo "Then: scripts/check.sh"
fi
