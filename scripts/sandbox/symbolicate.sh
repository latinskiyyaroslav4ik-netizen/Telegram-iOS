#!/usr/bin/env bash
# usage: symbolicate.sh <dir containing *.dSYM> <crash-frames.txt>
# Prints dSYM UUIDs (to match against the crash report's usedImages) and atos output per frame.
set -uo pipefail
DSYMS="$1"; FRAMES="$2"
echo "== dSYM UUIDs"
find "$DSYMS" -name '*.dSYM' -maxdepth 3 | while read -r d; do dwarfdump --uuid "$d"; done
echo
grep -v '^#' "$FRAMES" | while read -r image base offsets; do
    [[ -z "$image" ]] && continue
    dwarf="$(find "$DSYMS" -path "*/${image}.framework.dSYM/Contents/Resources/DWARF/${image}" -o -path "*/${image}.app.dSYM/Contents/Resources/DWARF/${image}" | head -1)"
    echo "== $image (base $(printf '0x%x' "$base"))"
    if [[ -z "$dwarf" ]]; then echo "   no dSYM found"; continue; fi
    addrs=()
    for o in $offsets; do addrs+=("$(printf '0x%x' $((base + o)))"); done
    paste <(printf '%s\n' $offsets) <(atos -arch arm64 -o "$dwarf" -l "$(printf '0x%x' "$base")" "${addrs[@]}")
    echo
done
