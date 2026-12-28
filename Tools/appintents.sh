#!/bin/zsh
# Generates Metadata.appintents for Apple Shortcuts support when Xcode's appintentsmetadataprocessor is available.
#   Tools/appintents.sh <resources-dir> <work-dir> <swift-sources...>
set -euo pipefail
RESOURCES=$1; WORK=$2; shift 2

PROC=$(xcrun --find appintentsmetadataprocessor 2>/dev/null || true)
if [[ -z "$PROC" || ! -x "$PROC" ]]; then
  echo "Note: appintentsmetadataprocessor not found (install Xcode to bundle Shortcuts metadata)."
  exit 0
fi

SDK=$(xcrun --sdk macosx --show-sdk-path)
TOOLCHAIN=$(dirname $(dirname $(dirname $(xcrun --find swiftc))))
PROTO_SRC="$TOOLCHAIN/usr/share/swift/SwiftConstantValues/AppIntents.json"
if [[ ! -f "$PROTO_SRC" ]]; then
  echo "Note: AppIntents.json not found in toolchain; skipping Shortcuts metadata."
  exit 0
fi

mkdir -p "$WORK"
PROTO_LIST="$WORK/protocols.json"
if [[ ! -f "$PROTO_LIST" || "$PROTO_SRC" -nt "$PROTO_LIST" ]]; then
  /usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); json.dump(d["constValueProtocols"], open(sys.argv[2],"w"))' "$PROTO_SRC" "$PROTO_LIST"
fi

# Extract Swift constant values only for Sources/AppIntents.swift (the only file defining AppIntent/AppEnum/AppShortcutsProvider).
MAP="$WORK/constmap.json"
{
  print -n "{"
  first=1
  for f in "$@"; do
    [[ $first -eq 0 ]] && print -n ", "
    first=0
    n=${f//\//-}; n=${n%.swift}
    if [[ "$f" == *"AppIntents.swift" ]]; then
      print -n "\"$f\": {\"const-values\": \"$WORK/$n.swiftconstvalues\"}"
    else
      print -n "\"$f\": {}"
    fi
  done
  print "}"
} > "$MAP"

xcrun swiftc -typecheck -swift-version 5 -parse-as-library -module-name Daybench \
  -target arm64-apple-macos26.0 -sdk "$SDK" \
  -output-file-map "$MAP" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$PROTO_LIST" \
  -emit-const-values \
  "$@"

CONSTVAL="$WORK/Sources-AppIntents.swiftconstvalues"
if [[ ! -f "$CONSTVAL" ]]; then
  echo "Note: AppIntents const-values were not emitted; skipping Shortcuts metadata."
  exit 0
fi

print -r -- "$PWD/Sources/AppIntents.swift" > "$WORK/sources.txt"
print -r -- "$PWD/$CONSTVAL" > "$WORK/constvals.txt"
XCV=$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')
XCV=${XCV:-16A242}

rm -rf "$RESOURCES/Metadata.appintents"
"$PROC" \
  --output "$RESOURCES" \
  --toolchain-dir "$TOOLCHAIN" \
  --module-name Daybench \
  --sdk-root "$SDK" \
  --xcode-version "$XCV" \
  --platform-family macOS \
  --deployment-target 26.0 \
  --target-triple arm64-apple-macos26.0 \
  --source-file-list "$WORK/sources.txt" \
  --swift-const-vals-list "$WORK/constvals.txt" \
  --no-app-shortcuts-localization \
  --quiet-warnings \
  --force
