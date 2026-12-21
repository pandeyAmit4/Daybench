#!/bin/zsh
# Packs an app into a disk image: open it, drag Daybench onto Applications, done.
#   Tools/make-dmg.sh build/Daybench.app build/Daybench.dmg
set -euo pipefail
APP=$1; DMG=$2
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Daybench.app"
ln -s /Applications "$STAGE/Applications"
# Without Apple's notarization, macOS blocks the first launch and doesn't say what to do about it.
if codesign -dv "$APP" 2>&1 | grep -q "Signature=adhoc"; then
  cat > "$STAGE/Opening it the first time.txt" <<'T'
1. Drag Daybench onto Applications.
2. Open Daybench. macOS says it can't check it. Click Done.
3. Open System Settings > Privacy & Security, scroll down and click Open Anyway.

You only do this once per version. macOS asks because Daybench isn't notarized
by Apple, which needs a paid developer account. The code and the build are public:
https://github.com/pandeyAmit4/Daybench
T
fi
rm -f "$DMG"
hdiutil create -quiet -volname Daybench -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
echo "Packed $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
