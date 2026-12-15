#!/bin/bash
# Builds, signs and installs Nyativity into /Applications, then launches it.
set -euo pipefail
cd "$(dirname "$0")"
./build_app.sh
pkill -x Nyativity 2>/dev/null || true
sleep 1
rm -rf /Applications/Nyativity.app
ditto build/Nyativity.app /Applications/Nyativity.app
open /Applications/Nyativity.app
echo "Installed /Applications/Nyativity.app"
