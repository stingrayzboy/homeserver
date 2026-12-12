#!/usr/bin/env bash
# The one-line installer. It does only this, and says so before it starts:
#   1. checks this is a supported system and that you are not root
#   2. asks GitHub which release is the latest (the one published on the project's Releases page) and downloads that one release, never the moving main branch
#   3. checks the download: against the release's SHA256SUMS file when it has one, and against a checksum you give it; and always prints the checksum
#   4. unpacks it into ~/homeserver-config (an earlier release there is moved aside, never your settings or data: those live elsewhere)
#   5. puts the management command on your PATH (no root) and starts the guided setup
# To read it before running it (safer):  wget -O install.sh <this file's address>; less install.sh; bash install.sh
# Publishing a release on the project's Releases page is all it takes for this installer to pick it up: nothing else has to be uploaded.
#   options (or the environment variable in brackets): --no-wizard (do not start the setup)   --dest DIR (HS_DEST)
#   --version X (HS_VERSION: a release other than the latest, for example v2.0)   --sha256 HEX (HS_SHA256: the checksum from the release page, checked too)
#   HS_API_URL, HS_ARCHIVE_URL and HS_BASE_URL point it at other places (tests do)
# It needs only what a fresh Ubuntu Server has (bash, tar, and wget or curl). It asks for sudo only when a step needs it, and says why first.
set -euo pipefail
REPO="stingrayzboy/homeserver"
REL="${HS_VERSION:-}"; DEST="${HS_DEST:-$HOME/homeserver-config}"; WIZARD=1; EXPECT="${HS_SHA256:-}"
API="${HS_API_URL:-https://api.github.com/repos/$REPO/releases/latest}"
while [ $# -gt 0 ]; do
  case "$1" in
    --no-wizard) WIZARD=0 ;; --version) REL="$2"; shift ;; --dest) DEST="$2"; shift ;; --sha256) EXPECT="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
say() { printf '%s\n' "$*"; }; die() { printf '\nStopped: %s\nNothing else was changed.\n' "$*" >&2; exit 1; }
fetch() { # fetch URL FILE
  if command -v curl >/dev/null 2>&1; then curl -fsSL -o "$2" "$1"; elif command -v wget >/dev/null 2>&1; then wget -q -O "$2" "$1"; else return 127; fi
}

# ---- 1. is this a place it can work? ----
[ "$(id -u)" != 0 ] || die "do not run this as root. Run it as your normal user (it uses sudo only where needed)."
case "$(uname -s)" in Linux) ;; *) die "this is for Ubuntu Server (Linux). This computer reports $(uname -s)." ;; esac
case "$(uname -m)" in x86_64) ;; *) say "Note: this computer is $(uname -m). The tools are tested on x86-64 PCs only; you can continue, but expect surprises." ;; esac
# (read in a sub-shell: /etc/os-release defines VERSION and other names of its own, which must not leak into this script)
if [ -r /etc/os-release ]; then
  # shellcheck source=/dev/null
  os_id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")"
  # shellcheck source=/dev/null
  os_name="$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-}")"
  [ "$os_id" = ubuntu ] || say "Note: this is ${os_name:-not Ubuntu}. The tools are tested on Ubuntu Server only."
fi
command -v tar >/dev/null 2>&1 || die "tar is missing (sudo apt install tar)."
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "neither wget nor curl is installed (sudo apt install wget)."
# ---- never touch a development checkout or something that is not ours ----
if [ -e "$DEST" ]; then
  [ -f "$DEST/.release-version" ] || die "$DEST already exists and was not made by this installer (a git checkout, or your own folder). It was left alone. Choose another place with --dest."
fi
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# ---- 2. which release? the latest one on the project's Releases page, unless you named one ----
if [ -z "$REL" ]; then
  say "Asking GitHub for the latest release ..."
  fetch "$API" "$tmp/latest.json" || die "could not ask GitHub for the latest release ($API). Is this computer online? Or name a release with --version v2.0."
  REL="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$tmp/latest.json" | head -1)"
  [ -n "$REL" ] || die "GitHub did not name a latest release. Has one been published on https://github.com/$REPO/releases ? Or name one with --version."
fi
case "$REL" in v[0-9]*|[0-9]*) ;; *) die "\"$REL\" does not look like a release name (for example v2.0)." ;; esac
case "$REL" in [0-9]*) TAG="v$REL" ;; *) TAG="$REL" ;; esac
ARCHIVE="${HS_ARCHIVE_URL:-https://github.com/$REPO/archive/refs/tags/$TAG.tar.gz}"
BASE="${HS_BASE_URL:-https://github.com/$REPO/releases/download/$TAG}"
say "This will install release $TAG of the home server tools into $DEST."
say "It does not need root; it will ask for your password later only for steps that need it, and say why first."
say ""

# ---- 3. download and check ----
# A release made with scripts/make-release.sh carries its own tarball and SHA256SUMS: use those and check them. Any other release (one made on the
# Releases page alone) is GitHub's own archive of the tagged files: its checksum is printed, and checked against --sha256 if you give one.
file="homeserver-${TAG#v}.tar.gz"; verified=""
if fetch "$BASE/SHA256SUMS" "$tmp/SHA256SUMS" 2>/dev/null && fetch "$BASE/$file" "$tmp/$file" 2>/dev/null; then
  want="$(awk -v f="$file" '$2==f || $2=="*"f {print $1}' "$tmp/SHA256SUMS" | head -1)"
  [ -n "$want" ] || die "the checksum file of $TAG does not list $file."
  got="$(sha256sum "$tmp/$file" | awk '{print $1}')"
  [ "$got" = "$want" ] || die "the download does not match its checksum (expected $want, got $got). It was not unpacked."
  verified="against the release's SHA256SUMS"
else
  say "Downloading $TAG from GitHub ..."
  fetch "$ARCHIVE" "$tmp/$file" || die "could not download $ARCHIVE (is the release name right, and is this computer online?)."
  got="$(sha256sum "$tmp/$file" | awk '{print $1}')"
fi
[ -z "$EXPECT" ] || [ "$EXPECT" = "$got" ] || die "the download does not match the checksum you gave (you gave $EXPECT, it is $got). It was not unpacked."
[ -z "$EXPECT" ] || verified="${verified:+$verified, and }against the checksum you gave"
if [ -n "$verified" ]; then say "Checksum verified $verified: $got"
else say "Checksum of what was downloaded: $got"; say "(This release has no checksum file to check it against. Compare it with another source if you want to be sure.)"; fi
# ---- 4. unpack ----
mkdir -p "$tmp/new"; tar -xzf "$tmp/$file" -C "$tmp/new" --strip-components=1 || die "the download could not be unpacked."
[ -x "$tmp/new/scripts/dominara" ] || die "the download does not look like this project (no scripts/dominara)."
printf '%s\n' "$TAG" > "$tmp/new/.release-version"
if [ -e "$DEST" ]; then old="$DEST.before-$TAG-$(date +%Y%m%d%H%M%S)"; mv "$DEST" "$old"; say "The earlier release was moved to $old (your settings and data are not in it)."; fi
mkdir -p "$(dirname "$DEST")"; mv "$tmp/new" "$DEST"
say "Unpacked into $DEST"
# ---- 5. the command, and the wizard ----
"$DEST/scripts/install-command.sh"
if [ "$WIZARD" = 1 ]; then
  say ""; say "Starting the guided setup. Nothing is installed until you say so at the end."
  # this script arrived on standard input when run as a one-liner, so the wizard is given the keyboard back
  if [ -t 0 ]; then exec "$DEST/scripts/dominara" wizard; elif { : < /dev/tty; } 2>/dev/null; then exec "$DEST/scripts/dominara" wizard < /dev/tty; else say "There is no keyboard to ask you questions with. Run:  $DEST/scripts/dominara wizard"; fi
fi
