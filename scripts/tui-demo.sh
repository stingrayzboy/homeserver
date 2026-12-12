#!/usr/bin/env bash
# A tour of the terminal library the wizard is built on (lib/tui.sh). Changes nothing: it only draws and asks.
#   scripts/tui-demo.sh            the full tour        scripts/tui-demo.sh --plain   the same without colour or boxes (screen readers, slow links)
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/tui.sh
. "$here/../lib/tui.sh"
tui_init "${1:-}"; tui_guard
tui_banner "$(tui_emoji "🏠")Home Server Wizard" "step 1 of 7"
tui_box "" "I will ask what you want your server to do, then set it up for you. Nothing is installed until you say so at the end." "" "I looked at this computer:" "  $(tui_sym ok) Intel Core i5-8500T, 6 cores     $(tui_sym ok) 8 GB memory" "  $(tui_sym ok) wired network                    $(tui_sym dot) no USB drive attached"
tui_checklist "What should your server do for you?" \
  "media|$(tui_emoji "🎬")Stream my movies and music|Jellyfin: your own Netflix. Phones, tablets, TVs and browsers play what you put in the Movies, TV and Music folders.|1" \
  "photos|$(tui_emoji "📸")Back up my family's photos|Immich: your own Google Photos. The phone app uploads photos as they are taken. Needs about 2 GB of memory.|1" \
  "files|$(tui_emoji "☁️")Replace Google Drive|Nextcloud: files, calendar and contacts that sync to your devices. Needs about 1 GB of memory.|0"
echo "You chose: ${TUI_SELECTED:-nothing} (navigation: $TUI_NAV)"
[ "$TUI_NAV" = ok ] || exit 0
TUI_HELP="Grafana and Prometheus. It uses about 1.5 GB of memory and a little disk."
if tui_yesno "Do you want charts of how your server is doing?" y; then tui_ok "Monitoring will be installed."; else tui_warn "Monitoring will not be installed."; fi
tui_rule
for i in 1 2 3 4; do tui_progress "$i" 4 "Downloading step $i"; sleep 0.2; done
tui_err "This is what an error looks like (and it always says what to do next)."
