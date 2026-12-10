
#!/bin/bash
# Signed + notarized DMG for public download.
# Needs: a "Developer ID Application" certificate in your Keychain (Apple Developer Program, $99/yr)
# and a notary profile saved once with:
#   xcrun notarytool store-credentials hostdeck-notary --apple-id YOU@EXAMPLE.COM --team-id TEAMID
# Usage: SIGN_ID="Developer ID Application: Your Name (TEAMID)" VERSION=0.1.0 scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_ID:?set SIGN_ID to your Developer ID Application identity}"
VERSION="${VERSION:-0.1.0}"
SIGN_ID="$SIGN_ID" VERSION="$VERSION" scripts/bundle.sh release
codesign --force --timestamp --options runtime --sign "$SIGN_ID" dist/HostDeck.app
codesign --verify --strict --verbose=2 dist/HostDeck.app
DMG="dist/HostDeck-$VERSION.dmg"
rm -f "$DMG"
STAGE="$(mktemp -d)"
cp -R dist/HostDeck.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "HostDeck $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile hostdeck-notary --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Ready to publish: $DMG"
