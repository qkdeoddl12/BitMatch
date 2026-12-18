# Releasing BitMatch

Use an Apple silicon Mac. Change the version in Support.swift and run the release build and offline checks. SwiftPM verifies the SHA-256 of the Sparkle framework specified in Package.swift.

~~~sh
./scripts/make-art.sh
./build.sh
BitMatch.app/Contents/MacOS/BitMatch --selftest
BitMatch.app/Contents/MacOS/BitMatch --inspect-outputs
~~~

The second command in the app prints advertised capabilities without applying them. Run live listening tests separately on a USB DAC with the amplifier level low. Check a CD track, a hi-res track, a Spotify handoff and a Safari tab. Check recording protection, hot-plugging, sleep and wake, and restoration after uninterrupted silence. Report only the tests actually completed.

## Package

For an ad hoc release, create the final archive with the following commands and explicitly disclose the absence of Apple notarization in the release notes.

~~~sh
mkdir -p dist
ditto -c -k --keepParent BitMatch.app dist/BitMatch.zip
~~~

For Apple distribution signing, set CODE_SIGN_IDENTITY to the full name of the Developer ID Application identity and NOTARY_PROFILE to an existing notarytool Keychain profile. Run ./scripts/notarize.sh in place of the ad hoc packaging commands. The script signs nested helpers, submits the archive, checks acceptance, staples the ticket and repackages the app. See [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [Sparkle helper signing](https://sparkle-project.org/documentation/sandboxing/).

## Authenticate and publish

Use the [Sparkle 2.11.0 release tools](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0) with the same Keychain account as the shipping app. The SHA-256 of Sparkle-2.11.0.tar.xz used for 1.0 is 34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e. Point SPARKLE_BIN at the extracted bin directory. Keep the signing key private and backed up securely. The matching public key is embedded in build.sh. Replacing the key breaks the update path for existing installs.

~~~sh
./scripts/make-feed.sh
swift scripts/verify-release.swift /Applications/BitMatch.app dist
(cd dist && shasum -a 256 -c SHA256SUMS)
~~~

Attach BitMatch.zip, appcast.xml and SHA256SUMS to the same GitHub release tagged v followed by the version. Upload all three before publishing as latest. The app checks the latest release's appcast.xml and retrieves the update ZIP from the versioned URL. Re-download the public assets, verify against an already trusted app and confirm the tag points to the tested commit. Never edit the feed after signing. See [Sparkle publication](https://sparkle-project.org/documentation/publishing/).
