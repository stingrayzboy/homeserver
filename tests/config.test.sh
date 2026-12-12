#!/usr/bin/env bash
# lib/config.sh and scripts/config.sh: the settings loader. Pure Bash, so these tests run on macOS (Bash 3.2) as well as Linux.
# A small pretend set of example/machine/checkout files is written for each test; the real files are used only where a test says so.
. "$(dirname "$0")/lib.sh"
LIB="$REPO/lib/config.sh"; TOOL="$REPO/scripts/config.sh"

cfgenv() { CFG="$SB/cfg"; mkdir -p "$CFG" "$SB/machine" "$SB/local"
  export HS_CFG_DEFAULTS_DIR="$CFG" HS_CFG_MACHINE_DIR="$SB/machine" HS_CFG_LOCAL_DIR="$SB/local" HS_CFG_GROUPS="t"; }
ex()   { printf '%s\n' "$@" > "$CFG/t.example.conf"; }      # the example file of group t, one argument per line
mach() { printf '%s\n' "$@" > "$SB/machine/t.conf"; }
loc()  { printf '%s\n' "$@" > "$SB/local/t.conf"; }
# ldk KEY...: load group t in a fresh shell and print each key as KEY=[value] src=where-it-came-from
ldk() { run bash -c '. "$1"; shift; hs_config_load t || exit 1; for k in "$@"; do s="HS_CFG_SRC_$k"; printf "%s=[%s] src=%s\n" "$k" "${!k}" "${!s:-}"; done' _ "$LIB" "$@"; }
tcase() { local want="$3"; cfgenv; ex "K=               # $1"; mach "K=$2"; ldk K
  if [ "$want" = ok ]; then assert_rc 0 "type $1, value [$2] should be accepted"; else assert_rc 1 "type $1, value [$2] should be refused"; fi; }

# ---- reading a file ----
test_every_form_of_line_is_read() {
  cfgenv; ex '# a comment' '' 'A=bare            # str' 'B="two words"    # str' 'C=               # str' 'D=""              # str' '   # indented comment' 'E=7# int' 'F=x  	# str'
  ldk A B C D E F; assert_rc 0; assert_out "A=[bare] src=default"; assert_out "B=[two words]"; assert_out "C=[]"; assert_out "D=[]"; assert_out "E=[7]"; assert_out "F=[x]"
}
test_a_leading_home_or_tilde_becomes_the_home_folder_and_nothing_else_is_expanded() {
  cfgenv; ex 'A=$HOME/x            # path' 'B=~/y                # path' 'C="$HOME/z w"        # path' 'D=                  # path'
  ldk A B C; assert_rc 0; assert_out "A=[$HOME/x]"; assert_out "B=[$HOME/y]"; assert_out "C=[$HOME/z w]"
  mach 'D=/a/$HOMEX'; ldk D; assert_rc 1; assert_err "not a setting"; mach 'D=/a/$HOME/x'; ldk D; assert_rc 1; assert_err "not a setting"
}
test_each_layer_overrides_the_one_before_and_the_source_is_recorded() {
  cfgenv; ex 'A=1 # int' 'B=1 # int' 'C=1 # int' 'D=1 # int'; mach 'B=2' 'C=2'; loc 'C=3'; export D=4
  ldk A B C D; assert_rc 0; assert_out "A=[1] src=default"; assert_out "B=[2] src=machine"; assert_out "C=[3] src=checkout"; assert_out "D=[4] src=environment"
}
test_an_empty_environment_variable_does_not_win_like_the_old_default_syntax() {
  cfgenv; ex 'A=5 # int'; export A=; ldk A; assert_rc 0; assert_out "A=[5] src=default"
}
test_a_second_load_does_not_mistake_the_first_loads_values_for_the_environment() {
  cfgenv; ex 'A=1 # int'; mach 'A=2'
  run bash -c '. "$1"; hs_config_load t; hs_config_load t; echo "A=[$A] src=$HS_CFG_SRC_A"' _ "$LIB"; assert_rc 0; assert_out "A=[2] src=machine"
}
test_the_environment_beats_every_file() {
  cfgenv; ex 'A=1 # int'; mach 'A=2'; loc 'A=3'; A=9 ldk A; assert_out "A=[9] src=environment"
}

# ---- what is refused ----
test_a_key_that_is_not_in_the_example_file_is_refused_with_file_and_line() {
  cfgenv; ex 'RETAIN=1 # int'; mach '# ok' 'RETAN=2'; ldk RETAIN; assert_rc 1; assert_err "config: $SB/machine/t.conf:2: unknown setting RETAN"; assert_err "typo"
}
test_a_key_from_another_file_is_refused() {
  cfgenv; export HS_CFG_GROUPS="t u"; ex 'A=1 # int'; printf '%s\n' 'B=1 # int' > "$CFG/u.example.conf"; mach 'B=2'
  run bash -c '. "$1"; hs_config_load t u' _ "$LIB"; assert_rc 1; assert_err "B belongs to a different file"
}
test_secret_looking_names_are_refused_but_a_pointer_to_a_secret_is_fine() {
  local k
  for k in DB_PASSWORD API_TOKEN CLIENT_SECRET SSH_KEY AWS_CREDENTIAL MY_PASSWORD_X; do cfgenv; ex "$k=  # str"; ldk "$k"; assert_rc 1 "$k should be refused"; assert_err "looks like a secret" "$k"; done
  for k in RESTIC_PASSWORD_FILE X_TOKEN_PATH Y_SECRET_DIR; do cfgenv; ex "$k=/a/b  # path"; ldk "$k"; assert_rc 0 "$k should be allowed"; done
  cfgenv; ex 'A=1 # int'; mach 'A_PASSWORD=x'; ldk A; assert_rc 1; assert_err "looks like a secret" "in a user file too"
}
test_nothing_can_run_a_command_from_a_settings_file() {
  local evil n=0
  for evil in 'K=$(touch PWNED)' 'K=`touch PWNED`' 'K=a;touch PWNED' 'K=a && touch PWNED' 'K="a";touch PWNED' 'K="a\"b"' 'K=$HOME$(touch PWNED)' "K='x'" 'K=a|b' 'K=a>PWNED' \
              'export K=a' 'K=a b' 'K = a' 'K=${HOME}' 'k=a' '1K=a' 'K=a\' 'K="$(touch PWNED)"' 'K="`touch PWNED`"' 'K=$HOME/$(touch PWNED)'; do
    n=$((n+1)); cfgenv; ex 'K= # str'; mach "$evil"; ldk K; assert_rc 1 "[$evil] should be refused"; assert_err "config:" "[$evil]"
    [ ! -e "$SB/PWNED" ] && [ ! -e "$HOME/PWNED" ] && [ ! -e "$PWD/PWNED" ] || _fail "a command ran for [$evil]"
  done
}
test_files_are_never_sourced() {
  cfgenv; ex 'K= # str'; mach 'touch PWNED' ; ldk K; assert_rc 1; [ ! -e "$SB/PWNED" ] || _fail "the file was executed"
}
test_windows_line_endings_a_byte_order_mark_long_lines_and_control_characters_are_refused() {
  cfgenv; ex 'K=1 # int'; printf 'K=2\r\n' > "$SB/machine/t.conf"; ldk K; assert_rc 1; assert_err "CRLF"
  printf '\xef\xbb\xbfK=2\n' > "$SB/machine/t.conf"; ldk K; assert_rc 1; assert_err "byte-order mark"
  printf 'K=%01001d\n' 0 > "$SB/machine/t.conf"; ldk K; assert_rc 1; assert_err "longer than 1000"
  cfgenv; ex 'S= # str'; printf 'S="a\tb"\n' > "$SB/machine/t.conf"; ldk S; assert_rc 1; assert_err "control character"
}
test_all_the_mistakes_are_reported_together_and_nothing_is_assigned() {
  cfgenv; ex 'A=1 # int' 'B=1 # int'; mach 'A=x' 'B=y' 'C=1'
  run bash -c '. "$1"; hs_config_load t; echo "A=[${A:-unset}]"' _ "$LIB"; assert_rc 0; assert_out "A=[unset]" "a value was assigned although a file was invalid"
  assert_err "t.conf:1: A=x must be a whole number"; assert_err "t.conf:2: B=y"; assert_err "t.conf:3: unknown setting C"
}
test_a_missing_defaults_file_says_where_to_look() {
  cfgenv; export HS_CFG_GROUPS="nope"; run bash -c '. "$1"; hs_config_load nope' _ "$LIB"; assert_rc 1; assert_err "the defaults file for \"nope\" is missing"; assert_err "config/ folder installed next to lib/"
}
test_an_example_line_without_a_type_or_with_a_wrong_one_is_refused() {
  cfgenv; ex 'K=1'; ldk K; assert_rc 1; assert_err "needs a type"
  ex 'K=1 # banana'; ldk K; assert_rc 1; assert_err "unknown type"
  ex 'K=x # int'; ldk K; assert_rc 1; assert_err "must be a whole number" "an example default must itself be valid"
}
test_a_key_set_twice_in_one_file_warns_and_the_last_one_wins() {
  cfgenv; ex 'K=1 # int'; mach 'K=2' 'K=3'
  run bash -c '. "$1"; hs_config_load t; echo "K=$K"; printf "%s" "$HS_CFG_WARNINGS"' _ "$LIB"; assert_rc 0; assert_out "K=3"; assert_out "K is set twice"
}
test_a_key_defined_in_two_example_files_is_refused() {
  cfgenv; export HS_CFG_GROUPS="t u"; ex 'A=1 # int'; printf '%s\n' 'A=1 # int' > "$CFG/u.example.conf"
  run bash -c '. "$1"; hs_config_load t u' _ "$LIB"; assert_rc 1; assert_err "already defined in another example file"
}

# ---- the types ----
test_int()      { tcase int 5 ok; tcase int 0 ok; tcase int 5x bad; tcase int -1 bad; tcase int 1.5 bad; }
test_bool()     { tcase bool yes ok; tcase bool no ok; tcase bool maybe bad; tcase bool true bad; }
test_path()     { tcase path /a/b ok; tcase path '~/x' ok; tcase path '$HOME/x' ok; tcase path relative/dir bad; tcase path '"a b"' bad; }
test_size()     { tcase size 384m ok; tcase size 1g ok; tcase size 1G ok; tcase size 12 bad; tcase size 1gb bad; }
test_duration() { tcase duration 30d ok; tcase duration 720h ok; tcase duration 10min ok; tcase duration 15s ok; tcase duration 30 bad; tcase duration 2weeks bad; }
test_percent()  { tcase percent 10% ok; tcase percent 100% ok; tcase percent 0% ok; tcase percent 10 bad; tcase percent 101% bad; tcase percent 999% bad; }
test_a_default_with_the_word_optional_may_still_be_set_to_empty() {
  cfgenv; ex 'LIM=1g # size optional' 'REQ=5 # int'; mach 'LIM='; ldk LIM; assert_rc 0; assert_out 'LIM=[]'
  mach 'LIM=lots'; ldk LIM; assert_rc 1; assert_err 'must be a size'
}
test_port()     { tcase port 8096 ok; tcase port 1 ok; tcase port 65535 ok; tcase port 0 bad; tcase port 65536 bad; tcase port 80x bad; tcase port -1 bad; tcase port 8.5 bad; }
test_promdur()  { tcase promdur 15s ok; tcase promdur 30d ok; tcase promdur 720h ok; tcase promdur 1y ok; tcase promdur 10min bad; tcase promdur 30 bad; tcase promdur 0d bad; tcase promdur d bad; }
test_cpus()     { tcase cpus 2 ok; tcase cpus 0.5 ok; tcase cpus 1.25 ok; tcase cpus 0 bad; tcase cpus 0.0 bad; tcase cpus -1 bad; tcase cpus 1.2.3 bad; tcase cpus abc bad; }
test_hostname() { tcase hostname my-box.local ok; tcase hostname server1 ok; tcase hostname -x bad; tcase hostname a_b bad; tcase hostname x- bad; }
test_target()   { tcase target me@192.168.1.5 ok; tcase target faraz@homeserver.lan ok; tcase target me bad; tcase target @x bad; tcase target 'a@b@c' bad; }
test_addr()     { tcase addr 192.168.1.50 ok; tcase addr 0.0.0.0 ok; tcase addr 256.1.1.1 bad; tcase addr 1.2.3 bad; tcase addr 1.2.3.4.5 bad; tcase addr host bad; }
test_calendar() { tcase calendar '"Sun *-*-* 04:00:00"' ok; tcase calendar '"*-*-* 03:30:00"' ok; tcase calendar '"Sun; rm"' bad; tcase calendar 'x"y' bad; }
test_enum()     { tcase 'enum auto|none|intel' auto ok; tcase 'enum auto|none|intel' intel ok; tcase 'enum auto|none|intel' amd bad; tcase 'enum auto|none|intel' aut bad; }
test_list()     { tcase list '"jellyfin immich-server"' ok; tcase list '"Jellyfin"' bad; tcase list '"a  b"' ok; tcase list '"-a"' bad; }
test_a_key_with_an_empty_default_is_optional_and_one_with_a_default_is_not() {
  cfgenv; ex 'OPT=  # int' 'REQ=5 # int'; mach 'OPT=' ; ldk OPT; assert_rc 0
  mach 'REQ='; ldk REQ; assert_rc 1; assert_err "REQ= must be a whole number"
}

# ---- rules across settings ----
test_a_backup_that_would_resume_before_it_pauses_is_refused() {
  run env BACKUP_PAUSE_AT=80 BACKUP_RESUME_AT=85 bash "$TOOL" check; assert_rc 1; assert_err "BACKUP_RESUME_AT (85) must be lower than BACKUP_PAUSE_AT (80)"
}
test_zero_retention_is_refused() { run env RETAIN_DAILY=0 bash "$TOOL" check; assert_rc 1; assert_err "RETAIN_DAILY must be at least 1"; }

# ---- the real files ----
test_the_defaults_are_exactly_what_the_scripts_used_before_this_existed() {
  local k want got
  run bash "$TOOL" show; assert_rc 0
  while IFS='=' read -r k want; do
    [ -n "$k" ] || continue; want="${want//@HOME@/$HOME}"; got="$(bash "$TOOL" get "$k")"; assert_eq "$want" "$got" "default of $k"
  done <<'EOT'
HOST_ADDRESS=
HOST_HOSTNAME=
HOMESERVER=
BACKUP_DATA_ROOT=@HOME@/homeserver
BACKUP_MOUNT=/mnt/backup
BACKUP_STATE=@HOME@/homelab/backup
BACKUP_DUMPS=@HOME@/backup-dumps
BACKUP_PROM_DIR=@HOME@/homelab/monitoring/textfile
PREFLIGHT_MIN_FREE_GB=20
PREFLIGHT_MAX_UNUSED_MB=1024
PREFLIGHT_FSTAB=/etc/fstab
RETAIN_DAILY=7
RETAIN_WEEKLY=4
RETAIN_MONTHLY=12
VERIFY_SAMPLE=20
VERIFY_SUBSET=
BACKUP_PAUSE_AT=88
BACKUP_RESUME_AT=80
BACKUP_GUARD_INTERVAL=10
RESTIC_PASSWORD_FILE=@HOME@/homeserver/appdata/backup/restic-password
HOST_GPU=auto
EXPOSE_JELLYFIN=lan
EXPOSE_IMMICH=lan
EXPOSE_NEXTCLOUD=lan
EXPOSE_GRAFANA=lan
EXPOSE_LOKI=localhost
EXPOSE_ALLOY=localhost
PROM_RETENTION=30d
LOKI_RETENTION=720h
SCRAPE_INTERVAL=15s
UPDATE_SCHEDULE=Sun *-*-* 04:00:00
UPDATE_RANDOM_DELAY=30m
BACKUP_SCHEDULE=*-*-* 03:30:00
BACKUP_RANDOM_DELAY=10min
VERIFY_SCHEDULE=Sun *-*-* 05:30:00
PORT_JELLYFIN=8096
PORT_IMMICH=2283
PORT_NEXTCLOUD=8081
PORT_GRAFANA=3000
SERVICES_OPTIONAL=
SERVICES_ENABLED=jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy
UPDATE_UNITS=jellyfin
SVC_LOKI_MEMORY_MAX=1g
SVC_ALLOY_MEMORY_MAX=384m
EOT
  # every other per-container limit is empty (the units have no limit), so the default settings make no drop-in
  local others; others=$(bash "$TOOL" show | awk '$1 ~ /^SVC_/ && $1 != "SVC_LOKI_MEMORY_MAX" && $1 != "SVC_ALLOY_MEMORY_MAX" && $2 !~ /^\(/ {print $1}')
  assert_eq "" "$others" "limits that default to something"
  assert_eq 68 "$(bash "$TOOL" show | wc -l | tr -d ' ')" "the number of settings: add the new one to this table"
}

# ---- scripts/config.sh ----
test_check_says_all_is_well_and_names_the_files_in_use() {
  cfgenv; ex 'A=1 # int'; mach 'A=2'; run bash "$TOOL" check; assert_rc 0; assert_out "config: 1 settings, all valid"; assert_out "in use: $SB/machine/t.conf"
  export A=5; run bash "$TOOL" check; assert_out "from the environment: A"
}
test_check_names_the_file_and_line_of_a_mistake() { cfgenv; ex 'A=1 # int'; mach '' 'A=oops'; run bash "$TOOL" check; assert_rc 1; assert_err "$SB/machine/t.conf:2: A=oops must be a whole number"; }
test_show_prints_every_setting_with_where_it_came_from() {
  cfgenv; ex 'A=1 # int' 'B=1 # int'; mach 'B=2'; run bash "$TOOL" show; assert_rc 0; assert_out "(default)"; assert_out "(machine $SB/machine/t.conf)"
}
test_get_prints_one_value_and_refuses_an_unknown_one() {
  cfgenv; ex 'A=1 # int'; mach 'A=2'; run bash "$TOOL" get A; assert_rc 0; assert_eq 2 "$O"; run bash "$TOOL" get NOPE; assert_rc 1; assert_err "unknown setting NOPE"
  run bash "$TOOL" get; assert_rc 1
}
test_the_tool_prints_usage_and_refuses_what_it_does_not_know() {
  run bash "$TOOL" --help; assert_rc 0; assert_out "scripts/config.sh check"; assert_not_out "set -euo" "help printed code"
  run bash "$TOOL"; assert_rc 2; run bash "$TOOL" bogus; assert_rc 2; assert_err "unknown command"
}
test_the_tool_changes_nothing() {
  cfgenv; ex 'A=1 # int'; mach 'A=2'; local before; before="$(find "$SB" -type f | sort | xargs cat | wc -c)"; run bash "$TOOL" check; run bash "$TOOL" show; run bash "$TOOL" get A
  assert_eq "$before" "$(find "$SB" -type f -not -name 'out.txt' -not -name 'err.txt' | sort | xargs cat | wc -c)" "files changed"
}

# ---- it has to run on the Mac's Bash 3.2 ----
test_the_loader_and_the_scripts_that_run_on_the_mac_use_nothing_newer_than_bash_3_2() {
  local f bad=""
  for f in lib/config.sh scripts/config.sh scripts/deploy.sh scripts/drift.sh; do
    grep -v '^[[:space:]]*#' "$REPO/$f" | grep -nE 'declare +-[A-Za-z]*A|local +-[A-Za-z]*A|mapfile|readarray|\$\{[A-Za-z_]+(,,|\^\^|,|\^)\}|\$\{[A-Za-z_]+@[UuLQEPAa]\}|\[\[ +-v |printf +-v +[A-Za-z_]+\[|coproc|&>>|\|&' >/dev/null && bad="$bad $f"
  done
  assert_eq "" "$bad" "Bash 4 only constructs in"
  [ ! -x /bin/bash ] || [ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" -gt 3 ] || { run /bin/bash "$TOOL" check; assert_rc 0 "does not run under the system Bash 3.2"; }
}

test_two_web_ports_may_not_be_the_same_nor_one_the_stack_already_uses() {
  run env PORT_IMMICH=8096 bash "$TOOL" check; assert_rc 1; assert_err "PORT_IMMICH=8096 is already used by another web port setting"
  run env PORT_GRAFANA=9090 bash "$TOOL" check; assert_rc 1; assert_err "PORT_GRAFANA=9090 is a port the stack already uses"
  run env PORT_NEXTCLOUD=3100 bash "$TOOL" check; assert_rc 1; assert_err "PORT_NEXTCLOUD=3100 is a port the stack already uses"
  run env PORT_JELLYFIN=8097 PORT_GRAFANA=3001 bash "$TOOL" check; assert_rc 0
}
test_the_wizards_layer_sits_between_the_defaults_and_the_persons_own_files() {
  cfgenv; export HS_CFG_WIZARD_DIR="$SB/wizard"; mkdir -p "$SB/wizard"; ex 'A=1 # int' 'B=1 # int' 'C=1 # int'; printf 'A=2\nB=2\nC=2\n' > "$SB/wizard/t.conf"; mach 'B=3' 'C=3'; loc 'C=4'
  ldk A B C; assert_rc 0; assert_out "A=[2] src=wizard"; assert_out "B=[3] src=machine"; assert_out "C=[4] src=checkout"
  A=9 ldk A; assert_out "A=[9] src=environment"
}
test_a_mistake_in_the_wizards_file_is_reported_with_its_path() {
  cfgenv; export HS_CFG_WIZARD_DIR="$SB/wizard"; mkdir -p "$SB/wizard"; ex 'A=1 # int'; printf 'A=oops\n' > "$SB/wizard/t.conf"; ldk A; assert_rc 1; assert_err "$SB/wizard/t.conf:1: A=oops must be a whole number"
}
test_check_and_show_name_the_wizards_file() {
  cfgenv; export HS_CFG_WIZARD_DIR="$SB/wizard"; mkdir -p "$SB/wizard"; ex 'A=1 # int'; printf 'A=2\n' > "$SB/wizard/t.conf"; run bash "$TOOL" check; assert_out "in use: $SB/wizard/t.conf"; run bash "$TOOL" show; assert_out "(wizard $SB/wizard/t.conf)"
}
run_tests "$@"
