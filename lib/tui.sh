#!/usr/bin/env bash
# The terminal library for the wizard: banner, boxes, colours, lists, questions, passwords, progress. Pure Bash and ANSI: nothing to install first.
# Design: docs/WIZARD_PLAN.md section 9. Source it, call tui_init once, then use the tui_* functions. It draws on stdout and reads keys from stdin.
#
# It degrades instead of breaking: no colour when NO_COLOR is set, TERM is dumb, or output is not a terminal; ASCII borders when the locale is not UTF-8;
# no emoji on the Linux text console or in plain mode; the same lists with number keys when raw key reading is not available; --plain for line-by-line output.
#
# Answers come back in variables (never through command substitution, so nothing is run in a sub-shell that could lose a key or the screen):
#   TUI_NAV      ok | back | quit        what the person asked for (b goes back, q quits)
#   TUI_SELECTED space-separated ids     after tui_checklist
#   TUI_CHOICE   one id                  after tui_choose
#   TUI_TEXT     what was typed          after tui_ask
#   TUI_SECRET   a password              after tui_password: use it, then `unset TUI_SECRET`. It is never printed.
# Return codes: 0 = an answer was given, 10 = back, 11 = quit (the same as TUI_NAV).
# Bash 4 or newer (the server's), no associative arrays.

TUI_NAV=ok; TUI_SELECTED=""; TUI_CHOICE=""; TUI_TEXT=""; TUI_SECRET=""
TUI_PLAIN=0; TUI_COLORS=0; TUI_UNICODE=0; TUI_EMOJI=0; TUI_RAW=0; TUI_WIDTH=80; TUI_HELP=""

# ---- what this terminal can do -----------------------------------------------------------------------------------------------------
# tui_init [--plain]
tui_init() {
  local loc
  TUI_PLAIN=0; [ "${1:-}" = --plain ] && TUI_PLAIN=1
  TUI_COLORS=0; TUI_UNICODE=0; TUI_EMOJI=0; TUI_RAW=0
  if [ "$TUI_PLAIN" = 0 ] && [ -t 1 ] && [ -z "${NO_COLOR+x}" ] && [ "${TERM:-dumb}" != dumb ]; then
    case "$TERM" in *256color*|*direct*) TUI_COLORS=256 ;; *) TUI_COLORS=8 ;; esac
  fi
  loc="${LC_ALL:-${LC_CTYPE:-${LANG:-}}}"
  case "$loc" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) [ "$TUI_PLAIN" = 0 ] && TUI_UNICODE=1 ;; esac
  # the Linux text console draws boxes but not emoji
  if [ "$TUI_UNICODE" = 1 ] && [ "${TERM:-dumb}" != linux ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${TUI_NO_EMOJI+x}" ]; then TUI_EMOJI=1; fi
  # raw key reading needs a real terminal on both sides
  if [ "$TUI_PLAIN" = 0 ] && [ -t 0 ] && [ -t 1 ] && [ "${TERM:-dumb}" != dumb ]; then TUI_RAW=1; fi
  tui_measure
}

# tui_measure: the width follows the window (never under 40, never over 100: long lines are hard to read)
tui_measure() {
  local w="${COLUMNS:-}"
  if [ -z "$w" ] && [ -t 1 ]; then w="$(stty size 2>/dev/null | awk '{print $2}')"; fi
  case "$w" in ''|*[!0-9]*) w=80 ;; esac
  [ "$w" -ge 40 ] || w=40; [ "$w" -le 100 ] || w=100
  TUI_WIDTH="$w"
}

# ---- looks -------------------------------------------------------------------------------------------------------------------------
# tui_c NAME: the escape for a style, or nothing when there are no colours
tui_c() {
  [ "$TUI_COLORS" != 0 ] || return 0
  case "$1" in
    reset) printf '\033[0m' ;; bold) printf '\033[1m' ;; dim) printf '\033[2m' ;;
    red) printf '\033[31m' ;; green) printf '\033[32m' ;; yellow) printf '\033[33m' ;; blue) printf '\033[34m' ;; cyan) printf '\033[36m' ;;
    accent) if [ "$TUI_COLORS" = 256 ]; then printf '\033[38;5;75m'; else printf '\033[36m'; fi ;;
  esac
}
# tui_sym NAME: ok warn err dot arrow cursor (a symbol, or its ASCII twin)
tui_sym() {
  if [ "$TUI_UNICODE" = 1 ]; then
    case "$1" in ok) printf '✔' ;; warn) printf '⚠' ;; err) printf '✘' ;; dot) printf '·' ;; arrow) printf '→' ;; cursor) printf '❯' ;; esac
  else
    case "$1" in ok) printf '[ok]' ;; warn) printf '[!]' ;; err) printf '[x]' ;; dot) printf '-' ;; arrow) printf '->' ;; cursor) printf '>' ;; esac
  fi
}
# tui_emoji CHARACTER: the emoji and a space, or nothing where it would not draw
tui_emoji() { [ "$TUI_EMOJI" = 1 ] && printf '%s ' "$1"; return 0; }

# tui_dispw TEXT: how many columns the text takes (an emoji takes two, a variation selector none). Result in TUI_W.
tui_dispw() {
  local s="$1" i ch cp n=0
  if [ "$TUI_UNICODE" = 0 ]; then TUI_W=${#s}; return 0; fi
  for ((i=0; i<${#s}; i++)); do
    ch="${s:i:1}"; printf -v cp '%d' "'$ch" 2>/dev/null || cp=0
    if [ "$cp" -ge 127744 ]; then n=$((n+2)); elif [ "$cp" = 65039 ] || [ "$cp" = 8205 ]; then :; else n=$((n+1)); fi
  done
  TUI_W=$n
}
# tui_wrap TEXT [WIDTH]: the text in lines no wider than WIDTH, on stdout. A leading indent is kept on every line.
tui_wrap() {
  local text="$1" width="${2:-$TUI_WIDTH}" indent word line="" w
  # a line that already fits is left exactly as written (spaces used to line things up in columns stay)
  tui_dispw "$text"; if [ "$TUI_W" -le "$width" ]; then printf '%s\n' "$text"; return 0; fi
  indent="${text%%[! ]*}"
  for word in $text; do
    if [ -z "$line" ]; then line="$indent$word"; continue; fi
    tui_dispw "$line $word"; w=$TUI_W
    if [ "$w" -le "$width" ]; then line="$line $word"; else printf '%s\n' "$line"; line="$indent$word"; fi
  done
  printf '%s\n' "$line"
}

# _tui_trunc TEXT WIDTH: the text cut to fit in WIDTH columns (with "..." when it was cut), so a line never wraps onto a second row
_tui_trunc() {
  local s="$1" w="$2" i out="" cw=0 ch c
  tui_dispw "$s"; if [ "$TUI_W" -le "$w" ]; then printf '%s' "$s"; return 0; fi
  for ((i=0; i<${#s}; i++)); do
    ch="${s:i:1}"; tui_dispw "$ch"; c=$TUI_W
    [ $((cw + c)) -le $((w - 3)) ] || break
    out="$out$ch"; cw=$((cw + c))
  done
  printf '%s...' "$out"
}

# ---- saying things -----------------------------------------------------------------------------------------------------------------
tui_say()  { printf '%s\n' "$*"; }
tui_ok()   { printf '%s%s%s %s\n' "$(tui_c green)" "$(tui_sym ok)" "$(tui_c reset)" "$*"; }
tui_warn() { printf '%s%s%s %s\n' "$(tui_c yellow)" "$(tui_sym warn)" "$(tui_c reset)" "$*"; }
tui_err()  { printf '%s%s%s %s\n' "$(tui_c red)" "$(tui_sym err)" "$(tui_c reset)" "$*"; }
tui_rule() { local n=$TUI_WIDTH ch='-'; [ "$TUI_UNICODE" = 1 ] && ch='─'; local i line=""; for ((i=0; i<n; i++)); do line="$line$ch"; done; printf '%s%s%s\n' "$(tui_c dim)" "$line" "$(tui_c reset)"; }

# tui_box TITLE LINE...: a box (or, in plain mode, a heading and indented lines). Every LINE is wrapped to the width.
tui_box() {
  local title="$1" inner line wrapped pad i tl tr bl br h v top bottom
  shift
  if [ "$TUI_PLAIN" = 1 ]; then
    [ -z "$title" ] || printf '%s\n' "$title"
    for line in "$@"; do tui_wrap "$line" "$((TUI_WIDTH - 2))" | sed 's/^/  /'; done
    return 0
  fi
  if [ "$TUI_UNICODE" = 1 ]; then tl='╭'; tr='╮'; bl='╰'; br='╯'; h='─'; v='│'; else tl='+'; tr='+'; bl='+'; br='+'; h='-'; v='|'; fi
  inner=$((TUI_WIDTH - 4))
  top=""; for ((i=0; i<TUI_WIDTH-2; i++)); do top="$top$h"; done; bottom="$top"
  if [ -n "$title" ]; then
    tui_dispw "$title"; local tw=$TUI_W
    top="$h $title "; for ((i=tw+3; i<TUI_WIDTH-2; i++)); do top="$top$h"; done
  fi
  printf '%s%s%s%s\n' "$(tui_c accent)" "$tl" "$top" "$tr$(tui_c reset)"
  for line in "$@"; do
    if [ -z "$line" ]; then wrapped=""; else wrapped="$(tui_wrap "$line" "$inner")"; fi
    [ -n "$line" ] || wrapped=" "
    while IFS= read -r wl || [ -n "$wl" ]; do
      tui_dispw "$wl"; pad=$((inner - TUI_W)); [ "$pad" -ge 0 ] || pad=0
      printf '%s%s%s %s%*s %s%s%s\n' "$(tui_c accent)" "$v" "$(tui_c reset)" "$wl" "$pad" "" "$(tui_c accent)" "$v" "$(tui_c reset)"
    done <<EOF
$wrapped
EOF
  done
  printf '%s%s%s%s\n' "$(tui_c accent)" "$bl" "$bottom" "$br$(tui_c reset)"
}
# tui_banner NAME [STEP]: the title box shown at the start of a screen
tui_banner() {
  local name="$1" step="${2:-}" inner a b pad
  if [ "$TUI_PLAIN" = 1 ]; then if [ -n "$step" ]; then printf '%s  (%s)\n' "$name" "$step"; else printf '%s\n' "$name"; fi; return 0; fi
  inner=$((TUI_WIDTH - 4)); tui_dispw "$name"; a=$TUI_W; tui_dispw "$step"; b=$TUI_W; pad=$((inner - a - b)); [ "$pad" -ge 1 ] || pad=1
  tui_box "" "$name$(printf '%*s' "$pad" '')$step"
}

# ---- keys ----------------------------------------------------------------------------------------------------------------------------
# tui_readkey: one key press into TUI_KEY: up down space enter help back quit eof, a digit as itself, anything else as other
tui_readkey() {
  local k rest
  TUI_KEY=other
  IFS= read -rsn1 k || { TUI_KEY=eof; return 0; }
  case "$k" in
    $'\033') IFS= read -rsn2 -t 0.05 rest || rest=""; case "$rest" in '[A') TUI_KEY=up ;; '[B') TUI_KEY=down ;; *) TUI_KEY=other ;; esac ;;
    '') TUI_KEY=enter ;; ' ') TUI_KEY=space ;; '?') TUI_KEY=help ;;
    q|Q) TUI_KEY=quit ;; b|B) TUI_KEY=back ;; k) TUI_KEY=up ;; j) TUI_KEY=down ;;
    [0-9]) TUI_KEY="$k" ;;
  esac
}
# tui_guard: leave the terminal tidy and say nothing was changed if the person presses Ctrl-C
tui_guard() {
  trap 'tui_restore; printf "\n%s\n" "You pressed Ctrl-C. Nothing was changed."; exit 130' INT TERM
}
tui_restore() { [ -t 1 ] && printf '\033[?25h'; [ -t 0 ] && stty sane 2>/dev/null; return 0; }

# _tui_item FIELD LINE: a field of "id|label|help|default"
_tui_item() { local IFS='|'; local -a f; read -r -a f <<< "$2"; case "$1" in id) printf '%s' "${f[0]:-}" ;; label) printf '%s' "${f[1]:-}" ;; help) printf '%s' "${f[2]:-}" ;; def) printf '%s' "${f[3]:-0}" ;; esac; }

# tui_checklist TITLE ITEM...  where ITEM is "id|label|help|1" (1 = ticked to start). Sets TUI_SELECTED and TUI_NAV.
tui_checklist() {
  local title="$1" n i cur=0 first=1 ticks="" key lines
  shift; local -a items=("$@")
  n=${#items[@]}; for ((i=0; i<n; i++)); do ticks="$ticks$(_tui_item def "${items[i]}")"; done
  TUI_NAV=ok
  if [ "$TUI_RAW" = 0 ]; then _tui_checklist_numbers "$title" "$ticks" "${items[@]}"; return $?; fi
  # Every frame is exactly the same number of rows, however long the texts are: each line is cut to the width of the window (a line that wrapped
  # would be two rows, and moving the cursor up by the wrong number leaves a copy of the title behind on every key press), and the explanation is
  # always as many rows as the longest one.
  local tw=$((TUI_WIDTH - 1)) hmax=1 hl help_i frame
  local -a helps=()
  for ((i=0; i<n; i++)); do
    helps[i]="$(tui_wrap "$(_tui_item help "${items[i]}")" "$((tw - 2))")"
    hl="$(printf '%s\n' "${helps[i]}" | grep -c '')"; [ "$hl" -le "$hmax" ] || hmax="$hl"
  done
  frame=$((1 + n + 1 + hmax))
  printf '\033[?25l'
  while :; do
    [ "$first" = 1 ] || printf '\033[%dA' "$frame"
    first=0
    printf '\033[2K %s%s%s\n' "$(tui_c bold)" "$(_tui_trunc "$title   (up and down move, space ticks, enter is done, ? explains, b back, q quit)" "$((tw - 1))")" "$(tui_c reset)"
    for ((i=0; i<n; i++)); do
      local mark="[ ]"; [ "${ticks:i:1}" = 1 ] && mark="[x]"
      local pointer=" "; [ "$i" = "$cur" ] && pointer="$(tui_c accent)$(tui_sym cursor)$(tui_c reset)"
      printf '\033[2K  %s %s %s\n' "$pointer" "$mark" "$(_tui_trunc "$(_tui_item label "${items[i]}")" "$((tw - 8))")"
    done
    printf '\033[2K\n'
    help_i=0
    while IFS= read -r hl; do printf '\033[2K  %s%s%s\n' "$(tui_c dim)" "$hl" "$(tui_c reset)"; help_i=$((help_i + 1)); done <<< "${helps[cur]}"
    while [ "$help_i" -lt "$hmax" ]; do printf '\033[2K\n'; help_i=$((help_i + 1)); done
    tui_readkey; key="$TUI_KEY"
    case "$key" in
      up) [ "$cur" -gt 0 ] && cur=$((cur-1)) ;; down) [ "$cur" -lt $((n-1)) ] && cur=$((cur+1)) ;;
      space) if [ "${ticks:cur:1}" = 1 ]; then ticks="${ticks:0:cur}0${ticks:cur+1}"; else ticks="${ticks:0:cur}1${ticks:cur+1}"; fi ;;
      enter) break ;; back) TUI_NAV=back; break ;; quit|eof) TUI_NAV=quit; break ;;
    esac
  done
  printf '\033[?25h'
  TUI_SELECTED=""; for ((i=0; i<n; i++)); do [ "${ticks:i:1}" = 1 ] && TUI_SELECTED="$TUI_SELECTED $(_tui_item id "${items[i]}")"; done
  TUI_SELECTED="${TUI_SELECTED# }"
  case "$TUI_NAV" in back) return 10 ;; quit) return 11 ;; esac; return 0
}
# the same list for a terminal with no raw keys: type the numbers to switch
_tui_checklist_numbers() {
  local title="$1" ticks="$2" i n tok line num
  shift 2; local -a items=("$@"); n=${#items[@]}
  while :; do
    printf '\n%s\n' "$title"
    for ((i=0; i<n; i++)); do local mark="[ ]"; [ "${ticks:i:1}" = 1 ] && mark="[x]"; printf '  %d. %s %s\n' "$((i+1))" "$mark" "$(_tui_item label "${items[i]}")"; done
    printf 'Type the numbers to switch (for example: 1 3), ? and a number to explain it, b to go back, q to quit, Enter when done: '
    IFS= read -r line || { TUI_NAV=quit; return 11; }
    case "$line" in
      '') break ;; b|B) TUI_NAV=back; return 10 ;; q|Q) TUI_NAV=quit; return 11 ;;
      '?'*) num="${line#\?}"; num="${num// /}"; case "$num" in ''|*[!0-9]*) printf 'Type ? and the number of the item, for example ?2\n' ;; *) if [ "$num" -ge 1 ] && [ "$num" -le "$n" ]; then printf '  %s\n' "$(_tui_item help "${items[num-1]}")"; else printf 'There is no item %s.\n' "$num"; fi ;; esac ;;
      *) for tok in $line; do
           case "$tok" in ''|*[!0-9]*) printf 'I did not understand "%s". ' "$tok" ;; *)
             if [ "$tok" -ge 1 ] && [ "$tok" -le "$n" ]; then local idx=$((tok-1)); if [ "${ticks:idx:1}" = 1 ]; then ticks="${ticks:0:idx}0${ticks:idx+1}"; else ticks="${ticks:0:idx}1${ticks:idx+1}"; fi
             else printf 'There is no item %s. ' "$tok"; fi ;; esac
         done ;;
    esac
  done
  TUI_SELECTED=""; for ((i=0; i<n; i++)); do [ "${ticks:i:1}" = 1 ] && TUI_SELECTED="$TUI_SELECTED $(_tui_item id "${items[i]}")"; done
  TUI_SELECTED="${TUI_SELECTED# }"; TUI_NAV=ok; return 0
}

# tui_choose TITLE ITEM...  (one answer, "id|label|help"): sets TUI_CHOICE. The first item is the default.
tui_choose() {
  local title="$1" n i line num
  shift; local -a items=("$@"); n=${#items[@]}
  TUI_NAV=ok
  while :; do
    printf '\n%s\n' "$title"
    for ((i=0; i<n; i++)); do printf '  %d. %s\n' "$((i+1))" "$(_tui_item label "${items[i]}")"; done
    printf 'Type a number (? and a number explains it, b back, q quit, Enter picks 1): '
    IFS= read -r line || { TUI_NAV=quit; return 11; }
    case "$line" in
      '') TUI_CHOICE="$(_tui_item id "${items[0]}")"; return 0 ;; b|B) TUI_NAV=back; return 10 ;; q|Q) TUI_NAV=quit; return 11 ;;
      '?'*) num="${line#\?}"; num="${num// /}"; case "$num" in ''|*[!0-9]*) ;; *) [ "$num" -ge 1 ] && [ "$num" -le "$n" ] && printf '  %s\n' "$(_tui_item help "${items[num-1]}")" ;; esac ;;
      *[!0-9]*) printf 'Please type one of the numbers.\n' ;;
      *) if [ "$line" -ge 1 ] && [ "$line" -le "$n" ]; then TUI_CHOICE="$(_tui_item id "${items[line-1]}")"; return 0; else printf 'There is no item %s.\n' "$line"; fi ;;
    esac
  done
}

# tui_yesno PROMPT [y|n]: 0 for yes, 1 for no. ? shows TUI_HELP. b goes back (returns 10), q quits (returns 11). Enter takes the default (n unless told).
tui_yesno() {
  local prompt="$1" def="${2:-n}" hint line
  hint="y/N"; [ "$def" = y ] && hint="Y/n"
  TUI_NAV=ok
  while :; do
    printf '%s [%s] ' "$prompt" "$hint"
    IFS= read -r line || { TUI_NAV=quit; return 11; }
    case "$line" in
      '') [ "$def" = y ] && return 0; return 1 ;;
      y|Y|yes|YES|Yes) return 0 ;; n|N|no|NO|No) return 1 ;;
      '?') if [ -n "$TUI_HELP" ]; then tui_wrap "  $TUI_HELP" "$TUI_WIDTH"; else printf '  No more help for this one.\n'; fi ;;
      b|B) TUI_NAV=back; return 10 ;; q|Q) TUI_NAV=quit; return 11 ;;
      *) printf 'Please type y or n.\n' ;;
    esac
  done
}

# tui_ask PROMPT [DEFAULT]: a line of text into TUI_TEXT
tui_ask() {
  local prompt="$1" def="${2:-}" line
  TUI_NAV=ok
  if [ -n "$def" ]; then printf '%s [%s] ' "$prompt" "$def"; else printf '%s ' "$prompt"; fi
  IFS= read -r line || { TUI_NAV=quit; return 11; }
  case "$line" in b|B) TUI_NAV=back; return 10 ;; q|Q) TUI_NAV=quit; return 11 ;; esac
  [ -n "$line" ] || line="$def"
  TUI_TEXT="$line"; return 0
}

# tui_password PROMPT RULE_FUNCTION: asks twice, hidden. RULE_FUNCTION VALUE prints what is wrong and returns 1, or returns 0. Result in TUI_SECRET.
tui_password() {
  local prompt="$1" rule="${2:-}" a b why
  TUI_NAV=ok; TUI_SECRET=""
  while :; do
    printf '%s (typing is hidden): ' "$prompt"; IFS= read -rs a || { printf '\n'; TUI_NAV=quit; return 11; }; printf '\n'
    if [ -n "$rule" ] && ! why="$("$rule" "$a")"; then printf '%s\n' "$why"; continue; fi
    printf 'Type it again: '; IFS= read -rs b || { printf '\n'; TUI_NAV=quit; return 11; }; printf '\n'
    if [ "$a" = "$b" ]; then TUI_SECRET="$a"; return 0; fi
    printf 'Those two did not match. Let us try again.\n'
  done
}

# ---- progress ------------------------------------------------------------------------------------------------------------------------
# tui_progress CURRENT TOTAL LABEL: a bar and a friendly line. On a terminal it redraws one line; otherwise it prints a line per step.
tui_progress() {
  local cur="$1" total="$2" label="$3" barw=24 filled i bar="" full empty pct
  [ "$total" -gt 0 ] || total=1
  filled=$((cur * barw / total)); pct=$((cur * 100 / total))
  if [ "$TUI_UNICODE" = 1 ]; then full='█'; empty='░'; else full='#'; empty='.'; fi
  for ((i=0; i<barw; i++)); do if [ "$i" -lt "$filled" ]; then bar="$bar$full"; else bar="$bar$empty"; fi; done
  if [ "$TUI_RAW" = 1 ]; then printf '\r\033[2K%s%s%s %3d%%  %s (%d of %d)' "$(tui_c accent)" "$bar" "$(tui_c reset)" "$pct" "$label" "$cur" "$total"; [ "$cur" -lt "$total" ] || printf '\n'
  else printf '[%d of %d] %s\n' "$cur" "$total" "$label"; fi
}
# tui_spin PID LABEL: shows that something is working until process PID ends; returns its exit status
tui_spin() {
  local pid="$1" label="$2" frames i=0 f
  if [ "$TUI_RAW" = 0 ]; then printf '%s ...\n' "$label"; wait "$pid"; return $?; fi
  if [ "$TUI_UNICODE" = 1 ]; then frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'; else frames='|/-\'; fi
  while kill -0 "$pid" 2>/dev/null; do f="${frames:i%${#frames}:1}"; printf '\r%s%s%s %s' "$(tui_c accent)" "$f" "$(tui_c reset)" "$label"; i=$((i+1)); sleep 0.1; done
  printf '\r\033[2K'; wait "$pid"
}
