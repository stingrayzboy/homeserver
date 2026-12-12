#!/usr/bin/env bash
# What this server can do (modules), what is installed of each, and adding or removing them. Design: docs/WIZARD_PLAN.md
#   scripts/module.sh list                  every module: what it is, what it needs
#   scripts/module.sh status [--sizes]      what is installed and running, per module (read-only; --sizes also measures the data, which can be slow)
#   scripts/module.sh adopt [ID...] [--dry-run] [--refresh]   record a receipt for each module that is installed but has none (a server set up by hand or the
#                                           README way); --refresh rewrites receipts that exist
#   scripts/module.sh receipt ID            print a module's receipt
#   scripts/module.sh select ID... | all    choose which container modules bootstrap.sh installs next (the wizard's settings layer); --clear forgets the choice
#   scripts/module.sh install ID... [-- bootstrap options]   add modules to the installed ones and run bootstrap.sh
#   scripts/module.sh repair [ID...] [-- bootstrap options]  install again what is missing or stopped of the installed modules (nothing is removed)
#   scripts/module.sh remove ID... | --all  take modules off the server (see below)
#
# remove: shows the plan first, always. By default the module's DATA IS KEPT (photos, databases, passwords, your settings files). Options:
#   --delete-data           also delete its data. Needs a typed confirmation (--confirm-delete ID, or typing the name when asked)
#   --copy-to DIR           with --delete-data: copy the data to DIR first, and stop if the copy is not complete
#   --yes                   do not ask "remove it?" (the data deletion is still confirmed separately)
#   --dry-run               show the plan and change nothing
#   --all                   every installed container module, the ones that need others first
#   --forget                with --all: also forget the receipts and the wizard's choice, so nothing of this tooling's record is left
# It stops and removes the module's containers, its generated drop-ins, unit files, its images and old image layers (an image another installed module uses is
# kept), its networks and configuration copies, and takes it out of the wizard's choice. It never touches anything outside what the module's manifest names,
# never follows a link or crosses a mount point, never removes a module another installed module needs, and never stops anything that is not part of it.
# If it is interrupted, run it again: every step is safe to repeat. Options may come anywhere; "--" starts the options for bootstrap.sh.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; }
case "${1:-}" in -h|--help) usage; exit 0 ;; list|status|adopt|receipt|select|install|repair|remove) cmd="$1"; shift ;; "") usage; exit 2 ;; *) echo "unknown command: $1 (try --help)" >&2; exit 2 ;; esac
qdir="$here/../quadlet"; udir="$HOME/.config/containers/systemd"; dry=0; sizes=0; source_word=inferred; clear=0; refresh=0; keep=0; del=0; yes=0; all=0; forget=0
confirm_del=""; copy_to=""; ids=(); pass=()
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; pass=("$@"); break ;;
    --dry-run) dry=1 ;; --sizes) sizes=1 ;; --clear) clear=1 ;; --refresh) refresh=1 ;; --keep-data) keep=1 ;; --delete-data) del=1 ;; --yes) yes=1 ;; --all) all=1 ;; --forget) forget=1 ;; --remove-packages) export LC_REMOVE_PACKAGES=1 ;; --autoremove) export LC_AUTOREMOVE=1 ;;
    --confirm-delete) confirm_del="$confirm_del $2"; shift ;; --copy-to) copy_to="$2"; shift ;; --units) qdir="$2"; shift ;; --installed) udir="$2"; shift ;; --source) source_word="$2"; shift ;;
    -*) echo "unknown option: $1 (try --help)" >&2; exit 2 ;; *) ids+=("$1") ;;
  esac; shift
done
export HS_LC_UNITDIR="$udir"
: "${HS_INSTALLERS:=$here}"   # where the system modules' installer scripts are (tests point this at harmless stand-ins)
# shellcheck source=../lib/config.sh
. "$here/../lib/config.sh" && hs_config_load services || exit 1
# shellcheck source=../lib/render.sh
. "$here/../lib/render.sh"
# shellcheck source=../lib/modules.sh
. "$here/../lib/modules.sh"
# shellcheck source=../lib/lifecycle.sh
. "$here/../lib/lifecycle.sh"

all_ids="$(hs_mod_ids)"
[ -n "$all_ids" ] || { echo "modules: no modules found in $HS_MODULES_DIR" >&2; exit 1; }
for id in $all_ids; do hs_mod_read "$id" >/dev/null || exit 1; done     # a broken manifest stops everything, with its file and line
human_size() { du -sh "$1" 2>/dev/null | cut -f1; }
in_words() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }
default_services() { sed -n 's/^SERVICES_ENABLED="\(.*\)".*/\1/p' "$here/../config/services.example.conf" | head -1; }
installed_container_ids() { local i; for i in $all_ids; do hs_mod_read "$i"; [ "$MOD_KIND" = container ] || continue; [ "$(hs_mod_state "$qdir" "$udir" "$i")" = absent ] || printf '%s ' "$i"; done; }

# choose ID...: work out the chosen modules (adding what they require) and the services: sets chosen, words and sysnote
choose() {
  local id a r changed
  chosen=" "; sysnote=""; words=""
  for id in "$@"; do
    if [ "$id" = all ]; then for a in $all_ids; do chosen="$chosen$a "; done; continue; fi
    hs_mod_read "$id" >/dev/null || exit 1; chosen="$chosen$id "
  done
  changed=1; while [ "$changed" = 1 ]; do changed=0
    for id in $chosen; do hs_mod_read "$id"; for r in $MOD_REQUIRES; do case "$chosen" in *" $r "*) ;; *) chosen="$chosen$r "; changed=1; echo "  $id needs $r: added" ;; esac; done; done
  done
  for id in $all_ids; do
    case "$chosen" in *" $id "*) ;; *) continue ;; esac
    hs_mod_read "$id"; if [ "$MOD_KIND" = container ]; then words="$words $MOD_UNITS"; else sysnote="$sysnote $id"; fi
  done
  words="${words# }"
  # units the hardware step said to leave out: only ones a module declares optional can be dropped
  if [ -n "${HS_DROP_UNITS:-}" ]; then
    local kept="" u o
    for u in $words; do
      o=0; for id in $all_ids; do hs_mod_read "$id"; case " $MOD_OPTIONAL_UNITS " in *" $u "*) case " $HS_DROP_UNITS " in *" $u "*) o=1 ;; esac ;; esac; done
      [ "$o" = 1 ] || kept="$kept $u"
    done
    words="${kept# }"
  fi
}
# store_choice: write the wizard's layer for $words (nothing when it is the default); refuses to pretend if the person's own files decide
store_choice() {
  local wfile="$HS_CFG_WIZARD_DIR/services.conf"
  case "$HS_CFG_SRC_SERVICES_ENABLED" in default|wizard) ;; *) echo "SERVICES_ENABLED is set in your own settings (${HS_CFG_FILE_SERVICES_ENABLED:-the environment}), which win over the wizard's choice: change it there" >&2; return 1 ;; esac
  if [ "$words" = "$(default_services)" ]; then hs_wizard_unset services SERVICES_ENABLED; echo "That is every module, the default: no choice is stored."
  else hs_wizard_set services SERVICES_ENABLED "$words"; hs_config_load services >/dev/null || { echo "That choice does not load: $wfile" >&2; return 1; }; echo "Saved in $wfile"; fi
}
show_choice() { echo "bootstrap.sh will install: $(for id in $all_ids; do case "$chosen" in *" $id "*) hs_mod_read "$id"; [ "$MOD_KIND" = container ] && printf '%s ' "$id" ;; esac; done)"; echo "  services: $words"
  [ -z "$sysnote" ] || echo "  not installed by bootstrap.sh (their own scripts do that):$sysnote"; }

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
  for id in $(hs_lc_interrupted); do echo; echo "A removal of $id was interrupted. Run  scripts/module.sh remove $id  again to finish it."; done
  echo; if [ -n "$SERVICES_ENABLED" ]; then echo "Installing next (SERVICES_ENABLED): $SERVICES_ENABLED"; else echo "Installing next (SERVICES_ENABLED): nothing"; fi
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
  choose "${ids[@]}"
  [ -n "$words" ] || { echo "None of those is a container module, so there is nothing for bootstrap.sh to install:$sysnote (those are installed by their own scripts)." >&2; exit 1; }
  show_choice
  if [ "$dry" = 1 ]; then echo "(dry run: nothing was written)"; exit 0; fi
  store_choice || exit 1
  echo "Now run scripts/bootstrap.sh to install it." ;;

install|repair)
  if [ "$cmd" = repair ] && [ "${#ids[@]}" = 0 ]; then
    for id in $all_ids; do hs_mod_read "$id"; [ "$MOD_KIND" = container ] || continue; case "$(hs_mod_state "$qdir" "$udir" "$id")" in partial|stopped) ids+=("$id") ;; esac; done
    [ "${#ids[@]}" -gt 0 ] || { echo "Nothing needs repairing: every installed module is running."; exit 0; }
  fi
  [ "${#ids[@]}" -gt 0 ] || { echo "usage: module.sh install ID... [-- options of the installer]   (ids: $(echo $all_ids))" >&2; exit 2; }
  # system modules (the TV box, shared folders, web console, backups) have an installer script of their own: run it, and record what was already on the machine first
  cont=(); sysids=()
  for id in "${ids[@]}"; do hs_mod_read "$id" >/dev/null || exit 1; if [ "$MOD_KIND" = system ]; then sysids+=("$id"); else cont+=("$id"); fi; done
  if [ "${#sysids[@]}" -gt 0 ]; then
    [ "$cmd" = install ] || { echo "repair works on the container modules; run  module.sh install ${sysids[*]}  again to redo a system module (its installer is safe to repeat)." >&2; exit 1; }
    [ "${#cont[@]}" = 0 ] || [ "${#pass[@]}" = 0 ] || { echo "Options after -- go to one installer: install container and system modules in separate commands." >&2; exit 2; }
    for id in "${sysids[@]}"; do
      hs_mod_read "$id"; inst="$MOD_INSTALLER"
      [ "$id" != remote ] || { echo "remote access (Tailscale) is installed by the next phase of this work, not yet." >&2; exit 1; }
      [ -n "$inst" ] && [ -x "$HS_INSTALLERS/$inst" ] || { echo "$id has no installer script ($inst)." >&2; exit 1; }
      if [ "$dry" = 1 ]; then echo "$id: would run scripts/$inst ${pass[*]:-}"; continue; fi
      rm -f "$HS_CFG_MACHINE_DIR/removed/$id"; mkdir -p "$(hs_receipt_dir)"; pre=""; for pk in $MOD_SYS_PACKAGES; do _hs_pkg_installed "$pk" && pre="$pre $pk"; done
      [ -f "$(hs_receipt_dir)/$id.pre" ] || printf 'PRE_PACKAGES="%s"\n' "${pre# }" > "$(hs_receipt_dir)/$id.pre"
      echo "Installing $id: $MOD_TITLE"
      if "$HS_INSTALLERS/$inst" "${pass[@]}"; then
        [ "$(hs_receipt_get "$id" SOURCE)" = inferred ] || hs_receipt_write "$qdir" "$udir" "$id" installer >/dev/null
        echo "$id is installed."
      else echo "$inst did not finish, so $id is not recorded as installed. Run the command again after reading what it said." >&2; [ -f "$(hs_receipt_dir)/$id.receipt" ] || rm -f "$(hs_receipt_dir)/$id.pre"; exit 1; fi
    done
    [ "${#cont[@]}" -gt 0 ] || exit 0
    ids=("${cont[@]}")
  fi
  # "add" means: what is installed now, plus these. (The default choice is every module, which is not what "install media" on a clean machine means.)
  # shellcheck disable=SC2046
  choose $(installed_container_ids) "${ids[@]}"
  [ -n "$words" ] || { echo "Nothing to install here." >&2; exit 1; }
  show_choice
  if [ "$dry" = 1 ]; then echo "(dry run: nothing was written or installed)"; exit 0; fi
  store_choice || exit 1
  exec "$here/bootstrap.sh" "${pass[@]}" ;;

remove)
  [ "$keep" = 0 ] || [ "$del" = 0 ] || { echo "Choose one: --keep-data (the default) or --delete-data." >&2; exit 2; }
  [ -z "$copy_to" ] || [ "$del" = 1 ] || { echo "--copy-to goes with --delete-data (nothing is deleted otherwise)." >&2; exit 2; }
  [ "$forget" = 0 ] || [ "$all" = 1 ] || { echo "--forget goes with --all." >&2; exit 2; }
  mode=keep; [ "$del" = 0 ] || mode=delete
  targets=""
  if [ "$all" = 1 ]; then
    for id in $(printf '%s\n' $all_ids | sed '1!G;h;$!d'); do
      hs_mod_read "$id"
      case "$(hs_mod_state "$qdir" "$udir" "$id")" in absent) continue ;; found) [ "$MOD_KIND" = system ] && continue ;; esac
      if [ "$id" = remote ]; then echo "remote access (Tailscale) is not removed by this command yet: it needs its own careful steps (the next phase). Left as it is."; continue; fi
      targets="$targets $id"
    done
    [ -n "$targets" ] || echo "No module is installed."
  else
    [ "${#ids[@]}" -gt 0 ] || { echo "usage: module.sh remove ID... | --all   (ids: $(echo $all_ids))" >&2; exit 2; }
    for id in "${ids[@]}"; do
      hs_mod_read "$id" >/dev/null || exit 1
      [ "$id" != remote ] || { echo "remote access (Tailscale) is not removed by this command yet: it needs its own careful steps (the next phase)." >&2; exit 1; }
      targets="$targets $id"
    done
  fi
  targets="${targets# }"
  present=""; for id in $targets; do
    st="$(hs_mod_state "$qdir" "$udir" "$id")"
    if [ -f "$HS_CFG_MACHINE_DIR/removed/$id" ] && [ ! -f "$(hs_lc_marker "$id")" ]; then
      # taken off earlier with its data kept: only a delete request has anything left to do
      if [ "$mode" = delete ]; then present="$present $id"; else echo "$id was taken off earlier and its data was kept (remove it with --delete-data to delete that too)."; fi
    elif [ "$st" = found ] && [ ! -f "$(hs_lc_marker "$id")" ]; then echo "$id: the package is on this server, but nothing was set up by this project, so there is nothing to remove (it is left as it is)."
    elif [ "$st" = absent ] && [ ! -f "$(hs_lc_marker "$id")" ]; then echo "$id is not installed: nothing to remove."; else present="$present $id"; fi
  done
  targets="${present# }"; [ -n "$targets" ] || exit 0
  # a module another installed module needs cannot go while that one stays
  for id in $targets; do
    for other in $all_ids; do
      in_words "$other" "$targets" && continue; hs_mod_read "$other"
      in_words "$id" "$MOD_REQUIRES" || continue
      case "$(hs_mod_state "$qdir" "$udir" "$other")" in absent|found) ;; *) echo "Cannot remove $id: $other needs it and is installed. Remove $other first (or in the same command)." >&2; exit 1 ;; esac
    done
  done
  # record what is there first, so the plan and the check afterwards have something to hold on to
  if [ "$dry" = 0 ]; then for id in $targets; do [ -f "$(hs_receipt_dir)/$id.receipt" ] || { echo "  (recording what is installed of $id first)"; hs_receipt_write "$qdir" "$udir" "$id" inferred >/dev/null; }; done; fi
  echo "THE PLAN ($mode data)"
  for id in $targets; do hs_mod_read "$id"; echo; echo "$id: $MOD_TITLE"; hs_lc_remove "$qdir" "$id" "$mode" 1 || true; done
  echo
  if [ "$dry" = 1 ]; then echo "(dry run: nothing was changed)"; exit 0; fi
  # confirmation
  if [ "$yes" = 0 ]; then
    if [ -t 0 ] && [ -t 1 ]; then printf 'Go ahead and remove: %s ?  [y/N] ' "$targets"; read -r ans || ans=n; case "$ans" in y|Y|yes|YES) ;; *) echo "Nothing was changed."; exit 1 ;; esac
    else echo "Nothing was changed. Run it again with --yes to confirm (it needs a person at a terminal, or --yes)." >&2; exit 1; fi
  fi
  if [ "$mode" = delete ]; then
    for id in $targets; do
      if in_words "$id" "$confirm_del"; then continue; fi
      if [ -t 0 ] && [ -t 1 ]; then printf 'This DELETES the data of %s for good. Type its name (%s) to confirm: ' "$id" "$id"; read -r typed || typed=""; [ "$typed" = "$id" ] || { echo "That is not $id. Nothing was changed." >&2; exit 1; }
      else echo "Deleting the data of $id needs --confirm-delete $id (or typing its name at a terminal). Nothing was changed." >&2; exit 1; fi
    done
  fi
  need_sudo=0; for id in $targets; do hs_mod_read "$id"; [ "$MOD_KIND" = system ] && need_sudo=1; done
  if [ "$need_sudo" = 1 ] && [ "$(id -u)" != 0 ]; then
    echo "Some steps need administrator rights (marked in the plan)."
    sudo -n true 2>/dev/null || sudo -v || { echo "No administrator rights: nothing was changed." >&2; exit 1; }
  fi
  rc=0; LC_COPY_TO="$copy_to"
  for id in $targets; do echo; echo "Removing $id ($mode data)"; hs_mod_read "$id"; hs_lc_remove "$qdir" "$id" "$mode" 0 || rc=1; done
  if [ "$forget" = 1 ] && [ "$rc" = 0 ]; then
    left=""; for id in $all_ids; do hs_mod_read "$id"; case "$(hs_mod_state "$qdir" "$udir" "$id")" in absent|found) ;; *) left="$left $id" ;; esac; done
    if [ -z "$left" ]; then rm -rf "$(hs_receipt_dir)" "$HS_CFG_WIZARD_DIR" "$HS_CFG_MACHINE_DIR/removing"; echo; echo "Forgot the receipts and the wizard's choice: nothing of this tooling's record is left."
    else echo; echo "Kept the receipts: these are still installed:$left"; fi
  fi
  echo; [ "$rc" = 0 ] && echo "Done." || echo "Finished with problems: see LEFT above."
  exit "$rc" ;;
esac
