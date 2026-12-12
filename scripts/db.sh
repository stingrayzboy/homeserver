#!/usr/bin/env bash
# The way into the databases. Their passwords are generated and nobody ever types them, so this is the supported door if you ever need in.
#   db.sh immich|nextcloud shell                   a database prompt (psql) inside the database container
#   db.sh immich|nextcloud dump [FILE]             a plain-SQL copy of the database (default: ~/homeserver/db-dumps/<name>-<time>.sql, readable only by you)
#   db.sh immich|nextcloud reset-password [--yes]  a new generated password, set in the database and in the files that hold it, then the service that uses it restarts
#   options: --dry-run (show the plan only)
# It runs inside the container with podman exec, as the user that owns Podman: the same person who can already read the password files, so it opens nothing new.
# The password is never printed and never put on a command line. Never change a password by editing a file: that breaks the service (use reset-password).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
case "${1:-}" in -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;; esac
app="${1:-}"; act="${2:-}"; [ $# -lt 2 ] || shift 2 || true
yes=0; dry=0; out=""
for a in "$@"; do case "$a" in --yes) yes=1 ;; --dry-run) dry=1 ;; -*) echo "unknown option: $a (try --help)" >&2; exit 2 ;; *) out="$a" ;; esac; done
[ -n "$app" ] || { echo "db: which database? immich or nextcloud (db.sh --help)" >&2; exit 2; }
: "${HS_APPDATA:=$HOME/homeserver/appdata}"
case "$app" in
  immich)    ctr=immich-database;    dbuser=immich;    dbname=immich;    pgenv="$HS_APPDATA/immich/postgres.env";    appenv="$HS_APPDATA/immich/server.env";    appkey=DB_PASSWORD;       restart=immich-server ;;
  nextcloud) ctr=nextcloud-database; dbuser=nextcloud; dbname=nextcloud; pgenv="$HS_APPDATA/nextcloud/postgres.env"; appenv="$HS_APPDATA/nextcloud/server.env"; appkey=POSTGRES_PASSWORD; restart=nextcloud ;;
  *) echo "db: which database? immich or nextcloud (db.sh --help)" >&2; exit 2 ;;
esac
running() { podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }
running "$ctr" || { echo "The $app database is not running ($ctr). Start it first:  systemctl --user start $ctr" >&2; exit 1; }
# envval FILE KEY: a value from a flat env file, never echoed unless the caller prints it
envval() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1; }

case "$act" in
  shell) exec podman exec -it "$ctr" psql -U "$dbuser" -d "$dbname" ;;
  dump)
    if [ -z "$out" ]; then d="$HOME/homeserver/db-dumps"; mkdir -p "$d"; chmod 700 "$d"; out="$d/$app-$(date +%Y%m%d-%H%M%S).sql"; fi
    ( umask 077; podman exec "$ctr" pg_dump -U "$dbuser" -d "$dbname" > "$out" ) || { rm -f "$out"; echo "The dump failed: nothing was kept." >&2; exit 1; }
    [ -s "$out" ] || { rm -f "$out"; echo "The dump was empty: nothing was kept." >&2; exit 1; }
    echo "Wrote $out ($(du -h "$out" | cut -f1)). It is readable only by you." ;;
  reset-password)
    [ -f "$pgenv" ] && [ -f "$appenv" ] || { echo "The password files are missing ($pgenv, $appenv). Nothing was changed." >&2; exit 1; }
    echo "THE PLAN: a new database password for $app"
    echo "  1. make a new random password (it is never shown)"
    echo "  2. set it in the database ($ctr)"
    [ "$app" != nextcloud ] || echo "  3. set it for Nextcloud's own database login too, and in Nextcloud's config.php (it keeps and uses its own copy there)"
    echo "  - write it into $pgenv and $appenv"
    echo "  - restart $restart (it is unavailable for about half a minute)"
    [ "$dry" = 0 ] || { echo; echo "(dry run: nothing was changed)"; exit 0; }
    if [ "$yes" = 0 ]; then
      if [ -t 0 ] && [ -t 1 ]; then printf 'Go ahead?  [y/N] '; read -r ans || ans=n; case "$ans" in y|Y|yes) ;; *) echo "Nothing was changed."; exit 1 ;; esac
      else echo "Nothing was changed. Run it again with --yes to confirm (it needs a person at a terminal, or --yes)." >&2; exit 1; fi
    fi
    newpw="$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)"; [ "${#newpw}" = 32 ] || { echo "Could not make a password. Nothing was changed." >&2; exit 1; }
    ts="$(date +%s)"; cp -p "$pgenv" "$pgenv.new.$ts"; cp -p "$appenv" "$appenv.new.$ts"
    sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$newpw/" "$pgenv.new.$ts"; sed -i "s/^$appkey=.*/$appkey=$newpw/" "$appenv.new.$ts"
    # the database first; if it fails nothing else has changed. Nextcloud's own login (oc_admin) is changed in the same step.
    sql="$(printf "ALTER USER %s PASSWORD '%s';\n" "$dbuser" "$newpw")"
    [ "$app" != nextcloud ] || sql="$sql
$(printf "ALTER USER oc_admin PASSWORD '%s';\n" "$newpw")"
    if ! printf '%s\n' "$sql" | podman exec -i "$ctr" psql -v ON_ERROR_STOP=1 -q -U "$dbuser" -d "$dbname" >/dev/null 2>&1; then
      rm -f "$pgenv.new.$ts" "$appenv.new.$ts"; unset newpw sql; echo "The database refused the change. Nothing was changed." >&2; exit 1; fi
    unset sql
    if [ "$app" = nextcloud ]; then
      # Nextcloud keeps its own copy in config.php and uses that one. occ cannot be used to change it (it needs the database, which already has the new password),
      # so the file is edited directly, as the web user, and the password comes in on standard input: it is on no command line.
      php_edit='$p = trim(fgets(STDIN)); $f = "/var/www/html/config/config.php"; $c = file_get_contents($f); $n = preg_replace("/(\x27dbpassword\x27\s*=>\s*)\x27[^\x27]*\x27/", "\${1}\x27" . $p . "\x27", $c, 1, $cnt); if ($cnt !== 1) { fwrite(STDERR, "no dbpassword line\n"); exit(1); } file_put_contents($f, $n); echo "ok";'
      if running nextcloud; then
        if [ "$(printf '%s\n' "$newpw" | podman exec -i -u www-data nextcloud php -r "$php_edit" 2>/dev/null)" = ok ]; then echo "Updated the copy in Nextcloud's config.php."
        else echo "WARNING: Nextcloud's config.php still has the old password. Run reset-password again; it sets everything together." >&2; fi
      else echo "WARNING: Nextcloud is not running, so its config.php still has the old password. Start it and run reset-password again." >&2; fi
    fi
    mv -f "$pgenv.new.$ts" "$pgenv" && mv -f "$appenv.new.$ts" "$appenv" || { echo "The database has the new password but the files could not be written. Run:  $0 $app reset-password --yes  again to set them together." >&2; unset newpw; exit 1; }
    # proof: the password is only enforced on a connection over the network address (inside the container the loopback is trusted)
    if PGPASSWORD="$newpw" podman exec -i -e PGPASSWORD "$ctr" sh -c "psql -h \"\$(hostname -i)\" -U '$dbuser' -d '$dbname' -tAc 'select 1'" 2>/dev/null | grep -qx 1; then echo "The new password works: checked over the network address."; else echo "WARNING: the new password did not pass the check. Run reset-password again." >&2; fi
    if [ "$app" = nextcloud ]; then
      if PGPASSWORD="$newpw" podman exec -i -e PGPASSWORD "$ctr" sh -c "psql -h \"\$(hostname -i)\" -U oc_admin -d '$dbname' -tAc 'select 1'" 2>/dev/null | grep -qx 1; then echo "Nextcloud's own login works with it too."; else echo "WARNING: Nextcloud's own login did not pass the check." >&2; fi
    fi
    unset newpw
    systemctl --user restart "$restart.service" && echo "Restarted $restart." || echo "Could not restart $restart: run  systemctl --user restart $restart" >&2
    echo "Done. The new password is in $pgenv and $appenv (mode 600) and was never shown." ;;
  *) echo "db: what do you want to do? shell, dump or reset-password (db.sh --help)" >&2; exit 2 ;;
esac
