#!/bin/zsh
# Regenerates the icon, the README screenshot and the link preview card from the SwiftUI views.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN=".build/release/BitMatch"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

"$BIN" --render icon "$WORK/icon.png"
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET" Resources docs
for size in 16 32 128 256 512; do
    sips -z $size $size "$WORK/icon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double "$WORK/icon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
sips -z 256 256 "$WORK/icon.png" --out docs/icon.png >/dev/null

# The README is in English, so render the screenshot in English too.
"$BIN" -AppleLanguages "(en)" --render popover docs/screenshot.png
"$BIN" -AppleLanguages "(en)" --render profile docs/profile.png
"$BIN" -AppleLanguages "(ko)" --render profile docs/profile-ko.png
for kind in manual diagnostics; do
    "$BIN" -AppleLanguages "(en)" -AppleLocale en_US --render "$kind" "docs/$kind.png"
    "$BIN" -AppleLanguages "(ko)" -AppleLocale ko_KR --render "$kind" "docs/$kind-ko.png"
done
# Upload this one by hand under the repository's Settings > Social preview.
"$BIN" -AppleLanguages "(en)" --render social docs/social-preview.png
echo "Wrote Resources/AppIcon.icns, docs/icon.png, docs/screenshot.png, docs/profile*.png, docs/social-preview.png"
