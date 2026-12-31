#!/bin/bash
# TEMPORARY: /tmp/apps/old.app as on main, /tmp/apps/new.app with this change (#687).
set -euo pipefail
mkdir -p /tmp/apps /tmp/bin
for one in forget:.github/tmp-mac/forget.swift input:tests/screens/input-source.swift frames:tests/screens/window-frames.swift; do swiftc -o "/tmp/bin/${one%%:*}" "${one#*:}" & done; wait
python3 .github/tmp-mac/note.py
CONFIG=release sh scripts/build-app.sh; ditto build/upaa.app /tmp/apps/new.app
git checkout -- Sources
for f in .github/tmp-mac/old/*.txt; do cp "$f" "Sources/UpaaKit/Terminal/$(basename "$f" .txt).swift"; done
python3 .github/tmp-mac/note.py
CONFIG=release sh scripts/build-app.sh; ditto build/upaa.app /tmp/apps/old.app
git checkout -- Sources; ditto /tmp/apps/new.app build/upaa.app
cmp /tmp/apps/old.app/Contents/MacOS/upaa /tmp/apps/new.app/Contents/MacOS/upaa && { echo 'the apps are the same'; exit 1; } || true
sudo mkdir -p /Library/Preferences/Logging
sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Private-Data -bool true
sudo pkill -KILL -x logd; sleep 1
