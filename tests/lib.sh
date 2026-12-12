#!/usr/bin/env bash
# A tiny test harness: plain Bash, nothing to install. Each tests/*.test.sh sources this, defines functions named test_*, and ends with
#   run_tests "$@"
# Every test runs in its own sandbox: a fresh temporary HOME, and a bin/ folder of stand-ins ("stubs") for podman, sudo, ssh, restic
# and so on that sits first on PATH. The scripts under test run for real; only the machine around them is pretend. A stub logs each
# call to $CALLS, so a test can say "systemctl was asked to restart jellyfin" without a server.
# Tests never touch the real server, the network or /etc.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$TESTS_DIR/.." && pwd)"
ORIG_PATH="$PATH"
OS="$(uname -s)"
n_pass=0; n_fail=0; n_skip=0; failed_names=()

# ---- sandbox ---------------------------------------------------------------------------------------------------------------
new_sandbox() {
  SB="$(mktemp -d "${TMPDIR:-/tmp}/hs-test.XXXXXX")"
  mkdir -p "$SB/bin" "$SB/home"
  HOME="$SB/home"; export HOME
  PATH="$SB/bin:$ORIG_PATH"; export PATH
  CALLS="$SB/calls.log"; : > "$CALLS"; export CALLS SB
  FAILFLAG="$SB/.failed"; export FAILFLAG
  unset HOMESERVER BACKUP_MOUNT BACKUP_PROM_DIR BACKUP_STATE BACKUP_DUMPS BACKUP_DATA_ROOT BACKUP_HOST_DIR BACKUP_TEMP_FILE \
        RESTIC_PASSWORD_FILE VERIFY_SAMPLE VERIFY_SUBSET KODI_DRM_DIR JELLYFIN_URL KODI_X_ARGS HOST_SNAPSHOT_DIR 2>/dev/null || true
}
drop_sandbox() { [ -n "${SB:-}" ] && [ -d "$SB" ] && rm -rf "$SB"; }

# stub NAME 'shell body'   (body sees the arguments as $@; the call is logged first as "NAME args")
stub() {
  local name="$1" body="${2:-exit 0}"
  { echo '#!/usr/bin/env bash'; echo 'echo "'"$name"' $*" >> "$CALLS"'; echo "$body"; } > "$SB/bin/$name"
  chmod +x "$SB/bin/$name"
}
# passthrough NAME: log the call, then run the real command (to watch a real tool being used)
passthrough() { stub "$1" "exec $(PATH="$ORIG_PATH" command -v "$1") \"\$@\""; }

# A minimal PATH holding only the named tools, to test "this program is not installed".
restricted_path() {
  local d="$SB/minbin" t p; mkdir -p "$d"
  for t in "$@"; do p="$(PATH="$ORIG_PATH" command -v "$t" 2>/dev/null)" && ln -sf "$p" "$d/$t"; done
  PATH="$d"
}

# A private copy of the repository files a script needs, so a test can add or change files without touching the real checkout.
mkrepo() {
  FAKE="$SB/repo"; mkdir -p "$FAKE"
  local d; for d in scripts quadlet optional systemd-user env host monitoring backup docs lib config modules; do [ -e "$REPO/$d" ] && cp -R "$REPO/$d" "$FAKE/"; done
  # only what git tracks in optional/: the local-only units must not leak into a test
  rm -f "$FAKE"/optional/*.container "$FAKE"/optional/enabled 2>/dev/null || true
  rm -rf "$FAKE"/config/local 2>/dev/null || true
  [ ! -f "$REPO/brand.conf" ] || cp "$REPO/brand.conf" "$FAKE/brand.conf"
  # the machine's own files (/etc, /usr/local) are a pretend, empty root in every test: what a test finds must never depend on the machine it runs on
  HS_LC_SYSROOT="$SB/root"; export HS_LC_SYSROOT; mkdir -p "$HS_LC_SYSROOT"
  # module.sh install runs a system module's installer (apt, sudo, accounts): a test must never run a real one. These stand-ins only write down that they were asked.
  HS_INSTALLERS="$SB/installers"; export HS_INSTALLERS; mkdir -p "$HS_INSTALLERS"; local i
  for i in setup-nas.sh setup-console.sh setup-kodi.sh setup-backup.sh setup-tailscale.sh; do
    printf '#!/usr/bin/env bash\necho "installer $(basename "$0") $*" >> "$SB/installer.log"\n[ ! -f "$SB/installer-fails" ] || exit 3\n' > "$HS_INSTALLERS/$i"; chmod +x "$HS_INSTALLERS/$i"
  done
}

# ---- running things ----------------------------------------------------------------------------------------------------------
# run CMD...   runs it with no terminal on stdin (an empty one), captures OUT, ERR and RC, and never aborts the test
run() {
  OUT="$SB/out.txt"; ERRF="$SB/err.txt"
  "$@" > "$OUT" 2> "$ERRF" < /dev/null; RC=$?
  O="$(cat "$OUT")"; E="$(cat "$ERRF")"
}
# run_in "text for stdin" CMD...
run_in() {
  local input="$1"; shift
  "$@" > "$SB/out.txt" 2> "$SB/err.txt" <<< "$input"; RC=$?
  O="$(cat "$SB/out.txt")"; E="$(cat "$SB/err.txt")"
}
# run_pty SCRIPT_ARGS... : like run, but the command has a real terminal; answers are scripted with --expect (tests/pty_run.py)
run_pty() {
  python3 -I "$TESTS_DIR/pty_run.py" "$@" > "$SB/out.txt" 2> "$SB/err.txt"; RC=$?
  O="$(cat "$SB/out.txt")"; E="$(cat "$SB/err.txt")"
}

# ---- assertions (each prints what went wrong and marks the test failed; the test keeps going) -----------------------------
_fail() { echo "    FAIL: $*"; : > "$FAILFLAG"; }
assert_eq()           { [ "$1" = "$2" ] || _fail "${3:-values differ}: expected [$1] got [$2]"; }
assert_ne()           { [ "$1" != "$2" ] || _fail "${3:-values should differ}: both [$1]"; }
assert_rc()           { [ "$RC" = "$1" ] || _fail "${2:-exit code}: expected $1 got $RC. stdout: $(printf '%s' "$O" | tail -14 | cut -c1-160 | tr '\n' '|') stderr: $(printf '%s' "$E" | tail -8 | cut -c1-200 | tr '\n' '|')"; }
assert_contains()     { case "$1" in *"$2"*) ;; *) _fail "${3:-missing text}: [$2] not found in: $(printf '%s' "$1" | head -c 600 | tr '\n' '|')" ;; esac; }
assert_not_contains() { case "$1" in *"$2"*) _fail "${3:-unexpected text}: [$2] found in: $(printf '%s' "$1" | head -c 600 | tr '\n' '|')" ;; esac; }
assert_out()          { assert_contains "$O" "$1" "${2:-stdout}"; }
assert_err()          { assert_contains "$E" "$1" "${2:-stderr}"; }
assert_not_out()      { assert_not_contains "$O$E" "$1" "${2:-output}"; }
assert_called()       { grep -qE -- "$1" "$CALLS" || _fail "${2:-expected a call matching} [$1]. Calls were: $(head -c 800 "$CALLS" | tr '\n' '|')"; }
assert_not_called()   { ! grep -qE -- "$1" "$CALLS" || _fail "${2:-unexpected call matching} [$1]: $(grep -E -- "$1" "$CALLS" | head -3 | tr '\n' '|')"; }
assert_file()         { [ -e "$1" ] || _fail "${2:-missing file}: $1"; }
assert_no_file()      { [ ! -e "$1" ] || _fail "${2:-file should not exist}: $1"; }
assert_dir()          { [ -d "$1" ] || _fail "${2:-missing folder}: $1"; }
assert_file_has()     { grep -qF -- "$2" "$1" 2>/dev/null || _fail "${3:-file lacks text}: [$2] in $1"; }
assert_file_lacks()   { ! grep -qF -- "$2" "$1" 2>/dev/null || _fail "${3:-file should not contain}: [$2] in $1"; }
file_mode()           { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
assert_mode()         { assert_eq "$2" "$(file_mode "$1")" "mode of $1"; }
# the first call index of a pattern (to check order): line number in $CALLS, or 0
call_line()           { grep -nE -- "$1" "$CALLS" | head -1 | cut -d: -f1; }
assert_before()       { local a b; a=$(call_line "$1"); b=$(call_line "$2"); { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || _fail "expected [$1] before [$2] (lines: ${a:-none} and ${b:-none})"; }
sum_of()              { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

skip() { echo "    SKIP: $*"; : > "$SB/.skipped"; }
require_linux() { [ "$OS" = Linux ] && return 0; skip "needs Linux (GNU tools, systemd, /sys): runs in CI"; return 1; }
require_cmd()   { command -v "$1" >/dev/null 2>&1 && return 0; skip "needs $1"; return 1; }

# ---- runner -----------------------------------------------------------------------------------------------------------------
# run_tests [name-pattern]: run every test_* function in the calling file (or those matching the pattern)
run_tests() {
  local pat="${1:-}" fn
  for fn in $(declare -F | awk '{print $3}' | grep '^test_' | sort); do
    [ -z "$pat" ] || [[ "$fn" == *$pat* ]] || continue
    new_sandbox
    echo "  - ${fn#test_}"
    ( set +e; set +u; set +o pipefail; cd "${TEST_CWD:-$SB}"; "$fn" )
    local r=$?
    if [ -e "$FAILFLAG" ] || [ "$r" != 0 ]; then n_fail=$((n_fail+1)); failed_names+=("${fn#test_}"); echo "    => FAILED${r:+ (exit $r)}"
    elif [ -e "$SB/.skipped" ]; then n_skip=$((n_skip+1))
    else n_pass=$((n_pass+1)); fi
    drop_sandbox
  done
  echo "RESULT $n_pass $n_fail $n_skip"
  [ "$n_fail" = 0 ]
}
