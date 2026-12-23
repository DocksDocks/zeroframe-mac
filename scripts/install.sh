#!/bin/bash
# Builds Zeroframe.app and puts it into the Applications folder. Run it again to update.
set -euo pipefail
cd "$(dirname "$0")/.."

app="/Applications/Zeroframe.app"
seconds_to_quit=10
scripts/build-app.sh

# The running app brings every display back before it ends.
pkill -x Zeroframe || true
for ((waited = 0; waited < seconds_to_quit; waited++)); do
  pgrep -qx Zeroframe || break
  sleep 1
done
if pgrep -qx Zeroframe; then
  echo "Zeroframe did not quit. Quit it, and run this script again." >&2
  exit 1
fi

rm -rf "$app"
mv build/Zeroframe.app "$app"
open "$app"
echo "Installed $app"
