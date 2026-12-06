#!/bin/bash
# check-sizes.sh FILE...: enforce the size rules from CLAUDE.md.
#   - every file is at most MAX_FILE_LINES lines
#   - every function body is at most MAX_FUNC_LINES lines, unless the line just before the
#     function is "# size: allow <reason>"
# Functions are found as 'name() {' or 'function name {' and end at a '}' in column 0
# (shfmt formats every top-level function that way).
set -euo pipefail

MAX_FILE_LINES=${MAX_FILE_LINES:-500}
MAX_FUNC_LINES=${MAX_FUNC_LINES:-50}

check_file() {
  awk -v maxf="$MAX_FILE_LINES" -v maxfn="$MAX_FUNC_LINES" '
    function report(msg) { printf "%s: %s\n", FILENAME, msg; bad = 1 }
    /^(function[ \t]+[A-Za-z_][A-Za-z0-9_-]*[ \t]*(\(\))?|[A-Za-z_][A-Za-z0-9_-]*[ \t]*\(\))[ \t]*\{/ {
      if (!infn && $0 !~ /\}[ \t]*$/) {
        name = $0; sub(/^function[ \t]+/, "", name); sub(/[ \t(].*/, "", name)
        start = FNR; infn = 1; allowed = (prev ~ /^[ \t]*# size: allow [^ ]/)
      }
    }
    infn && /^\}/ {
      len = FNR - start - 1
      if (len > maxfn && !allowed) report(sprintf("function %s is %d lines (max %d) at line %d", name, len, maxfn, start))
      infn = 0
    }
    { prev = $0 }
    END {
      if (FNR > maxf) report(sprintf("%d lines (max %d)", FNR, maxf))
      exit bad
    }
  ' "$1"
}

main() {
  local f rc=0
  for f in "$@"; do
    check_file "$f" || rc=1
  done
  if ((rc == 0)); then echo "sizes OK ($# files)"; fi
  return "$rc"
}

main "$@"
