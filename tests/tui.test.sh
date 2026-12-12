#!/usr/bin/env bash
# lib/tui.sh: the wizard's terminal library. Pure functions are tested directly; keys, colours and Ctrl-C through a real pseudo-terminal (tests/pty_run.py).
. "$(dirname "$0")/lib.sh"
TUI="$REPO/lib/tui.sh"
# T 'code' : run code with the library loaded, in a UTF-8 locale, no terminal on either side
T()  { run env LC_ALL=C.UTF-8 TERM=xterm-256color COLUMNS=80 bash -c ". '$TUI'; $1"; }
# TI 'input' 'code' : the same with typed input
TI() { run_in "$1" env LC_ALL=C.UTF-8 TERM=xterm-256color COLUMNS=80 bash -c ". '$TUI'; $2"; }
# P 'keys...' 'code' : run code on a real terminal 80 wide; the first arguments are pty_run options
PT() { local code="$1"; shift; run_pty --timeout 15 "$@" -- env LC_ALL=C.UTF-8 TERM=xterm-256color COLUMNS=80 bash -c ". '$TUI'; $code"; }

# ---- what the terminal can do ----
test_no_colour_when_output_is_not_a_terminal_or_NO_COLOR_is_set_or_the_terminal_is_dumb() {
  T 'tui_init; echo "colors=$TUI_COLORS raw=$TUI_RAW"'; assert_out "colors=0 raw=0"
  PT 'tui_init; echo "colors=$TUI_COLORS"'; assert_out "colors=256"
  run_pty --timeout 15 -- env NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm-256color bash -c ". '$TUI'; tui_init; echo colors=\$TUI_COLORS"; assert_out "colors=0"
  run_pty --timeout 15 -- env LC_ALL=C.UTF-8 TERM=dumb bash -c ". '$TUI'; tui_init; echo colors=\$TUI_COLORS raw=\$TUI_RAW"; assert_out "colors=0 raw=0"
  run_pty --timeout 15 -- env LC_ALL=C.UTF-8 TERM=xterm bash -c ". '$TUI'; tui_init; echo colors=\$TUI_COLORS"; assert_out "colors=8"
}
test_unicode_and_emoji_follow_the_locale_the_console_and_plain_mode() {
  T 'tui_init; echo "u=$TUI_UNICODE e=$TUI_EMOJI"'; assert_out "u=1 e=1"
  run env LC_ALL=C TERM=xterm bash -c ". '$TUI'; tui_init; echo \"u=\$TUI_UNICODE e=\$TUI_EMOJI sym=\$(tui_sym ok)\""; assert_out "u=0 e=0 sym=[ok]"
  run env LC_ALL=C.UTF-8 TERM=linux bash -c ". '$TUI'; tui_init; echo \"u=\$TUI_UNICODE e=\$TUI_EMOJI\""; assert_out "u=1 e=0"
  T 'tui_init --plain; echo "u=$TUI_UNICODE e=$TUI_EMOJI c=$TUI_COLORS raw=$TUI_RAW plain=$TUI_PLAIN"'; assert_out "u=0 e=0 c=0 raw=0 plain=1"
  T 'tui_init; tui_emoji "🎬"; echo end'; assert_out "🎬 end"
  T 'tui_init --plain; tui_emoji "🎬"; echo end'; assert_eq "end" "$O" "no emoji in plain mode"
}
test_the_width_follows_the_window_within_sensible_limits() {
  local w; for w in "20:40" "500:100" "abc:80" "63:63"; do run env COLUMNS="${w%%:*}" bash -c ". '$TUI'; tui_init; echo \$TUI_WIDTH"; assert_eq "${w##*:}" "$O" "COLUMNS=${w%%:*}"; done
}
test_display_width_counts_an_emoji_as_two_columns_and_text_marks_as_one() {
  T 'tui_init; tui_dispw "abc"; echo $TUI_W; tui_dispw "🎬 a"; echo $TUI_W; tui_dispw "✔ ok"; echo $TUI_W'; assert_eq "3 4 4" "$(echo $O)"
}
test_a_line_that_fits_keeps_its_column_spacing_and_the_banner_puts_the_step_at_the_right() {
  T 'tui_init; tui_wrap "a      b" 40'; assert_eq "a      b" "$O"
  T 'tui_init; tui_banner "Home Server Wizard" "step 1 of 7"'; assert_out "Home Server Wizard"; assert_out "step 1 of 7 │"
  assert_eq "3" "$(printf '%s\n' "$O" | wc -l | tr -d ' ')" "a banner is three lines"
  T 'tui_init --plain; tui_banner "Home Server Wizard" "step 1 of 7"'; assert_eq "Home Server Wizard  (step 1 of 7)" "$O"
}
test_text_wraps_to_the_width_and_keeps_its_indent() {
  T 'tui_init; tui_wrap "  aaa bbb ccc ddd eee" 12'; assert_eq "  aaa bbb
  ccc ddd
  eee" "$O"
  T 'tui_init; tui_wrap "short" 40'; assert_eq "short" "$O"
}

# ---- boxes ----
test_every_line_of_a_box_is_exactly_as_wide_as_the_window_even_with_emoji() {
  T 'tui_init; tui_box "🏠 Title" "I will ask what you want your server to do, then set it up for you. Nothing is installed until you say so." "" "  ✔ Intel graphics     🎬 video" | while IFS= read -r l; do tui_dispw "$l"; echo "$TUI_W"; done'
  assert_eq "" "$(printf '%s\n' "$O" | grep -vx 80 || true)" "every line is 80 columns"; assert_eq "6" "$(printf '%s\n' "$O" | wc -l | tr -d ' ')" "the box has the lines expected"
  T 'tui_init; tui_box "🏠 Title" "hello"'; assert_out "Title"; assert_out "╭"; assert_out "╯"
}
test_without_unicode_a_box_is_drawn_with_plain_characters() {
  run env LC_ALL=C TERM=xterm COLUMNS=60 bash -c ". '$TUI'; tui_init; tui_box Title 'a line'"; assert_out "+- Title"; assert_out "| a line"; assert_not_out "╭"
  assert_eq "1" "$(printf '%s\n' "$O" | awk '{ if (length($0)!=60) bad=1 } END {print !bad}')" "all lines 60 wide"
}
test_plain_mode_has_no_box_at_all() {
  T 'tui_init --plain; tui_box "Title" "first line" "second line"'; assert_eq "Title
  first line
  second line" "$O"
}
test_ok_warn_and_err_have_symbols_and_ascii_twins() {
  T 'tui_init; tui_ok done; tui_warn careful; tui_err broke'; assert_out "✔ done"; assert_out "⚠ careful"; assert_out "✘ broke"
  T 'tui_init --plain; tui_ok done; tui_err broke'; assert_out "[ok] done"; assert_out "[x] broke"
}

# ---- lists, questions ----
ITEMS='"media|Stream my movies|Jellyfin, your own Netflix.|1" "photos|Back up photos|Immich.|0" "files|Replace Drive|Nextcloud.|0"'
test_a_checklist_without_raw_keys_takes_numbers_and_starts_with_the_defaults() {
  TI $'\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"nav=\$TUI_NAV sel=\$TUI_SELECTED\""; assert_out "nav=ok sel=media"; assert_out "1. [x] Stream my movies"; assert_out "2. [ ] Back up photos"
  TI $'2 3\n\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"sel=\$TUI_SELECTED\""; assert_out "sel=media photos files"
  TI $'1 1 2\n\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"sel=\$TUI_SELECTED\""; assert_out "sel=media photos"
}
test_a_checklist_explains_an_item_goes_back_and_quits() {
  TI $'?2\n\n' "tui_init; tui_checklist 'What?' $ITEMS; echo done"; assert_out "Immich."
  TI $'b\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"rc=\$? nav=\$TUI_NAV\""; assert_out "rc=10 nav=back"
  TI $'q\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"rc=\$? nav=\$TUI_NAV\""; assert_out "rc=11 nav=quit"
  T "tui_init; tui_checklist 'What?' $ITEMS; echo \"rc=\$? nav=\$TUI_NAV\""; assert_out "rc=11 nav=quit"
}
test_a_checklist_says_what_it_did_not_understand() {
  TI $'7 x\n\n' "tui_init; tui_checklist 'What?' $ITEMS; echo \"sel=\$TUI_SELECTED\""; assert_out "There is no item 7"; assert_out 'I did not understand "x"'; assert_out "sel=media"
}
test_choose_takes_the_first_by_default_a_number_and_explains() {
  local C='"a|Alpha|About alpha." "b|Bravo|About bravo."'
  TI $'\n' "tui_init; tui_choose 'Pick' $C; echo \"c=\$TUI_CHOICE\""; assert_out "c=a"
  TI $'2\n' "tui_init; tui_choose 'Pick' $C; echo \"c=\$TUI_CHOICE\""; assert_out "c=b"
  TI $'?2\n9\nx\n1\n' "tui_init; tui_choose 'Pick' $C; echo \"c=\$TUI_CHOICE\""; assert_out "About bravo."; assert_out "There is no item 9"; assert_out "Please type one of the numbers"; assert_out "c=a"
  TI $'b\n' "tui_init; tui_choose 'Pick' $C; echo \"rc=\$?\""; assert_out "rc=10"
}
test_yes_no_has_a_default_help_and_navigation() {
  TI $'\n' 'tui_init; tui_yesno "Install it?" ; echo "rc=$?"'; assert_out "[y/N]"; assert_out "rc=1"
  TI $'\n' 'tui_init; tui_yesno "Install it?" y; echo "rc=$?"'; assert_out "[Y/n]"; assert_out "rc=0"
  TI $'yes\n' 'tui_init; tui_yesno "Q?"; echo "rc=$?"'; assert_out "rc=0"
  TI $'maybe\n?\nn\n' 'tui_init; TUI_HELP="It uses 1 GB of memory."; tui_yesno "Q?"; echo "rc=$?"'; assert_out "Please type y or n"; assert_out "It uses 1 GB of memory."; assert_out "rc=1"
  TI $'b\n' 'tui_init; tui_yesno "Q?"; echo "rc=$? nav=$TUI_NAV"'; assert_out "rc=10 nav=back"
  TI $'q\n' 'tui_init; tui_yesno "Q?"; echo "rc=$? nav=$TUI_NAV"'; assert_out "rc=11 nav=quit"
}
test_ask_uses_the_default_and_passes_back_and_quit() {
  TI $'\n' 'tui_init; tui_ask "Name?" fred; echo "t=$TUI_TEXT"'; assert_out "[fred]"; assert_out "t=fred"
  TI $'sam\n' 'tui_init; tui_ask "Name?" fred; echo "t=$TUI_TEXT"'; assert_out "t=sam"
}

# ---- passwords ----
rule() { case "$1" in ????????????*) return 0 ;; *) echo "Too short: use 12 or more characters."; return 1 ;; esac; }
test_a_password_is_asked_twice_checked_against_the_rule_and_never_printed() {
  TI $'short\nlongenoughsecret1\nlongenoughsecret1\n' "rule() { case \"\$1\" in ????????????*) return 0 ;; *) echo 'Too short: use 12 or more characters.'; return 1 ;; esac; }; tui_init; tui_password 'Password' rule; echo \"rc=\$? len=\${#TUI_SECRET}\""
  assert_out "Too short: use 12 or more characters."; assert_out "rc=0 len=17"; assert_not_out "longenoughsecret1"
  TI $'longenoughsecret1\nsomethingelse12\nlongenoughsecret1\nlongenoughsecret1\n' "tui_init; tui_password 'Password'; echo \"rc=\$?\""; assert_out "did not match"; assert_out "rc=0"; assert_not_out "longenoughsecret1"
  T "tui_init; tui_password 'Password'; echo \"rc=\$?\""; assert_out "rc=11"
}
test_a_password_typed_on_a_real_terminal_is_not_echoed() {
  PT 'tui_init; tui_password "Password"; echo "len=${#TUI_SECRET}"' --expect 'hidden[^:]*:=>supersecretvalue1' --expect 'again:=>supersecretvalue1'
  assert_rc 0; assert_out "len=17"; assert_not_out "supersecretvalue1"
}

# ---- progress ----
test_progress_prints_a_line_per_step_without_a_terminal_and_a_bar_with_one() {
  T 'tui_init; tui_progress 2 7 "Downloading Jellyfin"'; assert_out "[2 of 7] Downloading Jellyfin"
  PT 'tui_init; tui_progress 3 6 "Downloading"; tui_progress 6 6 "Done"'; assert_out "█"; assert_out "50%"; assert_out "100%"; assert_out "Done (6 of 6)"
  run env LC_ALL=C TERM=xterm bash -c ". '$TUI'; tui_init; tui_progress 1 2 x"; assert_out "[1 of 2] x"
}
test_spin_waits_for_the_job_and_returns_its_status() {
  T 'tui_init; ( sleep 0.2; exit 3 ) & tui_spin $! "Working"; echo "rc=$?"'; assert_out "Working ..."; assert_out "rc=3"
}

# ---- real keys ----
test_the_arrow_keys_space_and_enter_drive_a_checklist_on_a_real_terminal() {
  PT "tui_init; tui_checklist 'What?' $ITEMS; echo \"sel=\$TUI_SELECTED\"" --keys 'up and down=>\x1b[B' --keys 'What\?=>\x20' --keys 'What\?=>\x1b[B' --keys 'What\?=>\x20' --keys 'What\?=>\n'
  assert_rc 0; assert_out "sel=media photos files"; assert_out "[x]"
}
test_a_checklist_on_a_real_terminal_goes_back_and_quits_with_one_key_and_explains_with_a_question_mark() {
  PT "tui_init; tui_checklist 'What?' $ITEMS; echo \"nav=\$TUI_NAV\"" --keys 'up and down=>b'; assert_out "nav=back"
  PT "tui_init; tui_checklist 'What?' $ITEMS; echo \"nav=\$TUI_NAV\"" --keys 'up and down=>q'; assert_out "nav=quit"
  PT "tui_init; tui_checklist 'What?' $ITEMS; echo \"sel=\$TUI_SELECTED\"" --keys 'up and down=>\x1b[B' --keys 'Immich\.=>\n'; assert_out "Immich."; assert_out "sel=media"
}
test_a_checklist_with_long_texts_in_a_narrow_window_redraws_in_place_and_leaves_nothing_behind() {
  # found by the owner on a real terminal: the help line was longer than the window, wrapped onto a second row, the cursor was moved up one row too few
  # and a copy of the title was left behind on every key press
  local long="The first label is deliberately very long so it cannot fit in a window this narrow at all" help="A deliberately long explanation: it goes on for much more than one row of a narrow window, so it has to be wrapped into rows of its own or cut."
  PT "tui_init; tui_checklist 'What should your server do for you?' \"a|$long|$help|1\" \"b|Short|Short help.|0\" \"c|Another quite long label that runs well past the right edge|$help $help|0\"; echo \"sel=\$TUI_SELECTED\"" --size 60x30 --keys 'up and down=>\x1b[B' --keys 'What should=>\x1b[B' --keys 'What should=>\x1b[A' --keys 'What should=>\n'
  assert_rc 0; assert_out "sel=a"
  cp "$SB/out.txt" "$SB/raw.txt"
  run python3 -I - "$SB/raw.txt" <<'PY'
import re, sys
d = open(sys.argv[1], 'rb').read().decode('utf-8', 'replace')
ups = [int(x) for x in re.findall(r'\x1b\[(\d+)A', d)]
chunks = re.split(r'\x1b\[\d+A', d)
bad = []
for i, u in enumerate(ups):
    rows = chunks[i].count('\n')
    if rows != u: bad.append("frame %d printed %d rows but the cursor moves up %d" % (i, rows, u))
plain = re.sub(r'\x1b\[[0-9;?]*[A-Za-z]', '', d)
wide = [l for l in plain.replace('\r', '').split('\n') if len(l) > 59]
if wide: bad.append("lines wider than the window: %d (longest %d)" % (len(wide), max(len(l) for l in wide)))
if len(ups) < 3: bad.append("fewer redraws than key presses: %d" % len(ups))
print("OK" if not bad else "PROBLEMS: " + "; ".join(bad))
PY
  assert_out "OK"
}
test_ctrl_c_leaves_the_terminal_tidy_and_says_nothing_was_changed() {
  PT "tui_init; tui_guard; tui_checklist 'What?' $ITEMS; echo not-reached" --keys 'up and down=>\x03'
  assert_rc 130; assert_out "Nothing was changed"; assert_not_out "not-reached"; assert_out $'\033[?25h'
}
test_colours_appear_on_a_colour_terminal_only() {
  PT 'tui_init; tui_ok fine; tui_box T hello'; assert_out $'\033[32m'; assert_out $'\033[0m'
  run_pty --timeout 15 -- env NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm-256color bash -c ". '$TUI'; tui_init; tui_ok fine; tui_box T hello"; assert_not_out $'\033['
}
test_a_narrow_window_makes_a_narrow_box() {
  run_pty --timeout 15 --size 50x24 -- env NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm bash -c ". '$TUI'; tui_init; echo w=\$TUI_WIDTH; tui_box T 'a longer sentence that needs to wrap across several lines in a narrow window'"
  assert_out "w=50"; local longest=0 l; while IFS= read -r l; do l="${l%$'\r'}"; [ "${#l}" -le "$longest" ] || longest="${#l}"; done <<< "$O"; [ "$longest" -le 50 ] || _fail "a line is $longest wide in a 50 column window"
}
run_tests "$@"
