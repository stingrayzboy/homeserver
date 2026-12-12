#!/usr/bin/env bash
# Put the management command on your PATH under the name in brand.conf (today: dominara), as a link in ~/.local/bin. No root needed. Safe to run again.
#   scripts/install-command.sh            make the link (and remove the link of an earlier name)
#   scripts/install-command.sh --remove   take the link away
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/brand.sh
. "$here/../lib/brand.sh"; hs_brand_load || exit 1
bin="${HS_BIN_DIR:-$HOME/.local/bin}"; link="$bin/$HS_BRAND_COMMAND"; mark="$bin/.${HS_BRAND_COMMAND}.managed"
# a link made earlier under another name goes (only one this script made: the marker file says so)
for m in "$bin"/.*.managed; do
  [ -f "$m" ] || continue; old="$(basename "$m" .managed)"; old="${old#.}"
  [ "$old" = "$HS_BRAND_COMMAND" ] || { [ -L "$bin/$old" ] && rm -f "$bin/$old" "$m" && echo "Removed the old command: $old"; }
done
if [ "${1:-}" = --remove ]; then rm -f "$link" "$mark"; echo "Removed $link"; exit 0; fi
[ ! -e "$link" ] || [ -L "$link" ] || { echo "$link exists and is not a link made here: left alone. Nothing was changed." >&2; exit 1; }
mkdir -p "$bin"; ln -sfn "$here/dominara" "$link"; : > "$mark"
echo "The command is now:  $HS_BRAND_COMMAND   ($link)"
case ":$PATH:" in *":$bin:"*) ;; *) echo "Note: $bin is not on your PATH yet. Open a new terminal, or run:  export PATH=\"$bin:\$PATH\"" ;; esac
