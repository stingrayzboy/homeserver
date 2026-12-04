#!/usr/bin/env bash
# One-command health check, run on the server: are the containers healthy and does every web page answer?
#   scripts/check.sh        exits 0 if all is well, 1 otherwise
bad=0
h=$(podman ps --format '{{.Status}}' | grep -c '(healthy)'); n=$(podman ps -q | wc -l)
echo "containers: $n running, $h healthy (expect 13 running, 11 healthy: loki and alloy have no healthcheck)"
[ "$n" -ge 13 ] && [ "$h" -ge 11 ] || bad=1
for t in 8096:/health:Jellyfin 2283:/api/server/ping:Immich 8081:/status.php:Nextcloud 3000:/api/health:Grafana 9090:/-/ready:Prometheus; do
  p=${t%%:*}; r=${t#*:}; path=${r%%:*}; name=${r#*:}
  c=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://127.0.0.1:$p$path")
  [ "$c" = 200 ] && ok=OK || { ok="NOT YET"; bad=1; }
  printf '  %-11s port %-5s %s (%s)\n' "$name" "$p" "$ok" "$c"
done
if [ "$bad" = 0 ]; then echo "All good. Open http://$( (hostname -I 2>/dev/null || true) | awk '{print $1}'):8096 (Jellyfin), :2283 (Immich), :8081 (Nextcloud), :3000 (Grafana)."
else echo "Not all up yet. Give it a minute and run again; if one stays down: journalctl --user -u <name> -n 50 (see Troubleshooting)."; fi
exit $bad
