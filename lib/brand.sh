#!/usr/bin/env bash
# The product's name and command, from brand.conf (flat KEY=value, read line by line, never sourced). Source it, then call hs_brand_load.
# After it: HS_BRAND_NAME, HS_BRAND_COMMAND, HS_BRAND_TAGLINE, HS_BRAND_URL. A missing or broken file falls back to safe words, so a screen can always draw.
HS_BRAND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${HS_BRAND_FILE:=$HS_BRAND_LIB_DIR/../brand.conf}"

hs_brand_load() {
  local line key val n=0 rq='^(BRAND_[A-Z]+)="([^"$`\\]*)"[[:space:]]*(#.*)?$' rp='^(BRAND_[A-Z]+)=([A-Za-z0-9._:/@%+,=~-]*)[[:space:]]*(#.*)?$' bad=0
  HS_BRAND_NAME="Home Server"; HS_BRAND_COMMAND="homeserver"; HS_BRAND_TAGLINE=""; HS_BRAND_URL=""
  [ -f "$HS_BRAND_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1))
    [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue
    if [[ $line =~ $rq ]]; then key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    elif [[ $line =~ $rp ]]; then key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    else echo "brand: $HS_BRAND_FILE:$n: not a setting" >&2; bad=1; continue; fi
    case "$key" in
      BRAND_NAME) HS_BRAND_NAME="$val" ;; BRAND_COMMAND) HS_BRAND_COMMAND="$val" ;; BRAND_TAGLINE) HS_BRAND_TAGLINE="$val" ;; BRAND_URL) HS_BRAND_URL="$val" ;;
      *) echo "brand: $HS_BRAND_FILE:$n: unknown setting $key" >&2; bad=1 ;;
    esac
  done < "$HS_BRAND_FILE"
  # a command name becomes a file name on the PATH: letters, digits, dash and underscore only
  [[ $HS_BRAND_COMMAND =~ ^[a-z][a-z0-9_-]*$ ]] || { echo "brand: BRAND_COMMAND must be lower-case letters, digits, - or _" >&2; HS_BRAND_COMMAND="homeserver"; bad=1; }
  return "$bad"
}
