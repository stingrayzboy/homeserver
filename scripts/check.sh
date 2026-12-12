#!/usr/bin/env bash
# One-command health check, run on the server: are the containers healthy and does every web page answer?
#   scripts/check.sh        exits 0 if all is well, 1 otherwise
# What it expects follows SERVICES_ENABLED (scripts/config.sh show): those services and what they need (database, cache). With the default
# settings that is 13 containers, 11 of them with a health check, and the five web pages.
bad=0
. "$(dirname "$0")/../lib/config.sh" && hs_config_load services network || exit 1
. "$(dirname "$0")/../lib/render.sh"
q="$(cd "$(dirname "$0")/.." && pwd)/quadlet"
hs_services_validate "$q" || exit 1
if [ -z "$SERVICES_ENABLED" ]; then echo "No service is chosen on this server, so there is nothing to check. (scripts/module.sh status shows what is installed)"; exit 0; fi
set -- $(hs_services_expected "$q"); want_n=$1; want_h=$2
nohc=""; for u in $(hs_services_closure "$q" "$SERVICES_ENABLED"); do grep -q '^HealthCmd=' "$q/$u.container" || nohc="$nohc $u"; done
nohc_txt=""; case "$(echo $nohc | wc -w | tr -d ' ')" in 0) ;; 1) nohc_txt=": $(echo $nohc) has no healthcheck" ;; 2) nohc_txt=": $(echo $nohc | sed 's/ / and /') have no healthcheck" ;; *) nohc_txt=": $(echo $nohc | sed 's/ /, /g') have no healthcheck" ;; esac
h=$(podman ps --format '{{.Status}}' | grep -c '(healthy)'); n=$(podman ps -q | wc -l)
echo "containers: $n running, $h healthy (expect $want_n running, $want_h healthy$nohc_txt)"
[ "$n" -ge "$want_n" ] && [ "$h" -ge "$want_h" ] || bad=1
open=""
for t in jellyfin=$PORT_JELLYFIN:/health:Jellyfin immich-server=$PORT_IMMICH:/api/server/ping:Immich nextcloud=$PORT_NEXTCLOUD:/status.php:Nextcloud grafana=$PORT_GRAFANA:/api/health:Grafana prometheus=9090:/-/ready:Prometheus; do
  unit=${t%%=*}; t=${t#*=}
  hs_services_closure "$q" "$SERVICES_ENABLED" | grep -qx "$unit" || continue
  p=${t%%:*}; r=${t#*:}; path=${r%%:*}; name=${r#*:}
  ev=$(_hs_expose_for "$unit"); h=127.0.0.1; [ -z "$ev" ] || h=$(hs_bind_host "$ev")   # a service on only the Tailscale address is asked there
  c=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://$h:$p$path")
  [ "$c" = 200 ] && ok=OK || { ok="NOT YET"; bad=1; }
  printf '  %-11s port %-5s %s (%s)\n' "$name" "$p" "$ok" "$c"
  [ "$unit" = prometheus ] || open="${open:+$open, }${open:+:}$p ($name)"
done
if [ "$bad" = 0 ]; then
  echo "All good.${open:+ Open http://$( (hostname -I 2>/dev/null || true) | awk '{print $1}')$(printf '%s' "$open" | sed 's/^\([0-9]\)/:\1/').}"
else echo "Not all up yet. Give it a minute and run again; if one stays down: journalctl --user -u <name> -n 50 (see Troubleshooting)."; fi
exit $bad
