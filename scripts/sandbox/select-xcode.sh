#!/usr/bin/env bash
# Selects the Xcode pinned in versions.json, or the newest installed one of the same major.
# Exports XCODE_OVERRIDE=--overrideXcodeVersion to $GITHUB_ENV when the exact pin is missing.
set -euo pipefail

WANT="$(python3 -c 'import json;print(json.load(open("versions.json"))["xcode"])')"
MAJOR="${WANT%%.*}"
SELECTED=""
OVERRIDE=""

for candidate in "/Applications/Xcode_${WANT}.app" "/Applications/Xcode_${WANT}.0.app"; do
    if [[ -d "$candidate" ]]; then SELECTED="$candidate"; break; fi
done

if [[ -z "$SELECTED" ]]; then
    STABLE=()
    ANY=()
    for x in /Applications/Xcode_"${MAJOR}"*.app; do
        [[ -d "$x" ]] || continue
        ANY+=("$x")
        [[ "$x" == *[Bb]eta* ]] || STABLE+=("$x")
    done
    if (( ${#STABLE[@]} )); then
        SELECTED="$(printf '%s\n' "${STABLE[@]}" | sort -V | tail -1)"
    elif (( ${#ANY[@]} )); then
        SELECTED="$(printf '%s\n' "${ANY[@]}" | sort -V | tail -1)"
    fi
    [[ -z "$SELECTED" ]] && SELECTED="$(ls -d /Applications/Xcode_*.app | sort -V | tail -1)"
    OVERRIDE="--overrideXcodeVersion"
    echo "::warning::Xcode $WANT not on this image; using $(basename "$SELECTED") with --overrideXcodeVersion"
fi

sudo xcode-select -s "$SELECTED/Contents/Developer"
xcodebuild -version

if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "XCODE_OVERRIDE=$OVERRIDE" >> "$GITHUB_ENV"
    echo "XCODE_SELECTED=$SELECTED" >> "$GITHUB_ENV"
fi
