#!/usr/bin/env bash
# Creates the private env files (database and admin passwords) the services need. Run it ON THE SERVER, from a clone of this repo.
#
#   scripts/setup-secrets.sh                 ask for each secret; press Enter to have a strong random one generated and shown to you
#   scripts/setup-secrets.sh --generate      ask nothing: generate everything (also what happens when no person is at the keyboard)
#   scripts/setup-secrets.sh --generate --print     the same, and show the generated passwords on screen
#   options:  --only LIST       only for these groups (comma separated: immich,nextcloud,grafana); the default is all three, and
#                               bootstrap.sh passes the ones for the modules you chose
#             --templates DIR   where the *.env.example files are   (default: ../env next to this script, or next to it)
#             --target DIR      where the env files go              (default: ~/homeserver/appdata)
#             --address IP      the address you use to reach Nextcloud (default: this machine's first address)
#
# Safe by design:
#   * It NEVER overwrites an existing env file. A database password is baked in when the database is first created, so
#     changing it later locks the service out. Existing, complete files are kept; a half-finished set is left for you to fix.
#   * Passwords are typed (or generated) on the server itself. They never appear in a command line or in this repo.
#   * Files are created with mode 600 (readable only by you).
#   * With no terminal (an AI agent, a CI job) generated passwords are NOT printed, so they cannot end up in a log or a chat.
#     The script says where to read them. Add --print to override.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
templates=""; target="$HOME/homeserver/appdata"; address=""; generate=0; print=0; only="immich,nextcloud,grafana"
while [ $# -gt 0 ]; do
  case "$1" in
    --generate) generate=1 ;;
    --print) print=1 ;;
    --only) only="$2"; shift ;;
    --templates) templates="$2"; shift ;;
    --target) target="$2"; shift ;;
    --address) address="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac
  shift
done
[ -n "$templates" ] || { if [ -d "$here/../env" ]; then templates="$here/../env"; else templates="$here"; fi; }
for f in grafana immich-server immich-postgres nextcloud-server nextcloud-postgres; do
  [ -r "$templates/$f.env.example" ] || { echo "Cannot find $templates/$f.env.example" >&2; exit 1; }
done

# A person is present when both input and output are a terminal.
person=0; if [ -t 0 ] && [ -t 1 ]; then person=1; fi
# Ask questions only when a person is present and --generate was not given. Otherwise generate everything.
interactive=0; if [ "$generate" = 0 ] && [ "$person" = 1 ]; then interactive=1; fi
# Show generated passwords only when a person is plainly looking, or when asked with --print.
show=0; if [ "$person" = 1 ] || [ "$print" = 1 ]; then show=1; fi

umask 077
say()  { printf '%s\n' "$*"; }
rule() { say "------------------------------------------------------------------------"; }

# HS_INTERNAL_PASSWORDS=generated (the wizard sets it): the two database passwords are never asked for and never shown. Nobody ever types them, and
# `dominara db` is the supported way in if one is ever needed. The passwords a person uses (the admin logins) are still asked for.
internal="${HS_INTERNAL_PASSWORDS:-}"
newpw() { if command -v openssl >/dev/null 2>&1; then openssl rand -hex 24; else head -c 36 /dev/urandom | base64 | tr -d '/+=\n' | head -c 48; fi; }

# set_kv FILE KEY VALUE: replace KEY=... with KEY=VALUE without ever putting the value in a command line or a sed pattern
set_kv() {
  local f="$1" k="$2"
  V="$3" awk -v k="$k" 'BEGIN{FS=OFS="="} $1==k {print k "=" ENVIRON["V"]; next} {print}' "$f" > "$f.tmp"
  mv -f "$f.tmp" "$f"; chmod 600 "$f"
}

valid() { # a password you type must be long enough and use only characters that are safe in an env file
  local p="$1"
  [ "${#p}" -ge 12 ] || { say "  Too short: use at least 12 characters."; return 1; }
  case "$p" in *[!A-Za-z0-9._~@%+:,=-]*) say "  Use only letters, digits and these: . _ ~ @ % + : , = -   (no spaces, quotes, #, \$ or \\)"; return 1 ;; esac
  [ "$p" != "CHANGE_ME" ] || { say "  That is the placeholder."; return 1; }
  return 0
}

source_of=""    # "you" or "generated", set by ask()
ask() { # ask "label" -> sets $answer and $source_of
  local label="$1" a b
  answer=""; source_of=""
  if [ "$interactive" = 0 ]; then answer="$(newpw)"; source_of="generated"; return; fi
  while :; do
    printf '  %s\n  > ' "$label"; IFS= read -rs a; printf '\n'
    if [ -z "$a" ]; then answer="$(newpw)"; source_of="generated"; return; fi
    valid "$a" || continue
    printf '  Type it again to confirm\n  > '; IFS= read -rs b; printf '\n'
    [ "$a" = "$b" ] || { say "  They did not match. Try again."; continue; }
    answer="$a"; source_of="you"; return
  done
}

group_state() { # echo: absent | complete | partial   (for the files named in $@)
  local n=0 present=0 ok=0 f
  for f in "$@"; do
    n=$((n+1))
    if [ -e "$f" ]; then present=$((present+1)); if [ -s "$f" ] && ! grep -q 'CHANGE_ME' "$f"; then ok=$((ok+1)); fi; fi
  done
  if [ "$present" -eq 0 ]; then echo absent; elif [ "$ok" -eq "$n" ]; then echo complete; else echo partial; fi
}

mk() { # mk TEMPLATE TARGETFILE
  mkdir -p "$(dirname "$2")"; cp "$templates/$1.env.example" "$2"; chmod 600 "$2"
}

IS="$target/immich/server.env";  IP="$target/immich/postgres.env"
NS="$target/nextcloud/server.env"; NP="$target/nextcloud/postgres.env"
GR="$target/grafana/grafana.env"

st_immich=$(group_state "$IS" "$IP"); st_nc=$(group_state "$NS" "$NP"); st_gr=$(group_state "$GR")
want() { case ",$only," in *",$1,"*) return 0 ;; esac; return 1; }
for g in $(echo "$only" | tr ',' ' '); do case "$g" in immich|nextcloud|grafana) ;; *) echo "unknown group in --only: $g (immich, nextcloud, grafana)" >&2; exit 2 ;; esac; done
# a group that was not asked for counts as done
want immich || st_immich=complete; want nextcloud || st_nc=complete; want grafana || st_gr=complete

if [ "$st_immich" = complete ] && [ "$st_nc" = complete ] && [ "$st_gr" = complete ]; then
  say "All env files already exist and are filled in. Nothing to do. (Existing files are never overwritten.)"; exit 0
fi
for pair in "Immich:$st_immich" "Nextcloud:$st_nc" "Grafana:$st_gr"; do
  if [ "${pair#*:}" = partial ]; then
    say "The ${pair%%:*} env files are only partly there (or still contain CHANGE_ME). I will not guess: fix them by hand (see env/*.example) or delete them and run this again." >&2; exit 1
  fi
done

if [ "$interactive" = 1 ]; then
  rule
  say "Secrets for your home server"
  rule
  say "I need a few passwords. For each one you can:"
  say "  - type your own (12+ characters; letters, digits and . _ ~ @ % + : , = -), or"
  say "  - just press Enter: I will generate a strong random one and show it to you ONCE."
  say "Nothing you type is shown. Everything is saved only in files on this server that only you can read."
  say ""
fi

summary=()   # lines: "what|source|where"
reveal=()    # lines: "what|password|where"

ask_internal() { if [ "$internal" = generated ]; then answer="$(newpw)"; source_of="generated, never shown"; else ask "$1"; fi; }
record() { # record "what" "where"
  summary+=("$1|$source_of|$2")
  if [ "$source_of" = generated ]; then reveal+=("$1|$answer|$2"); fi
}

if want immich && [ "$st_immich" = absent ]; then
  ask_internal "Immich (photos) database password"; pw="$answer"; record "Immich database password" "$IS and $IP"
  mk immich-server "$IS"; mk immich-postgres "$IP"
  set_kv "$IS" DB_PASSWORD "$pw"; set_kv "$IP" POSTGRES_PASSWORD "$pw"
fi
if want nextcloud && [ "$st_nc" = absent ]; then
  ask_internal "Nextcloud database password"; pw="$answer"; record "Nextcloud database password" "$NS and $NP"
  ask "Nextcloud admin password (you sign in to Nextcloud with this; user name: admin)"; apw="$answer"; record "Nextcloud admin login (user: admin)" "$NS"
  if [ -z "$address" ]; then
    guess="$( (hostname -I 2>/dev/null || ipconfig getifaddr en0 2>/dev/null || true) | awk '{print $1}')"; guess="${guess:-192.168.1.50}"
    if [ "$interactive" = 1 ]; then printf '  The address you use to open Nextcloud (Enter for %s)\n  > ' "$guess"; IFS= read -r address; fi
    address="${address:-$guess}"
  fi
  mk nextcloud-server "$NS"; mk nextcloud-postgres "$NP"
  set_kv "$NS" POSTGRES_PASSWORD "$pw"; set_kv "$NP" POSTGRES_PASSWORD "$pw"
  set_kv "$NS" NEXTCLOUD_ADMIN_PASSWORD "$apw"; set_kv "$NS" NEXTCLOUD_TRUSTED_DOMAINS "$address"
fi
if want grafana && [ "$st_gr" = absent ]; then
  ask "Grafana (dashboards) admin password (user name: admin)"; pw="$answer"; record "Grafana admin login (user: admin)" "$GR"
  mk grafana "$GR"; set_kv "$GR" GF_SECURITY_ADMIN_PASSWORD "$pw"
fi

# --- check what we wrote -------------------------------------------------------------------------------
bad=0
for f in "$IS" "$IP" "$NS" "$NP" "$GR"; do
  [ -s "$f" ] || continue
  grep -q CHANGE_ME "$f" && { say "PROBLEM: $f still contains CHANGE_ME" >&2; bad=1; }
  m=$(ls -l "$f" | cut -c1-10); [ "$m" = "-rw-------" ] || { say "PROBLEM: $f is not private ($m)" >&2; bad=1; }
done
val() { grep "^$2=" "$1" | head -1 | cut -d= -f2-; }
if [ -f "$IS" ] && [ -f "$IP" ]; then [ "$(val "$IS" DB_PASSWORD)" = "$(val "$IP" POSTGRES_PASSWORD)" ] || { say "PROBLEM: the two Immich passwords differ" >&2; bad=1; }; fi
if [ -f "$NS" ] && [ -f "$NP" ]; then [ "$(val "$NS" POSTGRES_PASSWORD)" = "$(val "$NP" POSTGRES_PASSWORD)" ] || { say "PROBLEM: the two Nextcloud database passwords differ" >&2; bad=1; }; fi
[ "$bad" = 0 ] || exit 1

rule
say "Done. Created $(( ${#summary[@]} )) secret(s); every file is private (mode 600) and the matching pairs agree."
rule
for l in "${summary[@]}"; do IFS='|' read -r what src where <<<"$l"; printf '  %-38s %-10s %s\n' "$what" "($src)" "$where"; done
if [ "${#reveal[@]}" -gt 0 ]; then
  say ""
  if [ "$show" = 1 ]; then
    say "  GENERATED PASSWORDS. This is the only time they are shown on screen."
    say "  Copy them into a password manager now."
    say ""
    for l in "${reveal[@]}"; do IFS='|' read -r what pw where <<<"$l"; printf '    %s\n      %s\n\n' "$what" "$pw"; done
  else
    say "  Passwords were generated but NOT printed (no person at a terminal, so they stay out of logs and chat)."
    say "  To read them yourself, on the server:   grep -H PASSWORD ~/homeserver/appdata/*/*.env"
    say "  and copy them into a password manager."
  fi
  say "  They are also stored in the files above. Anyone who can read your home folder as you can read them."
fi
say ""
say "Do not change a database password later by editing the file: the database keeps the old one and the service stops working."
