#!/usr/bin/env bash
# Modules: the things this server can do (modules/<id>/module.conf), and what is installed of each. Source it after lib/config.sh and lib/render.sh.
# Design: docs/WIZARD_PLAN.md. A module is a folder, so adding a service means adding a folder, not editing a script.
#
# A manifest is flat KEY=value, read line by line against a strict pattern and never sourced (like the settings). @HOME@ in a value stands for the home folder.
# Keys: TITLE SUMMARY KIND(container|system) ORDER UNITS REQUIRES RAM_MB DISK_NOTE PORTS FOLDERS HOMELAB SECRETS
#       DATA_PATHS CONFIG_PATHS (relative to the home folder: data is kept unless the person asks to delete it, config copies always go) SHARED_WITH
#       DETECT_FILES DETECT_MARKER("file|text") DETECT_PACKAGES DETECT_COMMANDS SYSTEM_UNITS USER_TIMERS
#       OPTIONAL_UNITS (units of this module the person may leave out: it is not "partial" without them)
#       system modules only: INSTALLER (a script in scripts/), SYS_PACKAGES (apt packages it adds), SYS_FILES (root-owned files it makes: removed with it),
#       SYS_CONFIG (root-owned settings: kept unless the data is deleted too), SYS_USERS (accounts it makes: removed only with the data), USER_UNIT_FILES (in ~/.config/systemd/user),
#       KEEP_PATHS (relative to home: never deleted by removing the module) and KEEP_NOTE (why)
# After hs_mod_read ID each key is a variable MOD_<KEY>. Works in the Bash 3.2 that macOS ships (drift.sh uses it there).

HS_MOD_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${HS_MODULES_DIR:=$HS_MOD_LIB_DIR/../modules}"
: "${HS_CFG_MACHINE_DIR:=$HOME/.config/homeserver}"
: "${HS_LC_SYSROOT:=}"   # tests point this at a pretend root for the machine's own files (/etc, /usr/local); on a real machine it is empty
_HS_MOD_KEYS=" TITLE SUMMARY KIND ORDER UNITS REQUIRES RAM_MB DISK_NOTE PORTS FOLDERS HOMELAB SECRETS DATA_PATHS CONFIG_PATHS SHARED_WITH DETECT_FILES DETECT_MARKER DETECT_PACKAGES DETECT_COMMANDS SYSTEM_UNITS USER_TIMERS OPTIONAL_UNITS INSTALLER SYS_PACKAGES SYS_FILES SYS_CONFIG SYS_USERS USER_UNIT_FILES KEEP_PATHS KEEP_NOTE "
_HS_MOD_LINE_RE='^([A-Z][A-Z0-9_]*)="([^"$`\\]*)"[[:space:]]*(#.*)?$|^([A-Z][A-Z0-9_]*)=([A-Za-z0-9._/:@%+,=~-]*)[[:space:]]*(#.*)?$'

# hs_mod_ids: the module ids, in display order (ORDER, then name)
hs_mod_ids() {
  local d id ord
  for d in "$HS_MODULES_DIR"/*/; do
    [ -f "${d}module.conf" ] || continue; id="$(basename "$d")"
    ord="$(sed -n 's/^ORDER=\([0-9]*\).*/\1/p' "${d}module.conf" | head -1)"; printf '%05d %s\n' "${ord:-99999}" "$id"
  done | sort | awk '{print $2}'
}

# hs_mod_read ID: load a manifest into MOD_* variables; returns 1 and says what is wrong if it is not valid
hs_mod_read() {
  local id="$1" f="$HS_MODULES_DIR/$1/module.conf" line n=0 key val k bad=0
  [ -f "$f" ] || { echo "modules: no module called \"$id\" (known: $(hs_mod_ids | tr '\n' ' '))" >&2; return 1; }
  for k in $_HS_MOD_KEYS; do printf -v "MOD_$k" '%s' ""; done
  MOD_ID="$id"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1))
    [[ $line =~ ^[[:space:]]*$ ]] && continue
    [[ $line =~ ^[[:space:]]*# ]] && continue
    if ! [[ $line =~ $_HS_MOD_LINE_RE ]]; then echo "modules: $f:$n: not a setting: expected KEY=\"value\"" >&2; bad=1; continue; fi
    if [ -n "${BASH_REMATCH[1]}" ]; then key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"; else key="${BASH_REMATCH[4]}"; val="${BASH_REMATCH[5]}"; fi
    case "$_HS_MOD_KEYS" in *" $key "*) ;; *) echo "modules: $f:$n: unknown key $key" >&2; bad=1; continue ;; esac
    val="${val//@HOME@/$HOME}"
    printf -v "MOD_$key" '%s' "$val"
  done < "$f"
  case "$MOD_KIND" in container|system) ;; *) echo "modules: $f: KIND must be container or system" >&2; bad=1 ;; esac
  [ -n "$MOD_TITLE" ] && [ -n "$MOD_SUMMARY" ] || { echo "modules: $f: TITLE and SUMMARY are required (they are what the person reads)" >&2; bad=1; }
  return $bad
}

# hs_mod_units QDIR ID: every unit of a container module: its own and the ones they Require= (their database, their cache), one per line
hs_mod_units() { hs_mod_read "$2" >/dev/null 2>&1 || return 1; hs_services_closure "$1" "$MOD_UNITS"; }

# hs_mod_for_unit QDIR UNIT: the module a unit belongs to (empty if none)
hs_mod_for_unit() {
  local qdir="$1" unit="$2" id
  for id in $(hs_mod_ids); do hs_mod_units "$qdir" "$id" | grep -qx -- "$unit" && { echo "$id"; return 0; }; done
  return 1
}

# hs_mod_active QDIR "WORDS": the container modules that have at least one unit among WORDS and what they Require (one id per line, in display order)
hs_mod_active() {
  local qdir="$1" words="$2" id units u
  units="$(hs_services_closure "$qdir" "$words")"
  for id in $(hs_mod_ids); do
    hs_mod_read "$id" >/dev/null 2>&1 || continue; [ "$MOD_KIND" = container ] || continue
    for u in $(hs_mod_units "$qdir" "$id"); do printf '%s\n' "$units" | grep -qx -- "$u" && { echo "$id"; break; }; done
  done
}

# hs_unit_networks QDIR UNITS...: the .network files those units need (Network=NAME.network), one per line, each once
hs_unit_networks() {
  local qdir="$1" u n; shift
  for u in "$@"; do [ -f "$qdir/$u.container" ] && sed -n 's/^Network=\(.*\.network\)$/\1/p' "$qdir/$u.container"; done | sort -u
}

# ---- what is installed (reality) ---------------------------------------------------------------------------------------

_hs_pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
_hs_active() { systemctl --user is-active --quiet "$1" 2>/dev/null; }

# hs_mod_state QDIR UNITDIR ID: one word on stdout: running | stopped | partial | installed | found | absent
#   container modules: running (all their top-level units are active), stopped (installed, none active), partial (some missing or some stopped)
#   system modules: installed (our files or marker are there), found (the package is there but nothing of ours), absent
hs_mod_state() {
  local qdir="$1" udir="$2" id="$3" u have=0 want=0 act=0 f p marker mfile mtext hit=0
  hs_mod_read "$id" >/dev/null 2>&1 || { echo absent; return 1; }
  if [ "$MOD_KIND" = container ]; then
    for u in $MOD_UNITS; do
      # an optional unit the person chose not to have (the memory-hungry photo recognition on a small machine) is not a missing one
      [ -f "$udir/$u.container" ] || { case " $MOD_OPTIONAL_UNITS " in *" $u "*) continue ;; esac; }
      want=$((want+1)); if [ -f "$udir/$u.container" ]; then have=$((have+1)); _hs_active "$u.service" && act=$((act+1)); fi
    done
    if [ "$have" = 0 ]; then echo absent; elif [ "$have" -lt "$want" ]; then echo partial; elif [ "$act" = "$want" ]; then echo running; elif [ "$act" = 0 ]; then echo stopped; else echo partial; fi
    return 0
  fi
  # a module taken off on purpose (its settings were kept) is not "installed" just because those settings are still there
  if [ ! -f "$HS_CFG_MACHINE_DIR/removed/$id" ]; then
  for f in $MOD_DETECT_FILES; do [ -e "$HS_LC_SYSROOT$f" ] && hit=1; done
  if [ -n "$MOD_DETECT_MARKER" ]; then mfile="${MOD_DETECT_MARKER%%|*}"; mtext="${MOD_DETECT_MARKER#*|}"; [ -f "$HS_LC_SYSROOT$mfile" ] && grep -qF -- "$mtext" "$HS_LC_SYSROOT$mfile" 2>/dev/null && hit=1; fi
  fi
  for f in $MOD_USER_TIMERS; do [ -f "$HOME/.config/systemd/user/$f" ] && hit=1; done
  if [ "$hit" = 1 ]; then echo installed; return 0; fi
  for p in $MOD_DETECT_PACKAGES; do _hs_pkg_installed "$p" && hit=1; done
  for p in $MOD_DETECT_COMMANDS; do command -v "$p" >/dev/null 2>&1 && hit=1; done
  if [ "$hit" = 1 ]; then echo found; else echo absent; fi
}

# ---- receipts: what is installed, as a file ----------------------------------------------------------------------------

hs_receipt_dir() { printf '%s' "${HS_CFG_MACHINE_DIR}/receipts"; }

# hs_receipt_body QDIR UNITDIR ID SOURCE: the receipt text for what is installed now (no time stamp, so two runs can be compared)
hs_receipt_body() {
  local qdir="$1" udir="$2" id="$3" source="$4" u f units="" dropins="" images="" nets="" folders="" lab="" secrets="" pk="" pkgs="" sysf="" timers="" n
  hs_mod_read "$id" >/dev/null 2>&1 || return 1
  if [ "$MOD_KIND" = container ]; then
    for u in $(hs_mod_units "$qdir" "$id"); do
      [ -f "$udir/$u.container" ] || continue; units="$units $u"
      f="$udir/$u.container.d/50-config.conf"; if [ -f "$f" ] && head -1 "$f" | grep -qF "# Generated by scripts/render-units.sh"; then dropins="$dropins $f"; fi
      images="$images $(sed -n 's/^Image=//p' "$udir/$u.container")"
    done
    for n in $(hs_unit_networks "$udir" $units); do nets="$nets ${n%.network}"; done
    for f in $MOD_FOLDERS; do [ -e "$HOME/homeserver/$f" ] && folders="$folders $HOME/homeserver/$f"; done
    for f in $MOD_HOMELAB; do [ -e "$HOME/homelab/$f" ] && lab="$lab $HOME/homelab/$f"; done
    for f in $MOD_SECRETS; do
      case "$f" in immich) secrets="$secrets $HOME/homeserver/appdata/immich/server.env $HOME/homeserver/appdata/immich/postgres.env" ;;
        nextcloud) secrets="$secrets $HOME/homeserver/appdata/nextcloud/server.env $HOME/homeserver/appdata/nextcloud/postgres.env" ;;
        grafana) secrets="$secrets $HOME/homeserver/appdata/grafana/grafana.env" ;; esac
    done
  else
    for f in $MOD_DETECT_FILES; do [ -e "$HS_LC_SYSROOT$f" ] && sysf="$sysf $f"; done
    for f in $MOD_USER_TIMERS; do [ -f "$HOME/.config/systemd/user/$f" ] && timers="$timers $f"; done
  fi
  for pk in $MOD_DETECT_PACKAGES $MOD_SYS_PACKAGES; do case " $pkgs " in *" $pk "*) continue ;; esac; _hs_pkg_installed "$pk" && pkgs="$pkgs $pk"; done
  printf 'MODULE=%s\nSOURCE=%s\n' "$id" "$source"
  printf 'UNITS="%s"\nDROPINS="%s"\nIMAGES="%s"\nNETWORKS="%s"\n' "${units# }" "${dropins# }" "$(printf '%s\n' $images | sort -u | tr '\n' ' ' | sed 's/ $//')" "${nets# }"
  printf 'FOLDERS="%s"\nHOMELAB_FOLDERS="%s"\nSECRET_FILES="%s"\n' "${folders# }" "${lab# }" "${secrets# }"
  printf 'SYSTEM_FILES="%s"\nUSER_TIMERS="%s"\nPACKAGES_PRESENT="%s"\n' "${sysf# }" "${timers# }" "${pkgs# }"
  # what an inferred receipt cannot prove: whether a package was put there by this project or by the owner (removal asks before touching these)
  # an installer receipt knows which packages were already there before it ran (the .pre file) and so which ones it added; anything else is unproven
  local pre="" added="" unproven=""
  if [ "$source" = installer ] && [ -f "$(hs_receipt_dir)/$id.pre" ]; then
    pre="$(sed -n 's/^PRE_PACKAGES="\(.*\)"/\1/p' "$(hs_receipt_dir)/$id.pre" | head -1)"
    for pk in $pkgs; do case " $pre " in *" $pk "*) ;; *) added="$added $pk" ;; esac; done
  else unproven="${pkgs# }"; fi
  printf 'PACKAGES_BEFORE="%s"\nPACKAGES_ADDED="%s"\nPACKAGES_UNPROVEN="%s"\n' "$pre" "${added# }" "$unproven"
}

# hs_receipt_write QDIR UNITDIR ID SOURCE: write the receipt unless the facts are unchanged; prints "written", "unchanged" or fails
hs_receipt_write() {
  local d f body old; d="$(hs_receipt_dir)"; f="$d/$3.receipt"
  body="$(hs_receipt_body "$1" "$2" "$3" "$4")" || return 1
  if [ -f "$f" ]; then old="$(grep -v '^RECORDED_AT=' "$f")"; if [ "$old" = "$body" ]; then echo unchanged; return 0; fi; fi
  mkdir -p "$d"; { printf '%s\n' "$body"; printf 'RECORDED_AT=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; } > "$f.new" && chmod 644 "$f.new" && mv "$f.new" "$f"; echo written
}

# hs_receipt_get ID KEY: one value from a receipt (empty if there is none)
hs_receipt_get() { local f; f="$(hs_receipt_dir)/$1.receipt"; if [ -f "$f" ]; then sed -n "s/^$2=\"\{0,1\}\(.*[^\"]\)\"\{0,1\}\$/\1/p" "$f" | head -1; fi; return 0; }
