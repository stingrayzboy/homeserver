#!/usr/bin/env bash
# Is the server still what git says? Prints differences and exits 1 if there are any.
# *.d override folders are machine-specific and are ignored.
set -euo pipefail
HOST="${HOMESERVER:?set HOMESERVER=<user>@<server-ip>, for example: export HOMESERVER=me@192.168.1.50}"
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
rsync -a --exclude='*.d' --exclude='*.d/' "$HOST:.config/containers/systemd/" "$tmp/quadlet/"
mask() { sed -E 's/((PASSWORD|PASSWD|PASS|PW|SECRET|TOKEN|KEY|CREDENTIAL)[A-Za-z0-9_]*[=" ]+).*/\1***MASKED***/I; s/(--(password|passwd|token|secret)[= ]+)[^ ]*/\1***MASKED***/I'; }
# Capture the diff first, then look at it: piping into `grep -q` plus pipefail got the answer backwards.
diff -ru quadlet "$tmp/quadlet" > "$tmp/diff.raw" || true
if [ -s "$tmp/diff.raw" ]; then
  mask < "$tmp/diff.raw"
  echo; echo "Server differs from git (lines marked + exist only on the server; secret values are masked)."; exit 1
else
  echo "No drift: quadlet/ matches the server."
fi
