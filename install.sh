#!/bin/zsh
# Builds Daybench and installs it to /Applications, replacing the running copy.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
pkill -f "/Daybench.app/Contents/MacOS/Daybench" || true
# Daybench used to be called Orbit: quit and remove that older build if it's still around.
pkill -f "/Applications/Orbit.app/Contents/MacOS/Orbit" || true
sleep 1
rm -rf /Applications/Orbit.app
rm -rf /Applications/Daybench.app
cp -R build/Daybench.app /Applications/Daybench.app
open /Applications/Daybench.app
echo "Installed /Applications/Daybench.app"
