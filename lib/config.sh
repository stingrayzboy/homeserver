#!/usr/bin/env bash
# The settings loader. Source it from a script, then call:   hs_config_load storage backup      (or no arguments: every group)
#
# Settings live in plain KEY=value files that Bash reads itself: no parser to install, and a file is NEVER sourced or eval'ed, so a line in it can
# not run a command. Each line is checked against a strict pattern first; nothing is assigned unless every line of every file is valid.
# docs/PLATFORM_PLAN.md is the design. The rules in short:
#   - a line is blank, a # comment, or KEY=value (KEY: capitals, digits, _). A value is bare (letters, digits and . _ / : @ % + , = ~ -) or in
#     double quotes with no ", $, backtick or backslash inside. A leading $HOME/ or ~/ becomes the home folder; nothing else is expanded.
#   - config/<group>.example.conf holds the defaults AND is the schema: a key that is not there is refused (it catches typos), and the comment at
#     the end of each line names the key's type: str int bool path size duration calendar addr target hostname percent cpus port promdur, "enum a|b|c", or list.
#     A key whose default is empty is optional (it may be set to empty); so is one whose comment ends in the word optional (for example
#     "# size optional": the default is a limit, and an empty value means no limit).
#   - keys that look like secrets (PASSWORD SECRET TOKEN KEY CREDENTIAL) are refused unless they end in _FILE, _PATH or _DIR.
# Later wins, in this order:  the example file (defaults)  <  the wizard's answers (~/.config/homeserver/wizard/<group>.conf: written and deleted by
# scripts/module.sh, never by hand)  <  ~/.config/homeserver/<group>.conf  <  config/local/<group>.conf  <  the environment.
# After a load each setting is an ordinary shell variable (not exported), plus HS_CFG_SRC_<KEY> (default|machine|checkout|environment) and
# HS_CFG_FILE_<KEY> (the file it came from). The layer names are default, wizard, machine, checkout and environment. Errors go to stderr as "config: file:line: what is wrong" and hs_config_load returns 1.
# Works in the Bash 3.2 that macOS ships: no arrays of arrays, no mapfile, no case-changing expansions.

HS_CFG_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${HS_CFG_DEFAULTS_DIR:=$HS_CFG_LIB_DIR/../config}"      # where the *.example.conf files are (tests point it elsewhere)
: "${HS_CFG_MACHINE_DIR:=$HOME/.config/homeserver}"        # this machine's settings, outside the checkout
: "${HS_CFG_WIZARD_DIR:=$HS_CFG_MACHINE_DIR/wizard}"        # the wizard's answers: its own layer, so removing a module never edits the person's files
: "${HS_CFG_LOCAL_DIR:=$HS_CFG_DEFAULTS_DIR/local}"        # this checkout's settings (gitignored)
: "${HS_CFG_GROUPS:=host storage backup services network monitoring}"

HS_CFG_ERRORS=""; HS_CFG_WARNINGS=""; HS_CFG_ASSIGNED=" "; HS_CFG_KEYS=""
_HS_CFG_TAB=$'\037'; _HS_CFG_NL="
"

# one line: KEY=value, optionally followed by a comment. Group 2 is the raw value, group 4 the comment text.
_HS_CFG_LINE_RE='^([A-Z][A-Z0-9_]*)=("[^"$`\\]*"|"\$HOME/[^"$`\\]*"|\$HOME/[A-Za-z0-9._/:@%+,=~-]*|[A-Za-z0-9._/:@%+,=~-]*)[[:space:]]*(#[[:space:]]*(.*))?$'

_hs_cfg_err()  { HS_CFG_ERRORS="$HS_CFG_ERRORS$1${_HS_CFG_NL}"; }
_hs_cfg_warn() { HS_CFG_WARNINGS="$HS_CFG_WARNINGS$1${_HS_CFG_NL}"; }

# _hs_cfg_type_ok TYPE EXTRA VALUE: returns 0 when VALUE is a good TYPE; sets _HS_CFG_WHY otherwise
_hs_cfg_type_ok() {
  local t="$1" x="$2" v="$3" a b c d o w; _HS_CFG_WHY=""
  case "$t" in
    str) return 0 ;;
    int) [[ $v =~ ^[0-9]+$ ]] && return 0; _HS_CFG_WHY="must be a whole number" ;;
    bool) [ "$v" = yes ] || [ "$v" = no ] && return 0; _HS_CFG_WHY="must be yes or no" ;;
    path) case "$v" in /*) [[ $v =~ ^[^[:cntrl:]]+$ ]] && return 0 ;; esac; _HS_CFG_WHY="must be an absolute path (starts with /, ~/ or \$HOME/)" ;;
    size) [[ $v =~ ^[0-9]+[kmgKMG]$ ]] && return 0; _HS_CFG_WHY="must be a size such as 384m or 1g" ;;
    duration) [[ $v =~ ^[0-9]+(s|sec|m|min|h|d|w)$ ]] && return 0; _HS_CFG_WHY="must be a duration such as 30d, 720h or 10min" ;;
    percent) [[ $v =~ ^[0-9]{1,3}%$ ]] && [ "$((10#${v%\%}))" -le 100 ] && return 0; _HS_CFG_WHY="must be a percentage from 0% to 100%, such as 10%" ;;
    cpus) [[ $v =~ ^[0-9]+(\.[0-9]+)?$ ]] && [ "$(awk -v x="$v" 'BEGIN { print (x > 0) }')" = 1 ] && return 0; _HS_CFG_WHY="must be a number of CPUs above 0, such as 2 or 0.5" ;;
    port) [[ $v =~ ^[0-9]+$ ]] && [ "$((10#$v))" -ge 1 ] && [ "$((10#$v))" -le 65535 ] && return 0; _HS_CFG_WHY="must be a port number from 1 to 65535" ;;
    promdur) [[ $v =~ ^[0-9]+(s|m|h|d|w|y)$ ]] && [ "$((10#${v%[smhdwy]}))" -ge 1 ] && return 0; _HS_CFG_WHY="must be a duration Prometheus and Loki understand: a number and s, m, h, d, w or y, such as 15s, 30d or 720h" ;;
    hostname) [[ $v =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] && return 0; _HS_CFG_WHY="must be a host name (letters, digits, dots, hyphens)" ;;
    target) [[ $v =~ ^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$ ]] && return 0; _HS_CFG_WHY="must look like user@address" ;;
    addr)
      if [[ $v =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
        a=${BASH_REMATCH[1]}; b=${BASH_REMATCH[2]}; c=${BASH_REMATCH[3]}; d=${BASH_REMATCH[4]}
        [ $((10#$a)) -le 255 ] && [ $((10#$b)) -le 255 ] && [ $((10#$c)) -le 255 ] && [ $((10#$d)) -le 255 ] && return 0
      fi; _HS_CFG_WHY="must be an IPv4 address such as 192.168.1.50" ;;
    calendar)
      if [[ $v =~ ^[A-Za-z0-9\ *:,./-]+$ ]]; then
        if command -v systemd-analyze >/dev/null 2>&1; then systemd-analyze calendar "$v" >/dev/null 2>&1 && return 0; _HS_CFG_WHY="is not a systemd calendar time (check with: systemd-analyze calendar \"$v\")"; return 1; fi
        return 0
      fi; _HS_CFG_WHY="is not a systemd calendar time such as \"Sun *-*-* 04:00:00\"" ;;
    enum) o="|$x|"; case "$o" in *"|$v|"*) return 0 ;; esac; _HS_CFG_WHY="must be one of: $x" ;;
    list) for w in $v; do [[ $w =~ ^[a-z0-9][a-z0-9-]*$ ]] || { _HS_CFG_WHY="has a word that is not a name: $w"; return 1; }; done; return 0 ;;
    *) _HS_CFG_WHY="has an unknown type \"$t\" in the example file" ;;
  esac
  return 1
}

# _hs_cfg_parse FILE LAYER GROUP: validate one file; append "KEY SEP VALUE SEP LAYER SEP FILE" records to _HS_CFG_RECS (and, for the defaults, the
# schema to HS_CFG_TYPES as "KEY SEP GROUP SEP TYPE SEP EXTRA SEP OPTIONAL")
_hs_cfg_parse() {
  local file="$1" layer="$2" group="$3" line n=0 first=1 key raw val comment t x opt seen=" " rec where
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1)); where="$file:$n"
    if [ "$first" = 1 ]; then first=0; case "$line" in $'\xef\xbb\xbf'*) _hs_cfg_err "$where: the file starts with a byte-order mark (BOM); save it as plain UTF-8 without one"; continue ;; esac; fi
    case "$line" in *$'\r') _hs_cfg_err "$where: Windows line ending (CRLF); save the file with Unix (LF) line endings"; continue ;; esac
    [ "${#line}" -le 1000 ] || { _hs_cfg_err "$where: line longer than 1000 characters"; continue; }
    [[ $line =~ ^[[:space:]]*$ ]] && continue
    [[ $line =~ ^[[:space:]]*# ]] && continue
    if ! [[ $line =~ $_HS_CFG_LINE_RE ]]; then
      _hs_cfg_err "$where: not a setting. Expected KEY=value, with the value in \"double quotes\" if it has spaces and without \$, backticks or backslashes"; continue
    fi
    key="${BASH_REMATCH[1]}"; raw="${BASH_REMATCH[2]}"; comment="${BASH_REMATCH[4]}"
    case "$raw" in \"*) val="${raw#\"}"; val="${val%\"}" ;; *) val="$raw" ;; esac
    case "$val" in '$HOME/'*) val="$HOME/${val#\$HOME/}" ;; '~/'*) val="$HOME/${val#\~/}" ;; esac
    case "$val" in *[[:cntrl:]]*) _hs_cfg_err "$where: $key has a control character in its value"; continue ;; esac
    if [[ $key =~ (PASSWORD|SECRET|TOKEN|KEY|CREDENTIAL) ]] && ! [[ $key =~ _(FILE|PATH|DIR)$ ]]; then
      _hs_cfg_err "$where: $key looks like a secret. Secrets do not belong in configuration files (a name ending in _FILE, _PATH or _DIR, which points at one, is fine)"; continue
    fi
    case "$seen" in *" $key "*) _hs_cfg_warn "$where: $key is set twice in this file; the last one wins" ;; esac
    seen="$seen$key "
    if [ "$layer" = default ]; then
      t="${comment%% *}"; x=""; case "$comment" in *" "*) x="${comment#* }" ;; esac
      [ -n "$t" ] || { _hs_cfg_err "$where: $key needs a type in the comment after it (for example: # int)"; continue; }
      opt=0; [ -n "$val" ] || opt=1
      case " $x " in *" optional "*) opt=1; x="$(printf '%s' " $x " | sed 's/ optional / /; s/^ *//; s/ *$//')" ;; esac
      HS_CFG_TYPES="$HS_CFG_TYPES$key$_HS_CFG_TAB$group$_HS_CFG_TAB$t$_HS_CFG_TAB$x$_HS_CFG_TAB$opt${_HS_CFG_NL}"
      case "$HS_CFG_KEYS" in *" $key "*) _hs_cfg_err "$where: $key is already defined in another example file" ;; *) HS_CFG_KEYS="$HS_CFG_KEYS $key " ;; esac
    else
      rec="$(printf '%s\n' "$HS_CFG_TYPES" | awk -F"$_HS_CFG_TAB" -v k="$key" '$1 == k {print; exit}')"
      if [ -z "$rec" ]; then _hs_cfg_err "$where: unknown setting $key (it is not in the example files, so it is probably a typo)"; continue; fi
      case "$rec" in *"$_HS_CFG_TAB$group$_HS_CFG_TAB"*) ;; *) _hs_cfg_err "$where: $key belongs to a different file (see config/*.example.conf)"; continue ;; esac
      t="$(printf '%s' "$rec" | cut -d"$_HS_CFG_TAB" -f3)"; x="$(printf '%s' "$rec" | cut -d"$_HS_CFG_TAB" -f4)"; opt="$(printf '%s' "$rec" | cut -d"$_HS_CFG_TAB" -f5)"
    fi
    if [ -z "$val" ] && { [ "$opt" = 1 ] || [ "$t" = str ]; }; then :
    elif ! _hs_cfg_type_ok "$t" "$x" "$val"; then _hs_cfg_err "$where: $key=$val $_HS_CFG_WHY"; continue; fi
    _HS_CFG_RECS="$_HS_CFG_RECS$key$_HS_CFG_TAB$val$_HS_CFG_TAB$layer$_HS_CFG_TAB$file${_HS_CFG_NL}"
  done < "$file"
}

# hs_config_load [group...]
hs_config_load() {
  local groups="${*:-$HS_CFG_GROUPS}" g f key val layer src envkeys="" rec k
  HS_CFG_ERRORS=""; HS_CFG_WARNINGS=""; HS_CFG_TYPES=""; HS_CFG_KEYS=""; _HS_CFG_RECS=""
  for g in $groups; do
    f="$HS_CFG_DEFAULTS_DIR/$g.example.conf"
    if [ ! -r "$f" ]; then _hs_cfg_err "$f: the defaults file for \"$g\" is missing (is the config/ folder installed next to lib/?)"; continue; fi
    _hs_cfg_parse "$f" default "$g"
  done
  if [ -z "$HS_CFG_ERRORS" ]; then
    for g in $groups; do
      f="$HS_CFG_WIZARD_DIR/$g.conf"; [ -r "$f" ] && _hs_cfg_parse "$f" wizard "$g"
      f="$HS_CFG_MACHINE_DIR/$g.conf"; [ -r "$f" ] && _hs_cfg_parse "$f" machine "$g"
      f="$HS_CFG_LOCAL_DIR/$g.conf";   [ -r "$f" ] && _hs_cfg_parse "$f" checkout "$g"
    done
  fi
  if [ -n "$HS_CFG_ERRORS" ]; then printf '%s' "$HS_CFG_ERRORS" | sed 's/^/config: /' >&2; return 1; fi
  # the environment wins: a key already set (and not empty) before this load, that an earlier load did not set
  while IFS="$_HS_CFG_TAB" read -r key _; do
    [ -n "$key" ] || continue
    case "$HS_CFG_ASSIGNED" in *" $key "*) continue ;; esac
    [ -n "${!key:-}" ] && envkeys="$envkeys $key "
  done <<EOF
$HS_CFG_TYPES
EOF
  while IFS="$_HS_CFG_TAB" read -r key val layer f; do
    [ -n "$key" ] || continue
    case "$envkeys" in *" $key "*) continue ;; esac
    printf -v "$key" '%s' "$val"; printf -v "HS_CFG_SRC_$key" '%s' "$layer"; printf -v "HS_CFG_FILE_$key" '%s' "$f"
    case "$HS_CFG_ASSIGNED" in *" $key "*) ;; *) HS_CFG_ASSIGNED="$HS_CFG_ASSIGNED$key " ;; esac
  done <<EOF
$_HS_CFG_RECS
EOF
  for k in $envkeys; do printf -v "HS_CFG_SRC_$k" '%s' environment; printf -v "HS_CFG_FILE_$k" '%s' ""; done
  _hs_cfg_rules || return 1
  return 0
}

# settings that only make sense together
_hs_cfg_rules() {
  local why=""
  if [ -n "${BACKUP_PAUSE_AT:-}" ] && [ -n "${BACKUP_RESUME_AT:-}" ] && [ "$BACKUP_RESUME_AT" -ge "$BACKUP_PAUSE_AT" ] 2>/dev/null; then
    why="BACKUP_RESUME_AT ($BACKUP_RESUME_AT) must be lower than BACKUP_PAUSE_AT ($BACKUP_PAUSE_AT), or the backup would pause and resume at once"
  fi
  for k in RETAIN_DAILY RETAIN_WEEKLY RETAIN_MONTHLY BACKUP_GUARD_INTERVAL VERIFY_SAMPLE; do
    if [ -n "${!k:-}" ] && [ "${!k}" = 0 ]; then why="$k must be at least 1"; fi
  done
  # the web ports must differ from each other and from the ports the rest of the stack uses (Prometheus 9090, node-exporter 9100, Loki 3100,
  # Alloy 12345, Jellyfin discovery 7359, Cockpit 9091, SSH 22, Samba 139 and 445)
  local seen=" " pk pv; for pk in PORT_JELLYFIN PORT_IMMICH PORT_NEXTCLOUD PORT_GRAFANA; do
    pv="${!pk:-}"; [ -n "$pv" ] || continue; pv=$((10#$pv))
    case " 9090 9091 9100 3100 12345 7359 22 139 445 " in *" $pv "*) why="$pk=$pv is a port the stack already uses (Prometheus 9090, Cockpit 9091, node-exporter 9100, Loki 3100, Alloy 12345, Jellyfin discovery 7359, SSH 22, Samba 139/445)" ;; esac
    case "$seen" in *" $pv "*) why="$pk=$pv is already used by another web port setting" ;; esac
    seen="$seen$pv "
  done
  if [ -n "$why" ]; then echo "config: $why" >&2; return 1; fi
  return 0
}

# hs_config_keys: the key names, one per line (needs a load)
hs_config_keys() { printf '%s' "$HS_CFG_TYPES" | cut -d"$_HS_CFG_TAB" -f1 | sed '/^$/d'; }
