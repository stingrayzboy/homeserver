#!/usr/bin/env bash
# The wizard's screens: what the person sees and answers. Every action goes through the engine that is already tested (scripts/module.sh, scripts/probe.sh,
# scripts/db.sh); this file only asks, shows and decides what to call. Source it after lib/tui.sh, lib/brand.sh, lib/modules.sh, lib/lifecycle.sh, lib/probe.sh.
# Design: docs/WIZARD_PLAN.md sections 2, 7 and 8. Nothing is changed until the person says so on the review screen.

WIZ_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIZ_QDIR="$WIZ_HERE/quadlet"; WIZ_UDIR="${HS_LC_UNITDIR:-$HOME/.config/containers/systemd}"
WIZ_QR=1; WIZ_DRY=0; WIZ_YES=0; WIZ_REFUSED=0; WIZ_SETTINGS=""; WIZ_DROP=""

wiz_emoji() { case "$1" in media) printf '🎬' ;; photos) printf '📸' ;; files) printf '☁️' ;; monitoring) printf '📈' ;; settop) printf '📺' ;; nas) printf '📁' ;; console) printf '🖥️' ;; remote) printf '🌍' ;; backup) printf '🛟' ;; *) printf '•' ;; esac; }
# wiz_addr: this computer's address on the home network (not Podman's, Docker's or Tailscale's)
wiz_addr() {
  local a
  for a in $(hostname -I 2>/dev/null); do
    case "$a" in 10.88.*|10.89.*|172.17.*|100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*|*:*) continue ;; esac
    printf '%s' "$a"; return 0
  done
  printf 'this-computer'
}
# wiz_group_of KEY: which settings file a key belongs to (host, services, ...)
wiz_group_of() { local f; f="$(grep -l "^$1=" "$WIZ_HERE"/config/*.example.conf 2>/dev/null | head -1)"; [ -n "$f" ] || return 1; basename "$f" .example.conf; }

# ---- the screens ---------------------------------------------------------------------------------------------------------------------
# wiz_status: "Your server today", read-only
wiz_status() {
  local id st rc label sym addr k p line="" ids; addr="$(wiz_addr)"
  tui_banner "$(tui_emoji "🏠")$HS_BRAND_NAME" "your server today"
  echo
  ids="$(hs_mod_ids)"
  for id in $ids; do
    hs_mod_read "$id" >/dev/null || continue
    st="$(hs_mod_state "$WIZ_QDIR" "$WIZ_UDIR" "$id")"; rc="$(hs_receipt_get "$id" SOURCE)"
    case "$st" in
      running|installed) sym="$(tui_c green)$(tui_sym ok)$(tui_c reset)"; label="$st" ;;
      stopped|partial) sym="$(tui_c yellow)$(tui_sym warn)$(tui_c reset)"; label="$st" ;;
      found) sym="$(tui_sym dot)"; label="found: the software is here, nothing was set up by this project" ;;
      *) sym="$(tui_sym dot)"; label="not installed" ;;
    esac
    line="$(tui_emoji "$(wiz_emoji "$id")")$MOD_TITLE"
    printf ' %s %s\n      %s' "$sym" "$line" "$label"
    case "$rc" in installer) printf ' (installed by %s)' "$HS_BRAND_NAME" ;; inferred) printf ' (set up by hand)' ;; esac
    printf '\n'
    case "$st" in running|installed|stopped|partial)
      for k in $MOD_PORTS; do p="${!k:-}"; [ -n "$p" ] && printf '      %shttp://%s:%s%s\n' "$(tui_c accent)" "$addr" "$p" "$(tui_c reset)"; done ;; esac
  done
  echo
  tui_say "Add something:   $HS_BRAND_COMMAND add        Take something off:   $HS_BRAND_COMMAND remove        Fix what is broken:   $HS_BRAND_COMMAND repair"
}

# wiz_hardware: look at this computer and say what it means (the probe's decisions). Sets WIZ_REFUSED, WIZ_SETTINGS, WIZ_DROP.
wiz_hardware() {
  local facts decisions level id text effect mark
  WIZ_REFUSED=0; WIZ_SETTINGS=""; WIZ_DROP=""
  facts="$("$WIZ_HERE/scripts/probe.sh" --facts)"; decisions="$("$WIZ_HERE/scripts/probe.sh" --decide)"
  tui_say "I looked at this computer:"
  while IFS='|' read -r level id text effect; do
    [ -n "$level" ] || continue
    case "$level" in ok) mark="$(tui_c green)$(tui_sym ok)$(tui_c reset)" ;; info) mark="$(tui_sym dot)" ;; warn) mark="$(tui_c yellow)$(tui_sym warn)$(tui_c reset)" ;; refuse) mark="$(tui_c red)$(tui_sym err)$(tui_c reset)"; WIZ_REFUSED=1 ;; esac
    printf ' %s %s\n' "$mark" "$text"
    case "$effect" in set:*) WIZ_SETTINGS="$WIZ_SETTINGS ${effect#set:}" ;; drop:*) WIZ_DROP="$WIZ_DROP ${effect#drop:}" ;; esac
  done <<EOF
$decisions
EOF
  WIZ_SETTINGS="${WIZ_SETTINGS# }"; WIZ_DROP="${WIZ_DROP# }"
  : "$facts"
}
# wiz_write_settings: the hardware step's settings go into the wizard's own layer (never the person's files)
wiz_write_settings() {
  local kv key val g
  for kv in $WIZ_SETTINGS; do
    key="${kv%%=*}"; val="${kv#*=}"; g="$(wiz_group_of "$key")" || { tui_warn "I do not know the setting $key: left out."; continue; }
    hs_wizard_set "$g" "$key" "$val"
  done
}

# wiz_items MODE: the checklist items for a mode (wizard: every module that can be installed; add: not installed yet; remove: installed)
wiz_items() {
  local mode="$1" id st on label
  WIZ_ITEMS=()
  for id in $(hs_mod_ids); do
    hs_mod_read "$id" >/dev/null || continue
    st="$(hs_mod_state "$WIZ_QDIR" "$WIZ_UDIR" "$id")"
    case "$mode" in
      add)    case "$st" in absent|found) ;; *) continue ;; esac ;;
      remove) case "$st" in absent|found) continue ;; esac ;;
    esac
    on=0; case "$mode:$id" in wizard:media|wizard:photos|wizard:nas) on=1 ;; esac
    label="$(tui_emoji "$(wiz_emoji "$id")")$MOD_TITLE"
    WIZ_ITEMS+=("$id|$label|$MOD_SUMMARY (about $MOD_RAM_MB MB of memory; $MOD_DISK_NOTE)|$on")
  done
}

# wiz_remote_explain: remote access changes who can reach the server, so it gets a screen of its own before the question (plan section 3). Returns 0 for yes.
wiz_remote_explain() {
  tui_box "$(tui_emoji "🌍")Reaching your server when you are away from home" \
    "Tailscale makes a private, encrypted link between your own devices, so your phone can open your server from anywhere, as if it were at home. Nothing is opened on your router." "" \
    "$(tui_sym ok) Free for personal use (check their terms). No router settings; works behind any internet provider. Encrypted between your devices." "" \
    "$(tui_sym warn) You need an account with Google, Microsoft, GitHub or Apple. Tailscale (a company) then knows which devices you have and when they connect; it cannot read what they send." \
    "$(tui_sym warn) Every phone or laptop that should connect needs the Tailscale app, signed in to the same account." \
    "$(tui_sym warn) If someone takes over that account they can reach your server: use a strong password and two-step sign-in on it." \
    "$(tui_sym warn) By default every device on your account can open every service here, including ones with no login of their own (Prometheus, node-exporter)." "" \
    "$(tui_sym err) It is not a public link: you cannot send a friend an address. I will never turn on public sharing (Funnel), exit nodes or subnet routing."
  tui_say "You will sign in on your PHONE: I show a link and a QR code. No key or password is typed here or stored."
  tui_yesno "Set up Tailscale?" n
}
# wiz_prereq IDS: what the machine needs before the chosen modules can be installed, in WIZ_PKGS (apt packages), WIZ_LINGER (services at boot) and
# WIZ_GROUPS (graphics access); only for container modules (the others install their own packages). Sets nothing when the machine is ready.
WIZ_PKGS=""; WIZ_LINGER=0; WIZ_GROUPS=0
wiz_prereq() {
  local ids="$1" id cont=0 pk gpu=""
  WIZ_PKGS=""; WIZ_LINGER=0; WIZ_GROUPS=0
  for id in $ids; do hs_mod_read "$id" >/dev/null; [ "$MOD_KIND" = container ] && cont=1; done
  [ "$cont" = 1 ] || return 0
  for pk in podman curl; do _hs_pkg_installed "$pk" || WIZ_PKGS="$WIZ_PKGS $pk"; done
  case " $WIZ_SETTINGS " in *" HOST_GPU=intel "*) for pk in intel-media-va-driver vainfo; do _hs_pkg_installed "$pk" || WIZ_PKGS="$WIZ_PKGS $pk"; done; gpu=intel ;; esac
  WIZ_PKGS="${WIZ_PKGS# }"
  [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" = yes ] || WIZ_LINGER=1
  if [ -n "$gpu" ]; then id -nG 2>/dev/null | tr ' ' '\n' | grep -qx render && id -nG | tr ' ' '\n' | grep -qx video || WIZ_GROUPS=1; fi
}
# wiz_prereq_lines: the administrator steps in words, for the review screen
wiz_prereq_lines() {
  [ -z "$WIZ_PKGS" ] || printf 'Install the basics the containers need: %s (administrator rights)\n' "$WIZ_PKGS"
  [ "$WIZ_LINGER" = 0 ] || printf 'Let your services start by themselves at boot (administrator rights)\n'
  [ "$WIZ_GROUPS" = 0 ] || printf 'Let you use the graphics chip for video: add you to the render and video groups (administrator rights; takes effect after the next sign-in)\n'
}
# wiz_prereq_run: do them
wiz_prereq_run() {
  if [ -n "$WIZ_PKGS" ]; then
    tui_say "Installing the basics: $WIZ_PKGS"
    # shellcheck disable=SC2086
    sudo NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $WIZ_PKGS >/dev/null || { tui_err "I could not install $WIZ_PKGS. Nothing else was started."; return 1; }
  fi
  [ "$WIZ_LINGER" = 0 ] || sudo loginctl enable-linger "$(id -un)" || { tui_err "I could not turn on lingering, so your services would not start at boot. Nothing else was started."; return 1; }
  [ "$WIZ_GROUPS" = 0 ] || sudo usermod -aG render,video "$(id -un)" || tui_warn "I could not add you to the graphics groups: video will use the processor until you do."
  return 0
}
# wiz_review IDS: the plan in plain words; returns 0 if the person says go
wiz_review() {
  local ids="$1" id ram=0 addr k p lines=()
  addr="$(wiz_addr)"
  for id in $ids; do
    hs_mod_read "$id" >/dev/null; ram=$((ram + MOD_RAM_MB))
    lines+=("$(tui_emoji "$(wiz_emoji "$id")")$MOD_TITLE")
    for k in $MOD_PORTS; do p="${!k:-}"; [ -n "$p" ] && lines+=("      will be at http://$addr:$p"); done
  done
  wiz_prereq "$ids"
  local pre=(); while IFS= read -r a; do [ -z "$a" ] || pre+=("$a"); done < <(wiz_prereq_lines)
  tui_box "This is what I will do" "${lines[@]}" "" "About $ram MB of memory in all. Nothing is installed until you say yes." ${pre[@]+"" "First, with your administrator password:" "${pre[@]}"}
  [ -z "$WIZ_SETTINGS$WIZ_DROP" ] || tui_say "Because of this computer I will also set:  ${WIZ_SETTINGS:-nothing}${WIZ_DROP:+   and leave out: $WIZ_DROP}"
  [ "$WIZ_DRY" = 0 ] || { tui_say "(dry run: nothing will be changed)"; return 1; }
  [ "$WIZ_YES" = 1 ] && return 0
  tui_yesno "Go ahead and install?" n
}

# wiz_install IDS: hand over to the engine with the terminal attached (it may ask for sudo and for the passwords a person uses)
wiz_install() {
  local ids="$1" cont="" sys="" id extra=()
  for id in $ids; do hs_mod_read "$id" >/dev/null; if [ "$MOD_KIND" = system ]; then sys="$sys $id"; else cont="$cont $id"; fi; done
  wiz_write_settings
  wiz_prereq "$ids"; wiz_prereq_run || return 1
  export HS_DROP_UNITS="$WIZ_DROP"
  export HS_INTERNAL_PASSWORDS=generated   # the databases' passwords are made and kept, never asked for or shown: dominara db is the way in
  if [ -n "$sys" ]; then "$WIZ_HERE/scripts/module.sh" install ${sys# } || { tui_err "Something did not finish. Nothing else was started. Read the lines above, then run  $HS_BRAND_COMMAND add  again."; return 1; }; fi
  # HS_WIZARD_PASS: extra options for bootstrap.sh (tests use --no-start; a person never needs it)
  local pass=(); [ -z "${HS_WIZARD_PASS:-}" ] || { pass=(--); read -r -a extra <<< "$HS_WIZARD_PASS"; pass+=("${extra[@]}"); }
  if [ -n "$cont" ]; then "$WIZ_HERE/scripts/module.sh" install ${cont# } ${pass[@]+"${pass[@]}"} || { tui_err "The install stopped. Run  $HS_BRAND_COMMAND repair  after reading the lines above."; return 1; }; fi
  return 0
}

# wiz_next: "Your turn": what only you can do, with the ticks brought up to date, written to ~/SERVER-NEXT-STEPS.txt too
wiz_next() {
  local addr file; addr="$(wiz_addr)"
  tui_banner "$(tui_emoji "🙋")Your turn" "what is left for you"
  echo
  ns_render screen "$addr"
  if [ "$NS_ANY" = 0 ]; then tui_say "Nothing is installed yet, so there is nothing for you to do. Start with:  $HS_BRAND_COMMAND wizard"; return 0; fi
  file="$(ns_write_file "$addr")"
  tui_say "This list is saved in $file"
  [ -z "$NS_FIRST_TODO_URL" ] || { [ "$WIZ_QR" = 0 ] || ns_qr "$NS_FIRST_TODO_URL"; }
  tui_say "See it again, with the ticks brought up to date:  $HS_BRAND_COMMAND next"
}
wiz_done() { echo; wiz_next; }

# ---- the flows -----------------------------------------------------------------------------------------------------------------------
# wiz_pick MODE TITLE: a checklist; sets WIZ_PICKED; returns non-zero on back or quit
wiz_pick() {
  local mode="$1" title="$2"
  wiz_items "$mode"; WIZ_PICKED=""
  [ "${#WIZ_ITEMS[@]}" -gt 0 ] || return 2
  tui_checklist "$title" "${WIZ_ITEMS[@]}" || return 1
  WIZ_PICKED="$TUI_SELECTED"; return 0
}

wiz_flow_wizard() {
  tui_banner "$(tui_emoji "🏠")$HS_BRAND_NAME" "$HS_BRAND_TAGLINE"
  tui_box "" "I will ask what you want your server to do, then set it up for you. Nothing is installed until you say so at the end."
  wiz_hardware
  if [ "$WIZ_REFUSED" = 1 ]; then echo; tui_err "I cannot go on until that is fixed. Nothing was changed."; return 1; fi
  local any=0 id
  for id in $(hs_mod_ids); do hs_mod_read "$id" >/dev/null; case "$(hs_mod_state "$WIZ_QDIR" "$WIZ_UDIR" "$id")" in running|installed|stopped|partial) any=1 ;; esac; done
  if [ "$any" = 1 ]; then echo; tui_say "This server already has things installed."; wiz_status; return 0; fi
  echo; wiz_pick wizard "What should your server do for you?" || { tui_say "Nothing was changed."; return 0; }
  [ -n "$WIZ_PICKED" ] || { tui_say "You did not choose anything, so there is nothing to do. Nothing was changed."; return 0; }
  WIZ_PICKED="$(wiz_confirm_remote "$WIZ_PICKED")"
  [ -n "$WIZ_PICKED" ] || { tui_say "Nothing chosen, nothing changed."; return 0; }
  wiz_review "$WIZ_PICKED" || { tui_say "Nothing was changed."; return 0; }
  wiz_install "$WIZ_PICKED" || return 1
  wiz_done
}
# wiz_confirm_remote IDS: if remote access is among them, explain it and drop it unless the answer is yes; prints the ids to go on with
wiz_confirm_remote() {
  local ids="$1" id out=""
  case " $ids " in *" remote "*) wiz_remote_explain >&2 || { for id in $ids; do [ "$id" = remote ] || out="$out $id"; done; ids="${out# }"; tui_say "Remote access was left out. You can add it later:  $HS_BRAND_COMMAND add remote" >&2; } ;; esac
  printf '%s' "$ids"
}
wiz_flow_add() {
  if [ "$#" -gt 0 ]; then WIZ_PICKED="$*"; else
    wiz_pick add "What would you like to add?"; case $? in 2) tui_say "Everything is already installed."; return 0 ;; 1) tui_say "Nothing was changed."; return 0 ;; esac
  fi
  WIZ_PICKED="$(wiz_confirm_remote "$WIZ_PICKED")"
  [ -n "$WIZ_PICKED" ] || { tui_say "Nothing chosen, nothing changed."; return 0; }
  local hw; hw="$(mktemp)"; wiz_hardware > "$hw"   # to a file, not a sub-shell: the decisions have to stay in this shell
  if [ "$WIZ_REFUSED" = 1 ]; then tui_err "This computer cannot take that right now:"; cat "$hw"; rm -f "$hw"; return 1; fi
  rm -f "$hw"
  wiz_review "$WIZ_PICKED" || { tui_say "Nothing was changed."; return 0; }
  wiz_install "$WIZ_PICKED" || return 1
  wiz_done
}
wiz_flow_remove() {
  local ids="" flags=() a asked=0 del=0
  while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
      --confirm-delete|--copy-to) flags+=("$a"); [ $# -eq 0 ] || { flags+=("$1"); shift; } ;;   # these take a value
      -*) flags+=("$a") ;;
      *) ids="$ids $a" ;;
    esac
  done
  ids="${ids# }"
  if [ -z "$ids" ]; then
    wiz_pick remove "What would you like to take off this server?"; case $? in 2) tui_say "There is nothing installed to remove."; return 0 ;; 1) tui_say "Nothing was changed."; return 0 ;; esac
    ids="$WIZ_PICKED"
  fi
  [ -n "$ids" ] || { tui_say "Nothing chosen, nothing changed."; return 0; }
  # the question about the data is asked unless the person already answered it with a flag, or said --yes (then the safe answer, keep, is taken)
  for a in ${flags[@]+"${flags[@]}"}; do case "$a" in --delete-data|--keep-data) asked=1 ;; esac; done
  if [ "$asked" = 0 ] && [ "$WIZ_YES" = 0 ]; then
    tui_choose "What about your data (photos, files, settings) for these?" "keep|Remove it but KEEP my data (the safe choice)|Everything you stored stays where it is; adding it back later picks it up again." "delete|Remove it and DELETE its data too|This cannot be undone. You will be asked to type its name, and I can copy the data somewhere first." || { tui_say "Nothing was changed."; return 0; }
    [ "$TUI_CHOICE" != delete ] || del=1
    [ "$del" = 0 ] || flags+=(--delete-data)
  fi
  [ "$WIZ_DRY" = 0 ] || flags+=(--dry-run)
  [ "$WIZ_YES" = 0 ] || flags+=(--yes)
  # shellcheck disable=SC2086
  "$WIZ_HERE/scripts/module.sh" remove $ids ${flags[@]+"${flags[@]}"}
}
wiz_flow_repair() { "$WIZ_HERE/scripts/module.sh" repair "$@"; }
