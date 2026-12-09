#!/usr/bin/env bash
# Run every test file (or the ones named) and print a summary. Exit 0 only if nothing failed.
#   tests/run.sh                 everything
#   tests/run.sh secrets backup  only tests/secrets.test.sh and tests/backup.test.sh
#   tests/run.sh -v ...          also print each test's output (default: only for failures)
# Plain Bash, no packages. Most tests need Linux (the scripts use GNU tools and systemd); on another system those tests say SKIP.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; verbose=0
[ "${1:-}" = "-v" ] && { verbose=1; shift; }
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
[ "$tf" = 0 ] || { echo "failing files: ${bad[*]}"; exit 1; }
