#!/bin/zsh
# Makes a notarized download: tests, builds, signs with your Developer ID, has Apple check it, and packs a disk image.
# Without a Developer ID, push a tag instead and GitHub publishes one that isn't notarized. See docs/RELEASING.md.
#
# You need this once:
#   1. A paid Apple Developer account and a "Developer ID Application" certificate in your keychain.
#   2. Notary credentials saved under a name of your choice (it asks for an app-specific password):
#        xcrun notarytool store-credentials daybench
# Then:
#   ./release.sh            uses the notary profile "daybench"
#
# It never publishes anything. The last line it prints is the command that would.
set -euo pipefail
cd "$(dirname "$0")"
PROFILE="${NOTARY_PROFILE:-daybench}"
APP=build/Daybench.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ZIP=build/notarize.zip
DMG=build/Daybench.dmg

IDENTITY="${DEVELOPER_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
if [[ -z "$IDENTITY" ]]; then
  echo "No Developer ID Application certificate found. See the notes at the top of this file."
  echo "To publish without notarization, push a version tag. See docs/RELEASING.md."
  exit 1
fi

./test.sh
./build.sh
codesign --force --options runtime --entitlements Resources/Daybench.entitlements --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
rm "$ZIP"
Tools/make-dmg.sh "$APP" "$DMG"      # the app now carries Apple's ticket

echo
echo "Ready: $DMG"
echo "SHA-256: $(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "To publish: gh release create v$VERSION $DMG --title \"Daybench $VERSION\" --notes-file CHANGELOG.md"
