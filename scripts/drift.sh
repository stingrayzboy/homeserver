#!/usr/bin/env bash
# Is the server still what git says? Read-only. Prints what differs and exits 1 if anything does.
#   export HOMESERVER=<user>@<server-ip>
#   scripts/drift.sh
#
# Checks (eight groups; the drop-in group is the one that follows the settings):
#   1. Container units         the units this server was set up with (its SERVICES_ENABLED and what they need) against ~/.config/containers/systemd
#                              (machine-specific *.d drop-ins are ignored). A server with only some modules is not reported as missing the others.
#   2. Files copied by hand    configs, Grafana provisioning files and dashboards, the GPU/throttle script and timers, the auto-update schedule (a missing GPU file is fine on a machine without one)
#   3. Running state           every container runs the image its unit pins, and none started before its unit last changed
#      Settings-made files     the server's own generated drop-ins and timer schedules, and the two monitoring files, against the server's own settings
#   4. Secret files            exist, are private (mode 600) and no CHANGE_ME is left. Their contents are never read or printed
#   5. SMART exporter unit     the root-level unit against host/system/smartctl-exporter.container (YOUR_DISK filled in), the disk named by
#                              /dev/disk/by-id (not sda), and smartd running
#   6. Grafana                 the Performance and Logs dashboards against monitoring/grafana/dashboards, and the two data sources
#   7. Backup (optional)       skipped if you never set one up; if you did: timers running, drive mounted, password file private, snapshot of /etc fresh, last good backup under 36 h, last restore test passed
# Not checked (they hold your data, not configuration): Grafana's own database, Prometheus and Loki data, media, photos.
# Any differing text is shown with secret-looking values masked.
set -euo pipefail
. "$(dirname "$0")/../lib/config.sh" && hs_config_load host services || exit 1   # the settings: scripts/config.sh show
. "$(dirname "$0")/../lib/render.sh"
HOST="$HOMESERVER"
[ -n "$HOST" ] || { echo "$0: set HOMESERVER=<user>@<server-ip>, for example: export HOMESERVER=me@192.168.1.50 (or HOMESERVER=... in ~/.config/homeserver/host.conf)" >&2; exit 1; }
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
drift=0
mask() { sed -E 's/((PASSWORD|PASSWD|PASS|PW|SECRET|TOKEN|KEY|CREDENTIAL)[A-Za-z0-9_]*[=": ]+).*/\1***MASKED***/I; s/(--(password|passwd|token|secret)[= ]+)[^ ]*/\1***MASKED***/I'; }
ok()   { printf '  \033[32m✔\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✘\033[0m %s\n' "$*"; drift=1; }
skip() { printf '  \033[33m·\033[0m %s\n' "$*"; }
head1() { printf '\n%s\n' "$*"; }
sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }

# ---- what this server should have: ask it, because the settings live on the server --------------------------------
rdir=$(ssh "$HOST" 'mktemp -d')
# the renderer goes along (one tar stream), so the server can check its own drop-ins against its own settings
tar -cf - lib config/*.example.conf quadlet systemd-user monitoring/prometheus.yml monitoring/loki-config.yml scripts/render-units.sh scripts/config.sh | ssh "$HOST" "tar -xf - -C $rdir" \
  || echo "(could not send the renderer to the server: the drop-in check will say so)" >&2
. lib/modules.sh
if srv_enabled=$(ssh "$HOST" "bash $rdir/scripts/config.sh get SERVICES_ENABLED" 2>/dev/null); then wanted=" $(hs_services_closure quadlet "$srv_enabled" | tr '\n' ' ')"   # an empty answer is real: no service is chosen
else wanted=" $(hs_units_in quadlet | tr '\n' ' ')"; srv_note="could not read the server's settings, so every unit in git is expected"; fi

# ---- 1. container units -------------------------------------------------------------------------------------------
head1 "1. Container units (quadlet/)"
[ -z "${srv_note:-}" ] || skip "$srv_note"
# the wanted units: quadlet/ plus the optional ones you switched on in optional/enabled (same rule as deploy.sh)
mkdir -p "$tmp/want"
# only what this server was set up with (its SERVICES_ENABLED and what those Require), plus the networks they use
for u in $wanted; do cp "quadlet/$u.container" "$tmp/want/"; done
for n in $(hs_unit_networks quadlet $wanted); do cp "quadlet/$n" "$tmp/want/"; done
for n in $(hs_optional_units .); do [ -f "optional/$n.container" ] && cp "optional/$n.container" "$tmp/want/"; done
rsync -a --exclude='*.d' --exclude='*.d/' "$HOST:.config/containers/systemd/" "$tmp/quadlet/"
# Capture the diff first, then look at it: piping into `grep -q` plus pipefail got the answer backwards once.
diff -ru "$tmp/want" "$tmp/quadlet" > "$tmp/diff.raw" || true
if [ -s "$tmp/diff.raw" ]; then
  bad "the server's units differ from git (lines marked + exist only on the server)"; mask < "$tmp/diff.raw" | head -60 | sed 's/^/      /'
else ok "all $(ls "$tmp/want" | wc -l | tr -d ' ') unit files match"; fi

# ---- 2. files copied by hand --------------------------------------------------------------------------------------
head1 "2. Files copied by hand"
# repo path | path on the server (relative to the home folder) | optional (a machine without the hardware may not have it) | the unit that must be on this server for the file to belong
manifest='monitoring/alloy.alloy|homelab/monitoring/alloy.alloy||alloy
systemd-user/podman-auto-update.timer.d/schedule.conf|.config/systemd/user/podman-auto-update.timer.d/schedule.conf|
monitoring/grafana/provisioning/datasources/datasources.yml|homelab/monitoring/grafana-provisioning/datasources/datasources.yml||grafana
monitoring/grafana/provisioning/dashboards/dashboards.yml|homelab/monitoring/grafana-provisioning/dashboards/dashboards.yml||grafana
monitoring/grafana/dashboards/performance.json|homelab/monitoring/grafana-provisioning/dashboards/performance.json||grafana
monitoring/grafana/dashboards/logs.json|homelab/monitoring/grafana-provisioning/dashboards/logs.json||grafana
backup/backup.sh|homelab/backup/backup.sh|optional
backup/restore.sh|homelab/backup/restore.sh|optional
backup/verify.sh|homelab/backup/verify.sh|optional
backup/restore-server.sh|homelab/backup/restore-server.sh|optional
systemd-user/homeserver-backup.service|.config/systemd/user/homeserver-backup.service|optional
systemd-user/homeserver-backup.timer|.config/systemd/user/homeserver-backup.timer|optional
systemd-user/homeserver-backup-verify.service|.config/systemd/user/homeserver-backup-verify.service|optional
systemd-user/homeserver-backup-verify.timer|.config/systemd/user/homeserver-backup-verify.timer|optional
monitoring/gpu-metrics.sh|homelab/monitoring/gpu-metrics.sh|optional
systemd-user/gpu-metrics.service|.config/systemd/user/gpu-metrics.service|optional
systemd-user/gpu-metrics.timer|.config/systemd/user/gpu-metrics.timer|optional'
paths=$(echo "$manifest" | cut -d'|' -f2 | tr '\n' ' ')
ssh "$HOST" "cd ~; for f in $paths; do if [ -e \$f ]; then sha256sum \$f; else echo \"MISSING  \$f\"; fi; done" > "$tmp/remote.sums"
while IFS='|' read -r lp rp opt need; do
  if [ -n "$need" ]; then case "$wanted" in *" $need "*) ;; *) skip "$lp: not checked ($need is not one of this server's services)"; continue ;; esac; fi
  rs=$(grep -F " $rp" "$tmp/remote.sums" | head -1 | cut -d' ' -f1)
  if [ -z "$rs" ] || [ "$rs" = MISSING ]; then
    if [ "$opt" = optional ]; then skip "$lp: not installed here (optional)"; else bad "$lp: missing on the server ($rp)"; fi
  elif [ "$rs" = "$(sha "$lp")" ]; then ok "$lp"
  else
    bad "$lp differs from ~/$rp"
    ssh "$HOST" "cat ~/$rp" > "$tmp/remote.file"; diff -u "$lp" "$tmp/remote.file" | mask | head -30 | sed 's/^/      /' || true
  fi
done <<< "$manifest"

# ---- 3 to 6: checks that need to run on the server ----------------------------------------------------------------
scp -q backup/host-snapshot.sh host/system/smartctl-exporter.container monitoring/grafana/dashboards/performance.json monitoring/grafana/dashboards/logs.json "$HOST:$rdir/"
cat > "$tmp/remote.sh" <<'REMOTE'
#!/usr/bin/env bash
# Runs on the server. Prints "OK|text", "BAD|text", "SKIP|text" or "HEAD|text". Never prints a secret.
rd="$1"; wanted="$2"; cd ~
norm() { sed -E 's/:[^:@/]*@/@/'; }      # podman drops the tag from the name when an image is pinned by tag AND digest
echo "HEAD|3. Running state"
for u in ~/.config/containers/systemd/*.container; do
  n=$(grep -m1 '^ContainerName=' "$u" | cut -d= -f2); [ -n "$n" ] || continue
  want=$(grep -m1 '^Image=' "$u" | cut -d= -f2 | norm)
  have=$(podman inspect "$n" --format '{{.ImageName}}' 2>/dev/null | norm)
  if [ -z "$have" ]; then echo "BAD|$n is not running"; continue; fi
  if [ "$have" != "$want" ]; then echo "BAD|$n runs $have but its unit pins $want"; continue; fi
  st=$(podman inspect "$n" --format '{{.State.StartedAt}}' | cut -d. -f1)
  if [ "$(date -d "$st" +%s)" -lt "$(stat -c %Y "$u")" ]; then echo "BAD|$n started before its unit file changed: restart it"; continue; fi
  echo "OK|$n runs its pinned image, started after its unit last changed"
done
echo "HEAD|Files that carry your settings (drop-ins, timer schedules, the two monitoring files)"
if [ -f "$rd/scripts/render-units.sh" ]; then
  if out=$(bash "$rd/scripts/render-units.sh" check --units "$rd/quadlet" --dest ~/.config/containers/systemd --timers "$rd/systemd-user" --timers-dest ~/.config/systemd/user --monitoring "$rd/monitoring" --lab ~/homelab/monitoring 2>&1); then echo "OK|$out"
  else printf '%s\n' "$out" | while IFS= read -r l; do echo "BAD|$l"; done; fi
else echo "SKIP|the renderer did not arrive on the server"; fi
echo "HEAD|4. Secret files"
for f in $(grep -h '^EnvironmentFile=' ~/.config/containers/systemd/*.container | sed 's/^EnvironmentFile=%h\///' | sort -u); do
  if [ ! -s "$f" ]; then echo "BAD|~/$f is missing or empty"; continue; fi
  m=$(stat -c %a "$f"); c=$(grep -c CHANGE_ME "$f" || true)
  if [ "$m" != 600 ]; then echo "BAD|~/$f has mode $m, not 600"; elif [ "$c" != 0 ]; then echo "BAD|~/$f still contains CHANGE_ME"; else echo "OK|~/$f exists, mode 600, filled in"; fi
done
echo "HEAD|5. SMART exporter unit (root-level) and smartd"
s=/etc/containers/systemd/smartctl-exporter.container
if [ ! -r "$s" ]; then echo "SKIP|not installed here (it needs a real disk: see README step 7)"; else
  p=$(grep -m1 '^AddDevice=' "$s" | sed -E 's#^AddDevice=([^:]+):.*#\1#')
  nd=$(ls /sys/block 2>/dev/null | grep -c '^sd')
  case "$p" in
    /dev/disk/by-*) d=${p#/dev/disk/by-id/} ;;
    *) d=${p#/dev/}
       if [ "$nd" -gt 1 ]; then echo "BAD|the exporter names its disk by letter ($p) and this machine has $nd disks: letters swap when a USB drive is attached. Use /dev/disk/by-id/ (README step 7)"
       else echo "SKIP|the exporter names its disk by letter ($p): fine with one disk, but use /dev/disk/by-id/ before you attach another"; fi ;;
  esac
  sed "s/YOUR_DISK/$d/g" "$rd/smartctl-exporter.container" > "$rd/smart.expected"
  case "$p" in /dev/disk/by-*) ;; *) sed -i "s#/dev/disk/by-id/$d:#/dev/$d:#; s#AddDevice=/dev/$d:/dev/sda#AddDevice=/dev/$d:/dev/sda#" "$rd/smart.expected" ;; esac
  if diff -q "$rd/smart.expected" "$s" >/dev/null; then echo "OK|matches host/system/smartctl-exporter.container (disk: $d)"; else
    echo "BAD|differs from host/system/smartctl-exporter.container (disk: $d)"; diff -u "$rd/smart.expected" "$s" | head -20 | sed 's/^/ DIFF|/'; fi
fi
if [ -r /etc/smartd.conf ] && grep -qE '^/dev/' /etc/smartd.conf && ! systemd-detect-virt -q 2>/dev/null; then   # a virtual disk has no SMART: smartd cannot run in a VM
  if grep -qE '^/dev/(sd|nvme)[a-z0-9]*[ ]' /etc/smartd.conf && [ "$(ls /sys/block | grep -c '^sd')" -gt 1 ]; then echo "BAD|/etc/smartd.conf names a disk by letter: use /dev/disk/by-id/"; fi
  if systemctl is-active --quiet smartmontools 2>/dev/null || systemctl is-active --quiet smartd 2>/dev/null; then echo "OK|smartd is running"; else echo "BAD|smartd is not running (SMART health alerts are off): systemctl status smartmontools"; fi
fi
if [ -e /etc/systemd/system/homeserver-cpu-cap.service ]; then
  if systemctl is-active --quiet homeserver-cpu-cap.service && [ "$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null)" = 1 ]; then echo "OK|the CPU cap is active (turbo off, short-term limit $(( $(cat /sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw 2>/dev/null || echo 0)/1000000 )) W)"; else echo "BAD|homeserver-cpu-cap is installed but not in effect"; fi
elif [ ! -e ~/.config/homeserver/declined-cpu-cap ] && [ "$(grep -c . /sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw 2>/dev/null)" = 1 ] && [ "$(( $(cat /sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw 2>/dev/null || echo 0) / 1000000 ))" -gt 60 ]; then
  echo "SKIP|no CPU cap: this CPU may burst to $(( $(cat /sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw)/1000000 )) W, more than a small case can cool (optional: host/system/homeserver-cpu-cap.service)"
fi
if systemctl list-unit-files cockpit.socket --no-pager 2>/dev/null | grep -q cockpit.socket; then
  if grep -q '^ListenStream=9091' /etc/systemd/system/cockpit.socket.d/listen.conf 2>/dev/null && systemctl is-active --quiet cockpit.socket && ss -ltn | grep -q ':9091 '; then echo "OK|Cockpit (web console) listens on 9091, not on Prometheus's 9090"
  else echo "BAD|Cockpit is installed but not on port 9091 (it must not take 9090 from Prometheus): see README, a web console"; fi
fi
echo "HEAD|6. Grafana"
case "$wanted" in *" grafana "*) have_grafana=1 ;; *) have_grafana=0 ;; esac
gport=$(bash "$rd/scripts/config.sh" get PORT_GRAFANA 2>/dev/null)   # the server's own setting for Grafana's port
ghost=127.0.0.1; if [ "$(bash "$rd/scripts/config.sh" get EXPOSE_GRAFANA 2>/dev/null)" = tailscale ]; then ghost=$(tailscale ip -4 2>/dev/null | head -1); [ -n "$ghost" ] || ghost=127.0.0.1; fi   # Tailscale-only Grafana is asked on that address; no address found: say so below
if [ "$have_grafana" = 0 ]; then echo "SKIP|Grafana is not one of the services on this server"
elif [ -z "$gport" ]; then echo "SKIP|cannot read PORT_GRAFANA from the server's settings"
elif ! curl -fs -m5 "http://$ghost:$gport/api/health" >/dev/null; then echo "SKIP|Grafana does not answer on $ghost:$gport"; else
RD="$rd" GPORT="$gport" GHOST="$ghost" python3 - <<'PY'
import json,subprocess,os
rd=os.environ["RD"]
pw=[l.split("=",1)[1].strip() for l in open(os.path.expanduser("~/homeserver/appdata/grafana/grafana.env")) if l.startswith("GF_SECURITY_ADMIN_PASSWORD=")][0]
def g(path):
    r=subprocess.run(["curl","-K","-","-s","-m15","http://"+os.environ["GHOST"]+":"+os.environ["GPORT"]+path],input='user = "admin:%s"\n'%pw,capture_output=True,text=True)
    return json.loads(r.stdout)
def sig(d): return sorted((p.get("title",""),json.dumps([t.get("expr") for t in p.get("targets",[])]),json.dumps(p.get("gridPos"),sort_keys=True)) for p in d["panels"])
for uid,f in (("hs-performance","performance"),("hs-logs","logs")):
    try: live=g("/api/dashboards/uid/"+uid)["dashboard"]
    except Exception: print("BAD|dashboard %s is not in Grafana (import monitoring/grafana/dashboards/%s.json)"%(uid,f)); continue
    repo=json.load(open("%s/%s.json"%(rd,f)))
    if sig(live)==sig(repo): print("OK|%s dashboard: %d panels, titles, queries and layout match the repo"%(f,len(live["panels"])))
    else:
        a=set(map(str,sig(live))); b=set(map(str,sig(repo)))
        print("BAD|%s dashboard differs from the repo (edited in Grafana? regenerate with make_performance_dashboard.py and re-import)"%f)
        print(" DIFF|only in Grafana: %s"%[eval(x)[0] for x in a-b][:6]); print(" DIFF|only in the repo: %s"%[eval(x)[0] for x in b-a][:6])
ds={d["type"]:d["url"] for d in g("/api/datasources")}
for t,want in (("prometheus","host.containers.internal:9090"),("loki","loki:3100")):
    if t not in ds: print("BAD|no %s data source in Grafana"%t)
    elif want not in ds[t]: print("BAD|%s data source points at %s, expected ...%s"%(t,ds[t],want))
    else: print("OK|%s data source points at %s"%(t,ds[t]))
PY
fi
echo "HEAD|7. Backup (optional: checked only if you set it up)"
if [ ! -x ~/homelab/backup/backup.sh ]; then echo "SKIP|no backup is set up here (optional but recommended: scripts/setup-backup.sh)"; else
  for t in homeserver-backup.timer homeserver-backup-verify.timer; do
    if systemctl --user is-active --quiet $t; then echo "OK|$t is active"; else echo "BAD|$t is not active"; fi; done
  if mountpoint -q /mnt/backup && [ -f /mnt/backup/.homeserver-backup ]; then echo "OK|the backup drive is mounted ($(df -h --output=avail /mnt/backup | tail -1 | tr -d ' ') free)"; else echo "BAD|the backup drive is not mounted at /mnt/backup"; fi
  if systemctl is-active --quiet homeserver-host-snapshot.timer; then echo "OK|homeserver-host-snapshot.timer (root: /etc and friends) is active"; else echo "BAD|homeserver-host-snapshot.timer is not active"; fi
  if [ -r /usr/local/sbin/homeserver-host-snapshot ] && cmp -s /usr/local/sbin/homeserver-host-snapshot "$rd/host-snapshot.sh"; then echo "OK|the root snapshot script matches git"; else echo "BAD|/usr/local/sbin/homeserver-host-snapshot is missing or differs from backup/host-snapshot.sh"; fi
  if [ -r ~/backup-host/STAMP ]; then hs=$(( $(date +%s) - $(cat ~/backup-host/STAMP) )); if [ "$hs" -gt 129600 ]; then echo "BAD|the snapshot of /etc is $((hs/3600)) hours old"; else echo "OK|snapshot of /etc taken $((hs/3600)) hours ago"; fi; else echo "BAD|no snapshot of /etc yet (~/backup-host/STAMP)"; fi
  pwf=~/homeserver/appdata/backup/restic-password
  if [ -s "$pwf" ] && [ "$(stat -c %a "$pwf")" = 600 ]; then echo "OK|the backup password file exists, mode 600"; else echo "BAD|the backup password file is missing or not mode 600"; fi
  ls=$(cat ~/homelab/backup/state/last_success 2>/dev/null || cat ~/homelab/backup/last_success 2>/dev/null || echo 0); age=$(( $(date +%s) - ls ))
  if [ "$ls" = 0 ]; then echo "BAD|no backup has ever finished OK"; elif [ "$age" -gt 129600 ]; then echo "BAD|the last good backup is $((age/3600)) hours old (it should run nightly)"; else echo "OK|last good backup $((age/3600)) hours ago"; fi
  vf=~/homelab/monitoring/textfile/backup_verify.prom
  if [ ! -r "$vf" ]; then echo "SKIP|the weekly restore test has not run yet"; else
    vs=$(awk '/^homeserver_backup_verify_status /{print $2}' "$vf"); vt=$(awk '/^homeserver_backup_verify_timestamp_seconds /{print $2}' "$vf"); va=$(( $(date +%s) - vt ))
    if [ "$vs" != 0 ]; then echo "BAD|the last restore test FAILED"; elif [ "$va" -gt 700000 ]; then echo "BAD|the last restore test is $((va/86400)) days old"; else echo "OK|restore test passed $((va/86400)) day(s) ago"; fi
  fi
fi
REMOTE
scp -q "$tmp/remote.sh" "$HOST:$rdir/remote.sh"
ssh "$HOST" "bash $rdir/remote.sh $rdir '$wanted'; rm -rf $rdir" > "$tmp/remote.out" 2>"$tmp/remote.err" || { bad "the check on the server failed:"; sed 's/^/      /' "$tmp/remote.err" | head; }
while IFS='|' read -r kind text; do
  case "$kind" in
    HEAD) head1 "$text" ;;
    OK)   ok "$text" ;;
    BAD)  bad "$text" ;;
    SKIP) skip "$text" ;;
    " DIFF") printf '      %s\n' "$(printf '%s' "$text" | mask)" ;;
  esac
done < "$tmp/remote.out"

echo
if [ "$drift" = 0 ]; then echo "No drift: the server matches git."; else echo "Drift found (✘ above). Secret values in any diff are masked."; fi
exit "$drift"
