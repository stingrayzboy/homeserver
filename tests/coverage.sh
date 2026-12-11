#!/usr/bin/env bash
# Turn the trace files left by `tests/run.sh --coverage` into a per-script line-coverage table.
#   tests/coverage.sh TRACE_DIR [--lines]      (--lines also lists the lines that never ran)
# APPROXIMATE: a line counts as "executable" if it is not blank, a comment, a bare then/else/fi/do/done/esac/brace, a case label,
# a function header, a continuation line or the body of a here-document. Lines inside multi-line quoted strings are counted as code.
# Treat the percentages as a guide to where the gaps are, not as an exact figure.
set -u
tdir="${1:?usage: coverage.sh TRACE_DIR [--lines]}"; lines="${2:-}"
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo" || exit 1
tracked="$(git ls-files | while read -r f; do case "$f" in tests/*) continue;; esac
  [ -f "$f" ] && head -c 60 "$f" | grep -q '^#!.*sh' && echo "$f"; done)"
[ -n "$tracked" ] || { echo "no scripts found" >&2; exit 1; }
hits="$(cat "$tdir"/trace.* 2>/dev/null | awk '$1 ~ /^#+HSC$/ {print $2}' | sort -u)"
[ -n "$hits" ] || { echo "no trace data in $tdir" >&2; exit 1; }
# Which tracked script does a traced path belong to? The longest tracked path that the traced path ends with (tests run copies in a sandbox),
# or failing that the one tracked script with the same file name (a few tests run a patched copy straight in the sandbox).
printf '%s\n' "$tracked" > "$tdir/.tracked"; printf '%s\n' "$hits" > "$tdir/.hits"
awk -v lines="$lines" '
function exec_lines(file,   n, l, t, inhd, term, prevcont, out) {
  n = 0; inhd = 0; prevcont = 0
  while ((getline l < file) > 0) {
    n++; t = l; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
    if (inhd) { if (t == term) inhd = 0; prevcont = 0; continue }
    skip = (t == "" || t ~ /^#/ || t ~ /^(then|else|fi|do|done|esac|\{|\}|;;|\))$/ || t ~ /^[^ \t]+\)$/ || t ~ /^(function[ \t]+)?[A-Za-z_][A-Za-z0-9_.-]*[ \t]*\(\)[ \t]*\{?$/ || prevcont)
    if (match(t, /<<-?[ \t]*["\x27]?[A-Za-z_][A-Za-z0-9_]*/)) { term = substr(t, RSTART, RLENGTH); sub(/<<-?[ \t]*["\x27]?/, "", term); inhd = 1 }
    prevcont = (t ~ /\\$/)
    if (!skip) isexec[file, n] = 1
  }
  close(file); total[file] = n
}
FILENAME == ARGV[1] { files[++nf] = $0; next }
FILENAME == ARGV[2] { split($0, p, ":"); path = p[1]; ln = p[2] + 0
  best = ""; for (i = 1; i <= nf; i++) { f = files[i]; if (length(f) > length(best) && substr(path, length(path) - length(f) + 1) == f && (length(path) == length(f) || substr(path, length(path) - length(f), 1) == "/")) best = f }
  if (best == "") { b = path; sub(/.*\//, "", b); cnt = 0; for (i = 1; i <= nf; i++) { f = files[i]; fb = f; sub(/.*\//, "", fb); if (fb == b) { cnt++; cand = f } } if (cnt == 1) best = cand }
  if (best != "") hit[best, ln] = 1; next }
END {
  tc = 0; tt = 0
  printf "%-36s %8s %8s %6s\n", "script", "covered", "lines", "%"
  for (i = 1; i <= nf; i++) {
    f = files[i]; exec_lines(f); c = 0; t = 0; miss = ""
    for (n = 1; n <= total[f]; n++) if ((f, n) in isexec) { t++; if ((f, n) in hit) c++; else miss = miss n " " }
    tc += c; tt += t
    printf "%-36s %8d %8d %5.1f%%\n", f, c, t, (t ? 100 * c / t : 100)
    if (lines != "" && miss != "") printf "    never ran: %s\n", miss
  }
  printf "%-36s %8d %8d %5.1f%%\n", "TOTAL", tc, tt, (tt ? 100 * tc / tt : 100)
}' "$tdir/.tracked" "$tdir/.hits"
