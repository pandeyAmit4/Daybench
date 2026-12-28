#!/bin/zsh
# Compiles a list of Swift files, redoing only the ones that changed since last time. Used by build.sh --fast and test.sh.
#   Tools/compile.sh <output> <work folder> <files...>
set -euo pipefail
OUT=$1; WORK=$2; shift 2
mkdir -p "$WORK"
{
  print -n "{\"\": {\"swift-dependencies\": \"$WORK/module.swiftdeps\"}"
  for f in "$@"; do
    n=${f//\//-}; n=${n%.swift}
    print -n ", \"$f\": {\"object\": \"$WORK/$n.o\", \"swift-dependencies\": \"$WORK/$n.swiftdeps\"}"
  done
  print "}"
} > "$WORK/map.json"
xcrun swiftc -Onone -incremental -enable-batch-mode -j "$(sysctl -n hw.ncpu)" -module-name Daybench -output-file-map "$WORK/map.json" \
  ${SWIFT_FLAGS:-} -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  "$@" -o "$OUT" -framework SwiftUI -framework AppKit -framework AppIntents -framework CoreImage -framework IOKit -framework Vision -framework CoreWLAN -framework QuickLookUI -lsqlite3
