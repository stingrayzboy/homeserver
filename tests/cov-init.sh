#!/usr/bin/env bash
# Sourced by every non-interactive Bash through BASH_ENV, only when `tests/run.sh --coverage` set HS_COV_DIR.
# It makes a script under test write one line per command it runs ("file:line") to its own trace file. No packages are needed.
# Tests themselves, and the pretend commands in the sandbox's bin/, are not traced.
if [ -n "${HS_COV_DIR:-}" ] && [ -f "${0:-}" ]; then
  case "$0" in
    */tests/*|"${SB:-/nonexistent}"/bin/*) ;;
    *) exec 199>>"$HS_COV_DIR/trace.$$" && BASH_XTRACEFD=199 && PS4='#HSC ${BASH_SOURCE[0]}:${LINENO} ' && set -x ;;
  esac
fi
