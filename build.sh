#!/bin/zsh
# Builds BitMatch.app next to this script.
#   ./build.sh                        build ./BitMatch.app
#   APP=dist/BitMatch.app ./build.sh  build somewhere else
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(sed -n 's/^let appVersion = "\(.*\)"$/\1/p' Sources/BitMatch/Support.swift)"
BUILD_NUMBER="$(echo "$VERSION" | awk -F. '{print $1*10000+$2*100+$3}')"
APP="${APP:-BitMatch.app}"

swift build -c release
BINARY="$(swift build -c release --show-bin-path)/BitMatch"

# Refuse to replace a directory that isn't a BitMatch bundle.
[[ "$APP" == */BitMatch.app || "$APP" == "BitMatch.app" ]] || exit 1
if [[ -e "$APP" ]]; then
    [[ ! -L "$APP" && -f "$APP/Contents/MacOS/BitMatch" ]] || exit 1
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/BitMatch"
mkdir -p "$APP/Contents/Frameworks"
ditto "$(dirname "$BINARY")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp Resources/Sparkle-LICENSE.txt "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>BitMatch</string>
    <key>CFBundleDisplayName</key><string>BitMatch</string>
    <key>CFBundleIdentifier</key><string>io.github.qkdeoddl12.BitMatch</string>
    <key>CFBundleExecutable</key><string>BitMatch</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.2</string>
    <key>SUFeedURL</key><string>https://github.com/qkdeoddl12/BitMatch/releases/latest/download/appcast.xml</string>
    <key>SUPublicEDKey</key><string>VWhnQEdugsTHNHJIkSg8owadP0mmMpf4KtiLVIKKuGA=</string>
    <key>SUEnableAutomaticChecks</key><false/>
    <key>SUAutomaticallyUpdate</key><false/>
    <key>SUEnableSystemProfiling</key><false/>
    <key>SUVerifyUpdateBeforeExtraction</key><true/>
    <key>SUAllowsPackageUpdates</key><false/>
    <key>SUAllowsKeyRotationBeforeExtraction</key><false/>
    <key>SURequireSignedFeed</key><true/>
    <key>SURequireFeedBundleIdentifier</key><true/>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

if [[ -n "${CODE_SIGN_IDENTITY:-}" ]]; then
    [[ "$CODE_SIGN_IDENTITY" == "Developer ID Application: "* ]] || exit 1
    framework="$APP/Contents/Frameworks/Sparkle.framework"
    helpers="$framework/Versions/B"
    sign_component() {
        codesign --force --sign "$CODE_SIGN_IDENTITY" --options runtime --timestamp "$@"
    }
    sign_component "$helpers/XPCServices/Installer.xpc"
    sign_component --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
    sign_component "$helpers/Autoupdate"
    sign_component "$helpers/Updater.app"
    sign_component "$framework"
    sign_component "$APP"
else
    codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "Built ${APP:a}"
