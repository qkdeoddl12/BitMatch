#!/bin/zsh
# Optional release path when a distribution identity and notary credentials are available.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${CODE_SIGN_IDENTITY:?Provide a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Provide the existing notarytool keychain profile name}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/BitMatch.app"
APP="$app" ./build.sh
"$app/Contents/MacOS/BitMatch" --selftest
ditto -c -k --keepParent "$app" "$work/submission.zip"
xcrun notarytool submit "$work/submission.zip" --keychain-profile "$NOTARY_PROFILE" \
    --wait --output-format plist > "$work/submission.plist"
[[ "$(plutil -extract status raw "$work/submission.plist")" == "Accepted" ]] || {
    plutil -p "$work/submission.plist"
    exit 1
}
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict "$app"
spctl --assess --type execute "$app"
mkdir -p dist
ditto -c -k --keepParent "$app" "$work/BitMatch.zip"
cp "$work/BitMatch.zip" dist/BitMatch.zip
echo "Notarized dist/BitMatch.zip. Sign the final archive with scripts/make-feed.sh."
