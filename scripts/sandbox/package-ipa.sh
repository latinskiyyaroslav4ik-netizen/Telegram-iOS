#!/usr/bin/env bash
# Turns the fake-signed Telegram.ipa from Make.py into sideload-ready unsigned IPAs.
# usage: package-ipa.sh <Telegram.ipa> <out-dir>
#   <out-dir>/Telegram-sandbox-unsigned.ipa        full app, all extensions
#   <out-dir>/Telegram-sandbox-unsigned-noext.ipa  app only (free Apple ID: fewer App IDs, no extension entitlements)
set -euo pipefail

IN="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
OUT="$2"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

unzip -q "$IN" -d "$WORK/full"
APP="$(find "$WORK/full/Payload" -maxdepth 1 -name '*.app' -type d | head -1)"
if [[ -z "$APP" ]]; then
    echo "::error::no .app inside $IN"
    exit 1
fi

# The sandbox must actually be in the binary, otherwise this IPA is just stock Telegram.
if ! grep -rqa "SYNTHETIC PREVIEW" "$APP"; then
    echo "::error::StarsGiftPreviewUI marker string not found in any binary — module not linked"
    exit 1
fi
echo "marker found: StarsGiftPreviewUI is linked"

strip_signatures() {
    local root="$1"
    find "$root" -name '_CodeSignature' -type d -prune -exec rm -rf {} +
    find "$root" -name 'embedded.mobileprovision' -type f -delete
    while IFS= read -r -d '' f; do
        if file -b "$f" | grep -q 'Mach-O'; then
            codesign --remove-signature "$f" 2>/dev/null || true
        fi
    done < <(find "$root" -type f \( -perm -u+x -o -name '*.dylib' \) -print0)
}

zip_payload() {
    local dir="$1" dest="$2"
    rm -f "$dest"
    local parts=(Payload)
    [[ -d "$dir/SwiftSupport" ]] && parts+=(SwiftSupport)
    (cd "$dir" && zip -qry "$dest" "${parts[@]}")
}

strip_signatures "$APP"
zip_payload "$WORK/full" "$OUT/Telegram-sandbox-unsigned.ipa"

cp -R "$WORK/full" "$WORK/noext"
NOEXT_APP="$WORK/noext/Payload/$(basename "$APP")"
rm -rf "$NOEXT_APP/PlugIns" "$NOEXT_APP/Extensions" "$NOEXT_APP/Watch"
zip_payload "$WORK/noext" "$OUT/Telegram-sandbox-unsigned-noext.ipa"

PLIST="$APP/Info.plist"
BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST" 2>/dev/null || echo '?')"
VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null || echo '?')"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST" 2>/dev/null || echo '?')"
EXTS="$(ls "$APP/PlugIns" 2>/dev/null | tr '\n' ' ' || true)"

{
    echo "### IPA"
    echo ""
    echo "| | |"
    echo "|---|---|"
    echo "| bundle id | \`$BID\` |"
    echo "| version | $VER ($BUILD) |"
    echo "| extensions in full IPA | ${EXTS:-none} |"
    for f in "$OUT"/*.ipa; do
        echo "| $(basename "$f") | $(du -h "$f" | cut -f1) |"
    done
} | tee "$OUT/ipa-info.md"
