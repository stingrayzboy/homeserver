#!/usr/bin/env bash
# Reach your server when you are away: Tailscale, a private encrypted link between your own devices. Nothing is opened on your router.
#   scripts/setup-tailscale.sh            add Tailscale's package source, install it, and sign this computer in with your phone
# Run as your normal user: it asks for sudo for the system parts only. Safe to run again. To take it off again, cleanly: scripts/module.sh remove remote
#
# What it does, in order:
#   1. adds Tailscale's own package source (its signing key goes in /etc/apt/keyrings, the source in /etc/apt/sources.list.d) and installs the package
#   2. starts Tailscale and shows a sign-in link AND a QR code: open it ON YOUR PHONE and approve this computer. No key or password is ever typed here or stored.
#   3. waits until it is signed in, then prints this computer's Tailscale name and address
# It never turns on Tailscale Funnel (public sharing), an exit node or subnet routing, and it says so.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" != 0 ] || { echo "Run as your normal user, not root (it uses sudo where needed)." >&2; exit 1; }
say() { printf '%s\n' "$*"; }
: "${HS_APT_KEYRING:=/etc/apt/keyrings/tailscale-archive-keyring.gpg}"; : "${HS_APT_LIST:=/etc/apt/sources.list.d/tailscale.list}"
codename="$(. /etc/os-release 2>/dev/null; printf '%s' "${VERSION_CODENAME:-}")"
[ -n "$codename" ] || { echo "I could not tell which Ubuntu release this is (no VERSION_CODENAME). Nothing was changed." >&2; exit 1; }
say "1/3 Tailscale's package source and the package"
if [ ! -s "$HS_APT_KEYRING" ] || [ ! -s "$HS_APT_LIST" ]; then
  sudo install -d -m 755 "$(dirname "$HS_APT_KEYRING")"
  curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$codename.noarmor.gpg" | sudo tee "$HS_APT_KEYRING" >/dev/null
  printf 'deb [signed-by=%s] https://pkgs.tailscale.com/stable/ubuntu %s main\n' "$HS_APT_KEYRING" "$codename" | sudo tee "$HS_APT_LIST" >/dev/null
  sudo apt-get update -qq
else say "  the package source is already there"; fi
sudo NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y -qq tailscale
sudo systemctl enable --now tailscaled.service >/dev/null 2>&1 || true
say "2/3 Signing in"
state="$(tailscale status --json 2>/dev/null | grep -o '"BackendState": *"[A-Za-z]*"' | head -1 | sed 's/.*: *"\(.*\)"/\1/' || true)"
if [ "$state" = Running ]; then say "  this computer is already signed in"
else
  say "  Open the link below (or scan the QR code) ON YOUR PHONE, sign in to your Tailscale account and approve this computer."
  say "  Nothing is typed or stored here. Exit nodes, subnet routing and Funnel (public sharing) stay OFF."
  # --operator lets this user run tailscale commands later without sudo; --qr draws the sign-in link as a QR code
  sudo tailscale up --operator="$(id -un)" --qr
fi
say "3/3 Checking"
ok=0; for _ in $(seq 1 60); do
  s="$(tailscale status --json 2>/dev/null | grep -o '"BackendState": *"[A-Za-z]*"' | head -1 | sed 's/.*: *"\(.*\)"/\1/' || true)"
  [ "$s" != Running ] || { ok=1; break; }; sleep 5
done
[ "$ok" = 1 ] || { echo "Tailscale did not finish signing in after 5 minutes. Run this again, and approve the link on your phone." >&2; exit 1; }
name="$(tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*: *"\(.*\)"/\1/; s/\.$//')"
addr="$(tailscale ip -4 2>/dev/null | head -1)"
say "Signed in. This computer is  ${name:-unknown}  at  ${addr:-no address yet}."
say "Next: install the Tailscale app on each phone or laptop that should reach the server, and sign in to the SAME account."
