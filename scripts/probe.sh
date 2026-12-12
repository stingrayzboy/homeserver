#!/usr/bin/env bash
# What this computer is, and what the server should do about it. Read-only: nothing is changed and no administrator rights are needed.
#   scripts/probe.sh                the facts (KEY=value)
#   scripts/probe.sh --decide       the decisions, one per line:  LEVEL|ID|TEXT|EFFECT   (what the wizard shows on its review screen)
#   scripts/probe.sh --report       both, in words
#   options: --root DIR (read DIR/proc, DIR/sys, DIR/dev instead of this machine), --fixture DIR (saved command outputs: uname-m.txt lspci.txt virt.txt ip-link.txt ss.txt df.txt)
# The exit code is 1 when a decision says "refuse" (something must be fixed before installing).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mode=facts
while [ $# -gt 0 ]; do
  case "$1" in
    --decide) mode=decide ;; --report) mode=report ;; --facts) mode=facts ;;
    --root) HS_PROBE_ROOT="$2"; export HS_PROBE_ROOT; shift ;; --fixture) HS_PROBE_FIXTURE="$2"; export HS_PROBE_FIXTURE; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
# shellcheck source=../lib/probe.sh
. "$here/../lib/probe.sh"
# shellcheck source=../lib/config.sh
. "$here/../lib/config.sh" && hs_config_load network || exit 1
# shellcheck source=../lib/render.sh
. "$here/../lib/render.sh"
# shellcheck source=../lib/modules.sh
. "$here/../lib/modules.sh"
# The ports the server wants are the ones its modules' manifests name (the PORT_ settings). A port a module that is already installed holds is ours, not a clash.
qdir="$here/../quadlet"; udir="$HOME/.config/containers/systemd"; wanted=""; ours=""
for id in $(hs_mod_ids); do
  hs_mod_read "$id" >/dev/null 2>&1 || continue
  [ "$MOD_KIND" = container ] || continue
  installed=0; [ "$(hs_mod_state "$qdir" "$udir" "$id")" = absent ] || installed=1
  for k in $MOD_PORTS; do v="${!k:-}"; [ -n "$v" ] || continue; wanted="$wanted $v"; [ "$installed" = 0 ] || ours="$ours $v"; done
done
HS_WANTED_PORTS="${wanted# }"; HS_OURS_PORTS="${ours# }"; export HS_WANTED_PORTS HS_OURS_PORTS
facts="$(hs_probe_facts)"
# the decisions are worked out once, into a variable: grep -q on a pipe would end it early and, under pipefail, hide the answer
decisions=""; [ "$mode" = facts ] || decisions="$(printf '%s\n' "$facts" | hs_rules)"
case "$mode" in
  facts) printf '%s\n' "$facts" ;;
  decide) printf '%s\n' "$decisions" ;;
  report)
    echo "What I found:"; printf '%s\n' "$facts" | sed 's/^/  /'; echo; echo "What I would do about it:"
    printf '%s\n' "$decisions" | while IFS='|' read -r level id text effect; do printf '  [%s] %s\n' "$level" "$text"; [ "$effect" = none ] || printf '        (%s)\n' "$effect"; done ;;
esac
case "$decisions" in refuse\|*|*$'\n'refuse\|*) exit 1 ;; esac
exit 0
