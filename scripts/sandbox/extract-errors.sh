#!/usr/bin/env bash
# Pulls compiler / linker / bazel failures out of a build log.
# usage: extract-errors.sh <build.log> <errors.txt>
set -uo pipefail

LOG="$1"
OUT="$2"

if [[ ! -s "$LOG" ]]; then
    echo "(empty or missing log: $LOG)" > "$OUT"
    exit 0
fi

grep -nE \
    -e '(^|[^a-z])error: ' \
    -e 'fatal error' \
    -e '^ERROR: ' \
    -e 'Undefined symbols' \
    -e '^ld: ' \
    -e 'clang: error' \
    -e 'FAILED: Build did NOT complete' \
    -e 'Traceback \(most recent call last\)' \
    -e 'Exception: ' \
    -e 'No space left on device' \
    -e 'Killed: 9|signal: killed|out of memory' \
    "$LOG" | awk '!seen[$0]++' | head -400 > "$OUT"

if [[ ! -s "$OUT" ]]; then
    echo "(no error lines matched — last 80 lines of the log follow)" > "$OUT"
    tail -80 "$LOG" >> "$OUT"
fi

echo "---- first errors ----"
head -60 "$OUT"
