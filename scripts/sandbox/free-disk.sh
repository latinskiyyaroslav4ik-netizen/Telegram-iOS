#!/usr/bin/env bash
# Hosted macOS runners ship ~100 GB of toolchains the Telegram build never touches.
# Keeps only the selected Xcode ($XCODE_SELECTED). Never fails the job.
set -uo pipefail

echo "before:"; df -h / | tail -1

KEEP="$(cd "${XCODE_SELECTED:-/nonexistent}" 2>/dev/null && pwd -P || true)"
for x in /Applications/Xcode_*.app; do
    [[ -L "$x" ]] && continue
    real="$(cd "$x" && pwd -P)"
    [[ "$real" == "$KEEP" ]] && continue
    sudo rm -rf "$x" &
done
wait

sudo rm -rf \
    "$HOME/Library/Android" \
    /usr/local/share/dotnet "$HOME/.dotnet" /opt/homebrew/share/dotnet \
    "$HOME/.ghcup" "$HOME/hostedtoolcache" /Users/runner/hostedtoolcache \
    /usr/local/share/powershell /usr/local/lib/node_modules \
    2>/dev/null || true

xcrun simctl delete all 2>/dev/null || true
xcrun simctl runtime delete all 2>/dev/null || sudo rm -rf /Library/Developer/CoreSimulator/Images/* 2>/dev/null || true

echo "after:"; df -h / | tail -1
exit 0
