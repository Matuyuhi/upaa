#!/bin/bash
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/app"; A="$W/Stand.app/Contents"; mkdir -p "$A/MacOS" "$A/Resources"
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>t.stand</string><key>CFBundleExecutable</key><string>app</string></dict></plist>' > "$A/Info.plist"
swiftc -O -swift-version 5 -o "$A/MacOS/app" "$T/main.swift" "$T/Chrome.swift" $(cat "$T/sources.txt") 2>&1 | grep -E "error"; [ -x "$A/MacOS/app" ] || exit 1
python3 "$T/make.py" "$W/t" 200 5 60
for _ in 1 2 3; do sudo purge; echo "== not read before (purge)"; "$A/MacOS/app" measure "$W/t" 200 | grep "': [0-9.]* s with" | head -2; done
