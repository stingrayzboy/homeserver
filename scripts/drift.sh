#!/usr/bin/env bash
# Is the server still what git says? Prints differences and exits 1 if there are any.
# *.d override folders are machine-specific and are ignored.
set -euo pipefail
HOST="${HOMESERVER:?set HOMESERVER=<user>@<server-ip>, for example: export HOMESERVER=me@192.168.1.50}"
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
rsync -a --exclude='*.d' --exclude='*.d/' "$HOST:.config/containers/systemd/" "$tmp/quadlet/"
if diff -ru quadlet "$tmp/quadlet"; then echo "No drift: quadlet/ matches the server."; else echo; echo "Server differs from git (lines marked + exist only on the server)."; exit 1; fi
