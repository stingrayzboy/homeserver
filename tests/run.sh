#!/usr/bin/env bash
# Run every test file (or the ones named) and print a summary. Exit 0 only if nothing failed.
#   tests/run.sh                 everything
#   tests/run.sh secrets backup  only tests/secrets.test.sh and tests/backup.test.sh
#   tests/run.sh -v ...          also print each test's output (default: only for failures)
#   tests/run.sh --coverage ...  also trace the scripts under test and print an approximate per-script line coverage (see tests/coverage.sh)
# Plain Bash, no packages. Most tests need Linux (the scripts use GNU tools and systemd); on another system those tests say SKIP.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; verbose=0
cov=0; covlines=""
while [ $# -gt 0 ]; do case "$1" in -v) verbose=1; shift;; --coverage) cov=1; shift;; --coverage-lines) cov=1; covlines="--lines"; shift;; *) break;; esac; done
if [ "$cov" = 1 ]; then HS_COV_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hs-cov.XXXXXX")"; export HS_COV_DIR BASH_ENV="$here/cov-init.sh"
  # The Kodi scripts are /bin/sh (dash), which cannot write a trace file; while measuring, "sh" means bash (they are checked as POSIX sh by shellcheck in the static tests).
  mkdir -p "$HS_COV_DIR/shim"; printf '#!/bin/bash\nexec /bin/bash "$@"\n' > "$HS_COV_DIR/shim/sh"; chmod +x "$HS_COV_DIR/shim/sh"; PATH="$HS_COV_DIR/shim:$PATH"; export PATH
fi
if [ $# -gt 0 ]; then files=(); for n in "$@"; do files+=("$here/$n.test.sh"); done; else files=("$here"/*.test.sh); fi
tp=0; tf=0; ts=0; bad=()
for f in "${files[@]}"; do
  [ -f "$f" ] || { echo "no such test file: $f" >&2; exit 2; }
  printf '== %s\n' "$(basename "$f" .test.sh)"
  out="$(bash "$f" 2>&1)"; rc=$?
  res="$(printf '%s\n' "$out" | grep '^RESULT ' | tail -1)"
  if [ "$verbose" = 1 ] || [ "$rc" != 0 ]; then printf '%s\n' "$out" | grep -v '^RESULT '; else printf '%s\n' "$out" | grep -E '^  - |FAIL|SKIP' | grep -c '^  - ' | sed 's/^/  /;s/$/ tests/'; fi
  if [ -z "$res" ]; then echo "  !! $(basename "$f") did not finish (no RESULT line)"; tf=$((tf+1)); bad+=("$(basename "$f")"); continue; fi
  set -- $res; tp=$((tp+$2)); tf=$((tf+$3)); ts=$((ts+$4)); [ "$3" = 0 ] || bad+=("$(basename "$f" .test.sh)")
done
echo; echo "passed $tp, failed $tf, skipped $ts"
if [ "$cov" = 1 ]; then
  unset BASH_ENV; echo; echo "== line coverage (approximate)"
  bash "$here/coverage.sh" "$HS_COV_DIR" $covlines || true
  # the traces are hundreds of megabytes: they go once reported (HS_KEEP_COV=1 keeps them in $HS_COV_DIR to look at)
  if [ "${HS_KEEP_COV:-0}" = 1 ]; then echo "(traces kept in $HS_COV_DIR)"; else rm -rf "$HS_COV_DIR"; fi
fi
[ "$tf" = 0 ] || { echo "failing files: ${bad[*]}"; exit 1; }
