#!/usr/bin/env bash
# Make a release: the tarball of this project (the files git tracks), its SHA256SUMS, and the installer pinned to that version. Publishes nothing.
#   scripts/make-release.sh                 make release VERSION (the VERSION file) into ./release/
#   scripts/make-release.sh --out DIR       put it in DIR
#   scripts/make-release.sh --source DIR    take the files from DIR instead of from git (tests)
# You do not need this to publish: creating a release on the project's Releases page is enough, and the installer picks up the latest one by itself
# (it downloads GitHub's own archive of the tagged files). Use this when you also want a checksum file the installer can verify the download against.
# Then, to publish it (a person decides, and does this):
#   gh release create vVERSION release/homeserver-VERSION.tar.gz release/SHA256SUMS release/install.sh --title "VERSION" --notes-file NOTES.md
# The one-liner for that release is then:  wget -qO- https://github.com/OWNER/REPO/releases/download/vVERSION/install.sh | bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$here/.."; out="$root/release"; src=""
while [ $# -gt 0 ]; do
  case "$1" in --out) out="$2"; shift ;; --source) src="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;; *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;; esac; shift
done
base="${src:-$root}"
version="$(tr -d ' \n' < "$base/VERSION")"; [[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?([-.][A-Za-z0-9.]+)?$ ]] || { echo "VERSION must look like 2.0 or 1.2.3 (it is: $version)" >&2; exit 1; }
mkdir -p "$out"; stage="$(mktemp -d)"; trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/homeserver-$version"
if [ -n "$src" ]; then (cd "$src" && tar --exclude=.git --exclude=release -cf - .) | tar -xf - -C "$stage/homeserver-$version"
else (cd "$root" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$stage/homeserver-$version"; fi
# the installer follows the latest release on the Releases page by itself, so it is copied as it is
cp "$stage/homeserver-$version/install.sh" "$out/install.sh"; chmod +x "$out/install.sh"
tar -C "$stage" -czf "$out/homeserver-$version.tar.gz" "homeserver-$version"
( cd "$out" && sha256sum "homeserver-$version.tar.gz" install.sh > SHA256SUMS )
echo "Made release $version in $out:"; for f in "$out"/*; do echo "  $(basename "$f")  $(wc -c < "$f" | tr -d ' ') bytes"; done
echo "SHA256: $(awk -v f="homeserver-$version.tar.gz" '$2==f {print $1}' "$out/SHA256SUMS")"
