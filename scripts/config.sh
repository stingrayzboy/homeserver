#!/usr/bin/env bash
# Look at, and check, this machine's settings. Read-only. Runs on the server and on the Mac.
#   scripts/config.sh check        validate every settings file; say what is wrong, with file and line (exit 1), or that all is well
#   scripts/config.sh show         every setting, its value, and where the value comes from (default, machine, checkout or environment)
#   scripts/config.sh get KEY      one value, for use in scripts
# Settings live in config/*.example.conf (the defaults, and the list of allowed settings), ~/.config/homeserver/*.conf (this machine) and
# config/local/*.conf (this checkout). Later wins; an environment variable of the same name beats all of them. Design: docs/PLATFORM_PLAN.md
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; }
case "${1:-}" in -h|--help|"") usage; [ -n "${1:-}" ] && exit 0 || exit 2 ;; esac
cmd="$1"; shift
case "$cmd" in check|show|get) ;; *) echo "unknown command: $cmd (try --help)" >&2; exit 2 ;; esac
# shellcheck source=../lib/config.sh
. "$here/../lib/config.sh"
hs_config_load || exit 1
case "$cmd" in
  check)
    n=$(hs_config_keys | wc -l | tr -d ' ')
    if [ -n "$HS_CFG_WARNINGS" ]; then printf '%s' "$HS_CFG_WARNINGS" | sed 's/^/config: warning: /' >&2; fi
    echo "config: $n settings, all valid"
    for g in $HS_CFG_GROUPS; do
      for f in "$HS_CFG_WIZARD_DIR/$g.conf" "$HS_CFG_MACHINE_DIR/$g.conf" "$HS_CFG_LOCAL_DIR/$g.conf"; do [ -r "$f" ] && echo "  in use: $f"; done
    done
    for k in $(hs_config_keys); do s="HS_CFG_SRC_$k"; [ "${!s:-}" = environment ] && echo "  from the environment: $k"; done
    exit 0 ;;
  show)
    for k in $(hs_config_keys); do
      s="HS_CFG_SRC_$k"; f="HS_CFG_FILE_$k"; src="${!s:-default}"
      case "$src" in default|environment) where="$src" ;; *) where="$src ${!f}" ;; esac
      printf '%-24s %-48s %s\n' "$k" "${!k}" "($where)"
    done ;;
  get)
    key="${1:?usage: config.sh get KEY}"
    hs_config_keys | grep -qx -- "$key" || { echo "config: unknown setting $key (see: scripts/config.sh show)" >&2; exit 1; }
    printf '%s\n' "${!key}" ;;
esac
