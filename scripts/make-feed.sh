#!/bin/zsh
# Sign the exact, final archive of a release. Never re-zip it after this step.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SPARKLE_BIN:?Set SPARKLE_BIN to the verified Sparkle 2.11.0 release tools directory}"
archive="dist/BitMatch.zip"
account="io.github.qkdeoddl12.BitMatch"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -x -k "$archive" "$work"
app="$work/BitMatch.app"
plist="$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
plist_value() { plutil -extract "$1" raw "$plist"; }
[[ "$(plist_value CFBundleIdentifier)" == "$account" ]]
[[ "$(plist_value SUPublicEDKey)" == "$("$SPARKLE_BIN/generate_keys" --account "$account" -p)" ]]
version="$(plist_value CFBundleShortVersionString)"
build="$(plist_value CFBundleVersion)"
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && "$build" == <-> ]]
[[ "$version" == "$(sed -n 's/^let appVersion = "\(.*\)"$/\1/p' Sources/BitMatch/Support.swift)" ]]
"$app/Contents/MacOS/BitMatch" --selftest > "$work/checks"
tail -1 "$work/checks"
sign_update() { "$SPARKLE_BIN/sign_update" --account "$account" "$@"; }
sig="$(sign_update -p "$archive")"
sign_update --verify "$archive" "$sig"
feed="$work/appcast.xml"
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BitMatch</title>
    <sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
    <item>
      <title>BitMatch $version</title>
      <link>https://github.com/qkdeoddl12/BitMatch/releases/tag/v$version</link>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(plist_value LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <enclosure url="https://github.com/qkdeoddl12/BitMatch/releases/download/v$version/BitMatch.zip"
                 sparkle:edSignature="$sig" length="$(stat -f %z "$archive")" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
sign_update "$feed"
sign_update --verify "$feed"
xmllint --noout "$feed"
cp "$feed" dist/appcast.xml
(cd dist && shasum -a 256 BitMatch.zip appcast.xml > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
swift scripts/verify-release.swift "$app" dist
