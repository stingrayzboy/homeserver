#!/usr/bin/env bash
# The wizard's screens, one command per screen. Normally you reach these through the brand command (scripts/dominara):
#   wizard.sh wizard            the guided setup: looks at this computer, asks what you want, shows the plan, installs
#   wizard.sh status            your server today (read-only)
#   wizard.sh next              what is left for you to do, with live ticks, saved in ~/SERVER-NEXT-STEPS.txt
#   wizard.sh add [MODULE...]   add something (a list to tick when no module is named)
#   wizard.sh remove [MODULE...]   take something off, keeping your data unless you say otherwise
#   wizard.sh repair            start what is installed but not running
#   options: --plain (no colour, no boxes: for screen readers and slow links), --dry-run (show the plan only), --yes (do not ask to confirm)
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
plain=""; dry=0; yes=0; args=(); cmd=""
for a in "$@"; do
  case "$a" in
    --plain) plain=--plain ;; --dry-run) dry=1 ;; --yes) yes=1 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    -*) args+=("$a") ;;
    *) if [ -z "$cmd" ]; then cmd="$a"; else args+=("$a"); fi ;;
  esac
done
# shellcheck source=../lib/brand.sh
. "$here/../lib/brand.sh"; hs_brand_load || true
# shellcheck source=../lib/config.sh
. "$here/../lib/config.sh" && hs_config_load host network services || exit 1
# shellcheck source=../lib/render.sh
. "$here/../lib/render.sh"
# shellcheck source=../lib/modules.sh
. "$here/../lib/modules.sh"
# shellcheck source=../lib/lifecycle.sh
. "$here/../lib/lifecycle.sh"
# shellcheck source=../lib/tui.sh
. "$here/../lib/tui.sh"
# shellcheck source=../lib/wizard.sh
. "$here/../lib/nextsteps.sh"
# shellcheck source=../lib/wizard.sh
. "$here/../lib/wizard.sh"
tui_init ${plain:+"$plain"}; tui_guard
WIZ_DRY="$dry"; WIZ_YES="$yes"
case "$cmd" in
  wizard|"") wiz_flow_wizard ;;
  status)    wiz_status ;;
  next)      wiz_next ;;
  add)       wiz_flow_add ${args[@]+"${args[@]}"} ;;
  remove)    wiz_flow_remove ${args[@]+"${args[@]}"} ;;
  repair)    wiz_flow_repair ${args[@]+"${args[@]}"} ;;
  *) echo "unknown screen: $cmd (try --help)" >&2; exit 2 ;;
esac
