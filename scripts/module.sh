#!/usr/bin/env bash
# What this server can do (modules), what is installed of each, and which ones to install. Design: docs/WIZARD_PLAN.md
#   scripts/module.sh list                  every module: what it is, what it needs
#   scripts/module.sh status [--sizes]      what is installed and running, per module (read-only; --sizes also measures the data, which can be slow)
#   scripts/module.sh adopt [ID...] [--dry-run] [--refresh]   write a receipt for each module that is installed but has none (a server set up by hand or the README
#                                           way); with ids, only those; --refresh rewrites receipts that exist (bootstrap.sh does, for what it installed)
#   scripts/module.sh receipt ID            print a module's receipt
#   scripts/module.sh select ID... | all    choose which container modules bootstrap.sh installs next (writes the wizard's settings layer)
#   scripts/module.sh select --clear        forget the choice: back to every module
#   options: --dry-run (select, adopt: show, change nothing)   --units DIR (the units in git)   --installed DIR (where units are installed)
# Nothing here installs or removes anything. A receipt records what is there now, so that removing a module later touches only what the receipt names.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; }
case "${1:-}" in -h|--help) usage; exit 0 ;; list|status|adopt|receipt|select) cmd="$1"; shift ;; "") usage; exit 2 ;; *) echo "unknown command: $1 (try --help)" >&2; exit 2 ;; esac
qdir="$here/../quadlet"; udir="$HOME/.config/containers/systemd"; dry=0; sizes=0; source_word=inferred; clear=0; refresh=0; ids=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;; --sizes) sizes=1 ;; --clear) clear=1 ;; --refresh) refresh=1 ;; --units) qdir="$2"; shift ;; --installed) udir="$2"; shift ;; --source) source_word="$2"; shift ;;
    -*) echo "unknown option: $1 (try --help)" >&2; exit 2 ;; *) ids+=("$1") ;;
  esac; shift
done
# shellcheck source=../lib/config.sh
. "$here/../lib/config.sh" && hs_config_load services || exit 1
# shellcheck source=../lib/render.sh
. "$here/../lib/render.sh"
# shellcheck source=../lib/modules.sh
. "$here/../lib/modules.sh"

all_ids="$(hs_mod_ids)"
[ -n "$all_ids" ] || { echo "modules: no modules found in $HS_MODULES_DIR" >&2; exit 1; }
for id in $all_ids; do hs_mod_read "$id" >/dev/null || exit 1; done     # a broken manifest stops everything, with its file and line

human_size() { du -sh "$1" 2>/dev/null | cut -f1; }

case "$cmd" in
list)
  for id in $all_ids; do
    hs_mod_read "$id"
    printf '%-11s %s\n' "$id" "$MOD_TITLE"; printf '%-11s %s\n' "" "$MOD_SUMMARY"
    printf '%-11s about %s MB of memory; %s%s\n\n' "" "$MOD_RAM_MB" "$MOD_DISK_NOTE" "${MOD_REQUIRES:+; needs: $MOD_REQUIRES}"
  done ;;

status)
  active="$(hs_mod_active "$qdir" "$SERVICES_ENABLED $(hs_optional_units "$here/.." | tr '\n' ' ')" | tr '\n' ' ')"
  echo "Modules on this server"
  printf '  %-11s %-10s %-10s %s\n' "module" "state" "receipt" "what it is"
  for id in $all_ids; do
    hs_mod_read "$id"; st="$(hs_mod_state "$qdir" "$udir" "$id")"; rc="$(hs_receipt_get "$id" SOURCE)"; [ -n "$rc" ] || rc="-"
    printf '  %-11s %-10s %-10s %s\n' "$id" "$st" "$rc" "$MOD_TITLE"
    if [ "$MOD_KIND" = container ]; then
      for u in $MOD_UNITS; do
        if [ ! -f "$udir/$u.container" ]; then [ "$st" = absent ] || echo "              $u: not installed"
        elif ! _hs_active "$u.service"; then [ "$st" = running ] || echo "              $u: installed but not running"; fi
      done
      case " $active " in *" $id "*) ;; *) [ "$st" = absent ] || echo "              installed, but not in SERVICES_ENABLED: bootstrap.sh will not keep it up to date" ;; esac
      if [ "$sizes" = 1 ]; then for f in $MOD_FOLDERS; do [ -e "$HOME/homeserver/$f" ] && echo "              data: $HOME/homeserver/$f  $(human_size "$HOME/homeserver/$f")"; done; fi
    elif [ "$st" = found ]; then echo "              the package is installed, but nothing was set up by this project"
    fi
  done
  echo; echo "Installing next (SERVICES_ENABLED): $SERVICES_ENABLED"
  echo "Change it with: scripts/module.sh select <module> ...   Record what is installed with: scripts/module.sh adopt" ;;

adopt)
  n=0
  for id in $all_ids; do
    hs_mod_read "$id"; st="$(hs_mod_state "$qdir" "$udir" "$id")"
    case "$st" in absent|found) continue ;; esac
    if [ "${#ids[@]}" -gt 0 ]; then case " ${ids[*]} " in *" $id "*) ;; *) continue ;; esac; fi
    if [ "$refresh" = 0 ] && [ -f "$(hs_receipt_dir)/$id.receipt" ]; then printf '  %-11s already has a receipt (%s)\n' "$id" "$(hs_receipt_get "$id" SOURCE)"; continue; fi
    n=$((n+1))
    if [ "$dry" = 1 ]; then printf '  %-11s would record a receipt (%s):\n' "$id" "$source_word"; hs_receipt_body "$qdir" "$udir" "$id" "$source_word" | sed 's/^/                /'
    else r="$(hs_receipt_write "$qdir" "$udir" "$id" "$source_word")"; printf '  %-11s receipt %s (%s)\n' "$id" "$r" "$source_word"; fi
  done
  [ "$n" -gt 0 ] || echo "  nothing to record"
  [ "$dry" = 0 ] || echo "(dry run: nothing was written)" ;;

receipt)
  [ "${#ids[@]}" = 1 ] || { echo "usage: module.sh receipt ID" >&2; exit 2; }
  f="$(hs_receipt_dir)/${ids[0]}.receipt"; [ -f "$f" ] || { echo "no receipt for ${ids[0]} (see: scripts/module.sh adopt)" >&2; exit 1; }
  cat "$f" ;;

select)
  wfile="$HS_CFG_WIZARD_DIR/services.conf"
  if [ "$clear" = 1 ]; then
    if [ "$dry" = 1 ]; then echo "would remove $wfile (every module again)"; else rm -f "$wfile"; echo "Back to every module (removed $wfile)."; fi; exit 0
  fi
  [ "${#ids[@]}" -gt 0 ] || { echo "usage: module.sh select ID... | all   (ids: $(echo $all_ids))" >&2; exit 2; }
  chosen=" "; sysnote=""
  for id in "${ids[@]}"; do
    if [ "$id" = all ]; then for a in $all_ids; do chosen="$chosen$a "; done; continue; fi
    hs_mod_read "$id" >/dev/null || exit 1; chosen="$chosen$id "
  done
  # a module needs the ones it requires: add them (if one is a system module it is only a reminder)
  changed=1; while [ "$changed" = 1 ]; do changed=0
    for id in $chosen; do hs_mod_read "$id"; for r in $MOD_REQUIRES; do case "$chosen" in *" $r "*) ;; *) chosen="$chosen$r "; changed=1; echo "  $id needs $r: added" ;; esac; done; done
  done
  words=""
  for id in $all_ids; do
    case "$chosen" in *" $id "*) ;; *) continue ;; esac
    hs_mod_read "$id"
    if [ "$MOD_KIND" = container ]; then words="$words $MOD_UNITS"; else sysnote="$sysnote $id"; fi
  done
  words="${words# }"
  [ -n "$words" ] || { echo "None of those is a container module, so there is nothing for bootstrap.sh to install:$sysnote (those are installed by their own scripts)." >&2; exit 1; }
  default="$(sed -n 's/^SERVICES_ENABLED="\(.*\)".*/\1/p' "$here/../config/services.example.conf" | head -1)"
  echo "bootstrap.sh will install: $(for id in $all_ids; do case "$chosen" in *" $id "*) hs_mod_read "$id"; [ "$MOD_KIND" = container ] && printf '%s ' "$id" ;; esac; done)"
  echo "  services: $words"
  [ -z "$sysnote" ] || echo "  not installed by bootstrap.sh (their own scripts do that):$sysnote"
  if [ "$dry" = 1 ]; then echo "(dry run: nothing was written)"; exit 0; fi
  if [ "$words" = "$default" ]; then rm -f "$wfile"; echo "That is every module, the default: no choice is stored."
  else mkdir -p "$HS_CFG_WIZARD_DIR"; printf '# Written by scripts/module.sh select. This layer belongs to the wizard: delete it with  scripts/module.sh select --clear\nSERVICES_ENABLED="%s"\n' "$words" > "$wfile.new" && mv "$wfile.new" "$wfile"
    . "$here/../lib/config.sh"; hs_config_load services >/dev/null || { echo "That choice does not load: $wfile" >&2; exit 1; }; echo "Saved in $wfile"; fi
  echo "Now run scripts/bootstrap.sh to install it." ;;
esac
