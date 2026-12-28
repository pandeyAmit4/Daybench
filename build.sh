#!/bin/zsh
# Builds Daybench.app with the Swift compiler (no Xcode project needed).
#   ./build.sh          optimized, what install.sh uses
#   ./build.sh --fast   unoptimized, and only recompiles what changed; for while you work on something
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Daybench.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/iconwork

SDK=$(xcrun --sdk macosx --show-sdk-path)
SOURCES=(${(f)"$(find Sources -name '*.swift' | sort)"})
if [[ "${1:-}" == "--fast" ]]; then
  Tools/compile.sh "$APP/Contents/MacOS/Daybench" build/fast $SOURCES
else
  xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 -sdk "$SDK" $SOURCES -o "$APP/Contents/MacOS/Daybench" \
    -framework SwiftUI -framework AppKit -framework AppIntents -framework CoreImage -framework IOKit -framework Vision -framework CoreWLAN -framework QuickLookUI -lsqlite3
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
Tools/appintents.sh "$APP/Contents/Resources" build/appintents $SOURCES

# App icon, redrawn whenever Tools/MakeIcon.swift changes.
ICNS=build/iconwork/AppIcon.icns
if [[ ! -f $ICNS || Tools/MakeIcon.swift -nt $ICNS ]]; then
  xcrun swiftc -O -target arm64-apple-macos26.0 -sdk "$SDK" Tools/MakeIcon.swift -o build/iconwork/makeicon
  build/iconwork/makeicon build/iconwork/icon1024.png
  ICONSET=build/iconwork/AppIcon.iconset; rm -rf $ICONSET; mkdir -p $ICONSET
  for s in 16 32 128 256 512; do
    sips -z $s $s build/iconwork/icon1024.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) build/iconwork/icon1024.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns $ICONSET -o $ICNS
fi
cp $ICNS "$APP/Contents/Resources/AppIcon.icns"

# Sign with a stable local identity so macOS privacy grants survive rebuilds.
# Create it once with Tools/make-signing-identity.sh.
KEYCHAIN="$HOME/Library/Application Support/Daybench/Signing/daybench-signing.keychain-db"
if [[ -f "$KEYCHAIN" ]]; then
  security unlock-keychain -p daybench "$KEYCHAIN"
  codesign --force --entitlements Resources/Daybench.entitlements --sign "Daybench Local Signing" --keychain "$KEYCHAIN" "$APP"
else
  echo "No local signing identity (run Tools/make-signing-identity.sh); signing ad-hoc. Privacy grants won't survive rebuilds."
  codesign --force --deep --entitlements Resources/Daybench.entitlements --sign - "$APP"
fi
echo "Built $APP"
