#!/usr/bin/env bash
# The one-line installer. It does only this, and says so before it starts:
#   1. checks this is a supported system and that you are not root
#   2. downloads one pinned release (never the moving main branch) and its checksum file
#   3. checks the download against the checksum, and prints the checksum so you can compare it with the one on the release page
#   4. unpacks it into ~/homeserver-config (an earlier release there is moved aside, never your settings or data: those live elsewhere)
#   5. puts the management command on your PATH (no root) and starts the guided setup
# To read it before running it (safer):  wget -O install.sh <this file's address>; less install.sh; bash install.sh
#   options (or the environment variable in brackets): --no-wizard (do not start the setup)   --version X (HS_VERSION)   --dest DIR (HS_DEST)
#   --base-url URL (HS_BASE_URL: where homeserver-X.tar.gz and SHA256SUMS are)   --sha256 HEX (HS_SHA256: the checksum from the release page, checked too)
# It needs only what a fresh Ubuntu Server has (bash, tar, and wget or curl). It asks for sudo only when a step needs it, and says why first.
set -euo pipefail
# the release this copy of the installer belongs to (written when the release is made)
RELEASE_VERSION="0.1.0"
REL="${HS_VERSION:-$RELEASE_VERSION}"; DEST="${HS_DEST:-$HOME/homeserver-config}"; WIZARD=1; EXPECT="${HS_SHA256:-}"
BASE="${HS_BASE_URL:-https://github.com/stingrayzboy/homeserver/releases/download/v$REL}"
while [ $# -gt 0 ]; do
  case "$1" in
    --no-wizard) WIZARD=0 ;; --version) REL="$2"; shift ;; --dest) DEST="$2"; shift ;; --base-url) BASE="$2"; shift ;; --sha256) EXPECT="$2"; shift ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac; shift
done
say() { printf '%s\n' "$*"; }; die() { printf '\nStopped: %s\nNothing else was changed.\n' "$*" >&2; exit 1; }

say "This will install release $REL of the home server tools into $DEST."
say "It downloads from: $BASE"
say "It does not need root; it will ask for your password later only for steps that need it, and say why first."
say ""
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
fetch() { # fetch URL FILE
  if command -v curl >/dev/null 2>&1; then curl -fsSL -o "$2" "$1"; elif command -v wget >/dev/null 2>&1; then wget -q -O "$2" "$1"; else return 127; fi
}
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "neither wget nor curl is installed (sudo apt install wget)."
# ---- never touch a development checkout or something that is not ours ----
if [ -e "$DEST" ]; then
  [ -f "$DEST/.release-version" ] || die "$DEST already exists and was not made by this installer (a git checkout, or your own folder). It was left alone. Choose another place with --dest."
fi
# ---- 2. download ----
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
file="homeserver-$REL.tar.gz"
say "Downloading $file ..."
fetch "$BASE/$file" "$tmp/$file" || die "could not download $BASE/$file (is the version right, and is this computer online?)."
fetch "$BASE/SHA256SUMS" "$tmp/SHA256SUMS" || die "could not download the checksum file $BASE/SHA256SUMS."
# ---- 3. check ----
want="$(awk -v f="$file" '$2==f || $2=="*"f {print $1}' "$tmp/SHA256SUMS" | head -1)"
[ -n "$want" ] || die "the checksum file does not list $file."
got="$(sha256sum "$tmp/$file" | awk '{print $1}')"
[ "$got" = "$want" ] || die "the download does not match its checksum (expected $want, got $got). It was not unpacked."
[ -z "$EXPECT" ] || [ "$EXPECT" = "$got" ] || die "the download does not match the checksum you gave (you gave $EXPECT, it is $got). It was not unpacked."
say "Checksum verified: $got"
say "(Compare it with the one on the release page if you want to be sure.)"
# ---- 4. unpack ----
mkdir -p "$tmp/new"; tar -xzf "$tmp/$file" -C "$tmp/new" --strip-components=1 || die "the download could not be unpacked."
[ -x "$tmp/new/scripts/dominara" ] || die "the download does not look like this project (no scripts/dominara)."
printf '%s\n' "$REL" > "$tmp/new/.release-version"
if [ -e "$DEST" ]; then old="$DEST.before-$REL-$(date +%Y%m%d%H%M%S)"; mv "$DEST" "$old"; say "The earlier release was moved to $old (your settings and data are not in it)."; fi
mkdir -p "$(dirname "$DEST")"; mv "$tmp/new" "$DEST"
say "Unpacked into $DEST"
# ---- 5. the command, and the wizard ----
"$DEST/scripts/install-command.sh"
if [ "$WIZARD" = 1 ]; then
  say ""; say "Starting the guided setup. Nothing is installed until you say so at the end."
  # this script arrived on standard input when run as a one-liner, so the wizard is given the keyboard back
  if [ -t 0 ]; then exec "$DEST/scripts/dominara" wizard; elif { : < /dev/tty; } 2>/dev/null; then exec "$DEST/scripts/dominara" wizard < /dev/tty; else say "There is no keyboard to ask you questions with. Run:  $DEST/scripts/dominara wizard"; fi
fi
