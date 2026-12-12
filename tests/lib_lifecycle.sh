#!/usr/bin/env bash
# Shared pretend-world for the lifecycle tests: a Podman that keeps state in files (containers, images, older layers, networks), systemctl, mountpoint and findmnt.
# The scripts and the real units are used; only the machine is pretend. Sourced after lib.sh.
lc_world() {
  mkrepo; M="$FAKE/scripts/module.sh"; UD="$SB/units"; PM="$SB/pm"; mkdir -p "$UD" "$PM"
  : > "$PM/containers"; : > "$PM/images"; : > "$PM/dangling"; : > "$PM/networks"; : > "$PM/inuse"; : > "$PM/spell"; : > "$SB/active"; : > "$SB/mounts"; : > "$SB/pkgs"
  export PM
  stub systemctl 'case "$*" in *" stop "*) u="${@: -1}"; grep -vxF "$u" "$SB/active" > "$SB/a.new"; mv "$SB/a.new" "$SB/active"; exit 0 ;; esac; case "$*" in *is-active*) u="${@: -1}"; grep -qxF "$u" "$SB/active"; exit $? ;; esac; exit 0'
  stub dpkg-query 'p="${@: -1}"; if grep -qxF "$p" "$SB/pkgs"; then printf "install ok installed"; exit 0; fi; exit 1'
  stub mountpoint '[ "$1" = -q ] && shift; grep -qxF "$1" "$SB/mounts"'
  stub findmnt 'cat "$SB/mounts"'
  stub podman 'case "$1" in
    ps) cat "$PM/containers" ;;
    rm) name="${@: -1}"; grep -vxF "$name" "$PM/containers" > "$PM/c.new"; mv "$PM/c.new" "$PM/containers" ;;
    image) case "$2" in
      exists) t="${3%%@*}"; grep -q "^[^ ]* $t\$" "$PM/images" ;;
      rm) if awk -v r="$3" '"'"'{ if ($1":"$2==r || $1"@"$3==r) f=1 } END { exit !f }'"'"' "$PM/spell"; then
            awk -v r="$3" '"'"'$1":"$2!=r && $1"@"$3!=r'"'"' "$PM/spell" > "$PM/s.new"; mv "$PM/s.new" "$PM/spell"; exit 0; fi
          t="${3%%@*}"; if grep -qxF "$t" "$PM/inuse"; then echo "image in use" >&2; exit 2; fi
          grep -q "^[^ ]* $t\$" "$PM/images" || grep -q "^$t " "$PM/dangling" || exit 1
          grep -v " $t\$" "$PM/images" > "$PM/i.new"; mv "$PM/i.new" "$PM/images"; grep -v "^$t " "$PM/dangling" > "$PM/d.new"; mv "$PM/d.new" "$PM/dangling" ;;
      inspect) id="${@: -1}"; awk -v i="$id" "\$1==i {print \$2 \" \"}" "$PM/dangling" ;;
    esac ;;
    images) case "$*" in *--digests*) cat "$PM/spell" ;; *) awk "{print \$1}" "$PM/dangling" ;; esac ;;
    network) case "$2" in exists) grep -qxF "$3" "$PM/networks" ;; rm) grep -vxF "$3" "$PM/networks" > "$PM/n.new"; mv "$PM/n.new" "$PM/networks" ;; esac ;;
    unshare) shift; exec "$@" ;;
  esac; exit 0'
}
# lc_install UNIT...: pretend a unit is installed and running (file, container, image, network)
lc_install() {
  local u n img nn
  for u in "$@"; do
    cp "$FAKE/quadlet/$u.container" "$UD/"; echo "$u.service" >> "$SB/active"
    n="$(sed -n 's/^ContainerName=//p' "$FAKE/quadlet/$u.container")"; echo "$n" >> "$PM/containers"
    img="$(sed -n 's/^Image=//p' "$FAKE/quadlet/$u.container")"; img="${img%%@*}"; grep -qF " $img" "$PM/images" || echo "id-$(echo "$img" | tr -c 'a-z0-9\n' '_') $img" >> "$PM/images"
    for nn in $(sed -n 's/^Network=\(.*\)\.network$/\1/p' "$FAKE/quadlet/$u.container"); do echo "$nn-network.service" >> "$SB/active"; cp "$FAKE/quadlet/$nn.network" "$UD/"; grep -qxF "$(sed -n 's/^NetworkName=//p' "$FAKE/quadlet/$nn.network")" "$PM/networks" || sed -n 's/^NetworkName=//p' "$FAKE/quadlet/$nn.network" >> "$PM/networks"; done
  done
}
lc_all() { lc_install jellyfin immich-server immich-machine-learning immich-database immich-redis nextcloud nextcloud-database nextcloud-redis prometheus node-exporter grafana loki alloy; }
# lc_data: pretend each module has data on disk (a file in every data path), and a password file
lc_data() {
  local m rel p
  for m in media photos files monitoring; do
    hs_data_paths_of "$m" | while read -r rel; do p="$HOME/$rel"; mkdir -p "$p"; echo "data of $m" > "$p/keep.txt"; done
  done
  mkdir -p "$HOME/homeserver/appdata/immich" "$HOME/homeserver/appdata/nextcloud" "$HOME/homeserver/appdata/grafana"
  echo "DB_PASSWORD=secret-immich-1234" > "$HOME/homeserver/appdata/immich/server.env"; echo "POSTGRES_PASSWORD=secret-nc-1234" > "$HOME/homeserver/appdata/nextcloud/server.env"; echo "GF=secret-gf-1234" > "$HOME/homeserver/appdata/grafana/grafana.env"
  mkdir -p "$HOME/homelab/monitoring/grafana-provisioning/dashboards" "$HOME/homelab/monitoring/prometheus"; echo cfg > "$HOME/homelab/monitoring/prometheus/prometheus.yml"; echo cfg > "$HOME/homelab/monitoring/loki-config.yml"; echo cfg > "$HOME/homelab/monitoring/alloy.alloy"
  mkdir -p "$HOME/homeserver/shared" "$HOME/homelab/monitoring/textfile"; echo "mine" > "$HOME/homeserver/shared/a.txt"; echo m > "$HOME/homelab/monitoring/textfile/x.prom"
}
hs_data_paths_of() { sed -n "s/^DATA_PATHS=\"\(.*\)\".*/\1/p" "$REPO/modules/$1/module.conf" | tr ' ' '\n'; }
mod() { run bash "$M" "$@" --units "$FAKE/quadlet" --installed "$UD"; }
containers() { sort "$PM/containers" | tr '\n' ' '; }
images() { awk '{print $2}' "$PM/images" | sort | tr '\n' ' '; }
units() { ls "$UD" | grep -v '\.d$' | LC_ALL=C sort | tr '\n' ' '; }

# ---- system modules: a pretend root for /etc and /usr/local, sudo, apt-get, userdel and accounts, all logged to $SB/cmds.log ----
lc_sys_world() {
  lc_world; SR="$HS_LC_SYSROOT"; : > "$SB/users"; : > "$SB/cmds.log"
  stub sudo 'echo "sudo $*" >> "$SB/cmds.log"; case "$1" in -n|-v) exit 0 ;; esac; while :; do case "${1:-}" in *=*) export "$1"; shift ;; *) break ;; esac; done; exec "$@"'
  stub id 'case "${1:-}" in "") /usr/bin/id ;; -*) /usr/bin/id "$@" ;; *) grep -qxF "$1" "$SB/users" ;; esac'
  stub userdel 'echo "userdel $*" >> "$SB/cmds.log"; u="${@: -1}"; grep -vxF "$u" "$SB/users" > "$SB/u.new"; mv "$SB/u.new" "$SB/users"'
  stub apt-get 'echo "apt-get $*" >> "$SB/cmds.log"; v=""; for a in "$@"; do case "$a" in remove|purge|autoremove) v="$a" ;; -*) ;; *) [ -z "$v" ] || { grep -vxF "$a" "$SB/pkgs" > "$SB/p.new"; mv "$SB/p.new" "$SB/pkgs"; } ;; esac; done; exit 0'
  # systemctl: the machine's own units are the ones named in $SB/sysunits
  stub systemctl 'echo "systemctl $*" >> "$SB/cmds.log"; case "$*" in *" cat "*|cat\ *) u="${@: -1}"; grep -qxF "$u" "$SB/sysunits"; exit $? ;; esac; case "$*" in *" stop "*|*"disable --now"*) u="${@: -1}"; grep -vxF "$u" "$SB/active" > "$SB/a.new"; mv "$SB/a.new" "$SB/active"; exit 0 ;; esac; case "$*" in *is-active*) u="${@: -1}"; grep -qxF "$u" "$SB/active"; exit $? ;; esac; exit 0'
  : > "$SB/sysunits"
  stub loginctl 'echo "loginctl $*" >> "$SB/cmds.log"; case "$*" in *show-user*) if [ -f "$SB/linger" ]; then echo yes; else echo no; fi ;; esac; exit 0'
  stub usermod 'echo "usermod $*" >> "$SB/cmds.log"'
  # tailscale keeps its state in $SB/ts-state (Running, NeedsLogin, Stopped); every call is logged
  : > "$SB/ts-state"
  stub tailscale 'echo "tailscale $*" >> "$SB/cmds.log"; st="$(cat "$SB/ts-state")"
    case "$1" in
      up) echo Running > "$SB/ts-state"; echo "To authenticate, visit: https://login.tailscale.com/a/abc123" ;;
      logout) echo NeedsLogin > "$SB/ts-state" ;; down) echo Stopped > "$SB/ts-state" ;;
      status) case "$2" in --json) printf "{\n  \"BackendState\": \"%s\",\n  \"Self\": {\"DNSName\": \"homebox.tail1234.ts.net.\"}\n}\n" "${st:-NeedsLogin}" ;; esac ;;
      ip) [ "$st" = Running ] && echo 100.64.0.5 || exit 1 ;;
    esac; exit 0'
}
# sys_put PATH [TEXT]: a file in the pretend root
sys_put() { mkdir -p "$(dirname "$SR$1")"; printf '%s\n' "${2:-x}" > "$SR$1"; }
# sys_install ID: pretend the system module is installed, the way its installer leaves it
sys_install() {
  local m p
  for m in "$@"; do
    rm -f "$HOME/.config/homeserver/removed/$m"   # an install clears the note that a removal leaves
    case "$m" in
      nas) printf '%s\n' samba smbclient smartmontools >> "$SB/pkgs"; sys_put /etc/samba/smb.conf "[Movies]"; sys_put /etc/samba/smb.conf.before-homeserver "[global]"; printf '%s\n' smbd.service nmbd.service smartmontools.service >> "$SB/sysunits"; echo smbd.service >> "$SB/active" ;;
      console) printf '%s\n' cockpit cockpit-podman cockpit-storaged cockpit-packagekit >> "$SB/pkgs"; sys_put /etc/systemd/system/cockpit.socket.d/listen.conf; sys_put /etc/cockpit/cockpit.conf; echo cockpit.socket >> "$SB/sysunits"; echo cockpit.socket >> "$SB/active" ;;
      settop) printf '%s\n' kodi xorg xinit alsa-utils evtest vainfo >> "$SB/pkgs"; sys_put /etc/systemd/system/kodi-appliance.service; sys_put /usr/local/lib/kodi-appliance/run-kodi; sys_put /etc/kodi-appliance/x.conf; sys_put /etc/default/kodi-appliance; sys_put /etc/sudoers.d/kodi-debug; echo kodi >> "$SB/users"; mkdir -p "$SR/home-kodi"; echo kodi-appliance.service >> "$SB/sysunits"; echo kodi-appliance.service >> "$SB/active" ;;
      remote) printf '%s\n' tailscale tailscale-archive-keyring >> "$SB/pkgs"; sys_put /etc/apt/sources.list.d/tailscale.list; sys_put /etc/apt/keyrings/tailscale-archive-keyring.gpg; echo tailscaled.service >> "$SB/sysunits"; echo tailscaled.service >> "$SB/active"; echo Running > "$SB/ts-state" ;;
      backup) echo restic >> "$SB/pkgs"; sys_put /usr/local/sbin/homeserver-host-snapshot; sys_put /etc/systemd/system/homeserver-host-snapshot.service; sys_put /etc/systemd/system/homeserver-host-snapshot.timer; echo homeserver-host-snapshot.timer >> "$SB/sysunits"
        mkdir -p "$HOME/.config/systemd/user" "$HOME/homelab/backup" "$HOME/backup-host" "$HOME/homeserver/appdata/backup"; for p in homeserver-backup.service homeserver-backup.timer homeserver-backup-verify.service homeserver-backup-verify.timer; do echo x > "$HOME/.config/systemd/user/$p"; done
        echo b > "$HOME/homelab/backup/backup.sh"; echo snap > "$HOME/backup-host/etc.tar"; echo "pw-not-a-real-one" > "$HOME/homeserver/appdata/backup/restic-password" ;;
    esac
  done
}
# sys_pre ID PKGS: what an installer run recorded as already there before it ran
sys_pre() { mkdir -p "$HOME/.config/homeserver/receipts"; printf 'PRE_PACKAGES="%s"\n' "$2" > "$HOME/.config/homeserver/receipts/$1.pre"; }
cmds() { cat "$SB/cmds.log"; }
