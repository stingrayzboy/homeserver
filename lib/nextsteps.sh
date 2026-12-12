#!/usr/bin/env bash
# "Your turn": what only a person can do in a browser or on a phone, per installed module, with a live check where the server can tell whether it was done.
# Design: docs/WIZARD_PLAN.md section 7. The steps are in modules/<id>/next-steps.txt (TITLE, URL, WHY and STEP lines; {ADDRESS} and {PORT_NAME} are filled in).
# Source after lib/modules.sh and lib/tui.sh with the settings loaded (the ports). Nothing here changes the machine.

# ns_http URL: the body of a page, quietly, or nothing (certificates are not checked: it only asks this computer about itself)
ns_http() { curl -s -k -m 4 "$1" 2>/dev/null; }

# ns_check ID: done | todo | unknown
ns_check() {
  local body code
  case "$1" in
    media)      body="$(ns_http "http://127.0.0.1:$PORT_JELLYFIN/System/Info/Public")"; [ -n "$body" ] || { echo unknown; return 0; }
                case "$body" in *'"StartupWizardCompleted":true'*) echo done ;; *) echo todo ;; esac ;;
    photos)     body="$(ns_http "http://127.0.0.1:$PORT_IMMICH/api/server/config")"; [ -n "$body" ] || { echo unknown; return 0; }
                case "$body" in *'"isInitialized":true'*) echo done ;; *) echo todo ;; esac ;;
    files)      body="$(ns_http "http://127.0.0.1:$PORT_NEXTCLOUD/status.php")"; [ -n "$body" ] || { echo unknown; return 0; }
                case "$body" in *'"installed":true'*) echo done ;; *) echo todo ;; esac ;;
    monitoring) body="$(ns_http "http://127.0.0.1:$PORT_GRAFANA/api/health")"; [ -n "$body" ] || { echo unknown; return 0; }
                case "$body" in *'"database": "ok"'*|*'"database":"ok"'*) echo done ;; *) echo todo ;; esac ;;
    console)    code="$(curl -s -k -m 4 -o /dev/null -w '%{http_code}' "https://127.0.0.1:9091/" 2>/dev/null)"
                case "$code" in 200|301|302) echo done ;; 000|"") echo unknown ;; *) echo todo ;; esac ;;
    remote)     command -v tailscale >/dev/null 2>&1 || { echo unknown; return 0; }
                case "$(tailscale status --json 2>/dev/null | grep -o '"BackendState": *"[A-Za-z]*"' | head -1)" in *Running*) echo done ;; *) echo todo ;; esac ;;
    *)          echo unknown ;;
  esac
}

# ns_subst TEXT ADDRESS: fill in {ADDRESS} and every {PORT_NAME}
ns_subst() {
  local t="$1" a="$2" k v
  t="${t//\{ADDRESS\}/$a}"
  case "$t" in *"{TAILSCALE_ADDRESS}"*) t="${t//\{TAILSCALE_ADDRESS\}/$(tailscale ip -4 2>/dev/null | head -1)}" ;; esac
  for k in $(printf '%s' "$t" | grep -o '{PORT_[A-Z_]*}' | sort -u | tr -d '{}'); do v="${!k:-}"; [ -z "$v" ] || t="${t//\{$k\}/$v}"; done
  printf '%s' "$t"
}

# ns_block ID ADDRESS STATE FORMAT: one module's block. FORMAT: screen (colours and symbols from the terminal library) or file (plain text)
ns_block() {
  local id="$1" addr="$2" state="$3" fmt="$4" f line n=0 tick
  f="$HS_MODULES_DIR/$id/next-steps.txt"; [ -f "$f" ] || return 1
  case "$state" in
    done)    if [ "$fmt" = file ]; then tick="[x]"; else tick="$(tui_c green)$(tui_sym ok)$(tui_c reset)"; fi ;;
    todo)    if [ "$fmt" = file ]; then tick="[ ]"; else tick="$(tui_c yellow)$(tui_sym warn)$(tui_c reset)"; fi ;;
    *)       if [ "$fmt" = file ]; then tick="[?]"; else tick="$(tui_sym dot)"; fi ;;
  esac
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      TITLE:\ *) printf '%s %s' "$tick" "${line#TITLE: }"; case "$state" in done) printf '   (done)' ;; unknown) printf '   (I cannot check this one: tick it yourself)' ;; esac; printf '\n' ;;
      URL:\ *)   printf '    %s\n' "$(ns_subst "${line#URL: }" "$addr")" ;;
      WHY:\ *)   printf '    %s\n' "$(ns_subst "${line#WHY: }" "$addr")" ;;
      STEP:\ *)  n=$((n+1)); printf '    %d. %s\n' "$n" "$(ns_subst "${line#STEP: }" "$addr")" ;;
    esac
  done < "$f"
  printf '\n'
}

# ns_render FORMAT ADDRESS: the blocks of every installed module; sets NS_FIRST_TODO_URL (where a QR code should point) and NS_ANY
ns_render() {
  local fmt="$1" addr="$2" id st state f
  NS_FIRST_TODO_URL=""; NS_ANY=0
  for id in $(hs_mod_ids); do
    hs_mod_read "$id" >/dev/null 2>&1 || continue
    st="$(hs_mod_state "${WIZ_QDIR:-$HS_MODULES_DIR/../quadlet}" "${WIZ_UDIR:-$HOME/.config/containers/systemd}" "$id")"
    case "$st" in running|installed) ;; *) continue ;; esac
    [ -f "$HS_MODULES_DIR/$id/next-steps.txt" ] || continue
    state="$(ns_check "$id")"; NS_ANY=1
    if [ "$state" = todo ] && [ -z "$NS_FIRST_TODO_URL" ]; then
      f="$(sed -n 's/^URL: //p' "$HS_MODULES_DIR/$id/next-steps.txt" | head -1)"; [ -z "$f" ] || NS_FIRST_TODO_URL="$(ns_subst "$f" "$addr")"
    fi
    ns_block "$id" "$addr" "$state" "$fmt"
  done
}

# ns_write_file ADDRESS: ~/SERVER-NEXT-STEPS.txt, so the list is there after the terminal is closed
ns_write_file() {
  local addr="$1" out="${HS_NEXT_STEPS_FILE:-$HOME/SERVER-NEXT-STEPS.txt}"
  { printf 'What is left for you to do\n(written %s; run "%s next" to see it with the ticks brought up to date)\n\n' "$(date +%Y-%m-%d)" "$HS_BRAND_COMMAND"; ns_render file "$addr"; } > "$out"
  printf '%s' "$out"
}

# ns_qr URL: a QR code in the terminal for a phone, when qrencode is installed
ns_qr() {
  # HS_QRENCODE names the command (tests point it at one that does not exist; a person never needs it)
  local qr="${HS_QRENCODE:-qrencode}"
  if command -v "$qr" >/dev/null 2>&1; then printf '\nScan this with your phone to open it:\n'; "$qr" -t ANSIUTF8 "$1" 2>/dev/null || true
  else printf '\n(For a QR code you can scan with your phone: sudo apt install qrencode, then run this again.)\n'; fi
}
