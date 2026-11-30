#!/usr/bin/env bash
# Integrates the Stars/Gift sandbox into a Telegram-iOS checkout.
# usage: scripts/sandbox/apply.sh /path/to/Telegram-iOS
# Idempotent: re-running syncs files and skips the already-applied patch.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DST="$(cd "${1:?usage: apply.sh /path/to/Telegram-iOS}" && pwd)"

if [[ ! -f "$DST/versions.json" || ! -f "$DST/submodules/DebugSettingsUI/Sources/DebugController.swift" ]]; then
    echo "error: $DST is not a Telegram-iOS checkout" >&2
    exit 1
fi

echo "==> module"
rm -rf "$DST/submodules/StarsGiftPreviewUI"
cp -R "$SRC/submodules/StarsGiftPreviewUI" "$DST/submodules/StarsGiftPreviewUI"

echo "==> CI + scripts"
mkdir -p "$DST/.github/workflows" "$DST/scripts/sandbox"
cp "$SRC/.github/workflows/stars-gift-sandbox-ipa.yml" "$DST/.github/workflows/"
cp "$SRC"/scripts/sandbox/*.sh "$DST/scripts/sandbox/"
chmod +x "$DST"/scripts/sandbox/*.sh

# Upstream CI runs on every push to master with a retired runner image; on a fork it only burns minutes.
if [[ -f "$DST/.github/workflows/build.yml" ]]; then
    echo "==> disabling upstream build.yml (renamed to build.yml.disabled)"
    mv "$DST/.github/workflows/build.yml" "$DST/.github/workflows/build.yml.disabled"
fi

echo "==> debug menu patch"
cd "$DST"
if grep -q '^import StarsGiftPreviewUI$' submodules/DebugSettingsUI/Sources/DebugController.swift; then
    echo "    already applied"
elif git apply --check "$SRC/patches/0001-debug-menu-stars-gift-preview.patch" 2>/dev/null; then
    git apply "$SRC/patches/0001-debug-menu-stars-gift-preview.patch"
    echo "    applied"
elif git apply --3way "$SRC/patches/0001-debug-menu-stars-gift-preview.patch"; then
    echo "    applied with 3-way merge — review: git diff submodules/DebugSettingsUI"
else
    echo "error: patch does not apply to this revision; upstream DebugController moved." >&2
    echo "       the change is 6 hunks — see patches/0001-*.patch and apply by hand." >&2
    exit 1
fi

echo
echo "done. next:"
echo "  git checkout -b sandbox/stars-gift"
echo "  git add -A && git commit -m 'Stars/Gift synthetic preview sandbox + CI'"
echo "  git push -u origin sandbox/stars-gift      # triggers the IPA workflow"
