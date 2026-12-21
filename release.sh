#!/bin/zsh
# Makes the download: tests, builds, signs with your Developer ID, has Apple notarize it, and packs a zip.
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
ZIP="build/Daybench-$VERSION.zip"

IDENTITY="${DEVELOPER_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
if [[ -z "$IDENTITY" ]]; then
  echo "No Developer ID Application certificate found. See the notes at the top of this file."
  echo "Don't publish a build signed any other way: macOS would tell people it's from an unidentified developer."
  exit 1
fi

./test.sh
./build.sh
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
rm "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"      # again, now with Apple's ticket inside

echo
echo "Ready: $ZIP"
echo "SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
echo "To publish: gh release create v$VERSION $ZIP --title \"Daybench $VERSION\" --notes-file CHANGELOG.md"
