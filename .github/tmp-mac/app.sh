#!/bin/bash
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/app"; mkdir -p "$W/p"
make_app() { # name, flags and sources
  A="$W/$1.app/Contents"; mkdir -p "$A/MacOS" "$A/Resources"
  printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>t.%s</string><key>CFBundleExecutable</key><string>app</string><key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>ja</string></array></dict></plist>' "$1" > "$A/Info.plist"
  cp -R Resources/ja.lproj "$A/Resources/"; shift
  swiftc -O -swift-version 5 -o "$A/MacOS/app" "$T/main.swift" "$T/Chrome.swift" "$@" 2>&1 | grep error:
}
cp "$T/ListSheet.before.txt" "$W/ListSheet.swift"
make_app after -D AFTER $(cat "$T/sources.txt") &
make_app before "$W/ListSheet.swift" $(grep -v -e /ListSheet.swift -e OpenMark "$T/sources.txt") &
python3 "$T/make.py" "$W/t" 200 5 60 0.02; wait
sysctl -n machdep.cpu.brand_string
"$W/after.app/Contents/MacOS/app" pictures "$W/p" -AppleLanguages '(ja)' & p=$!; for _ in $(seq 40); do kill -0 $p 2>/dev/null || break; sleep 1; done; kill $p 2>/dev/null
cat "$W/t"/* > /dev/null
for n in 1 2; do for b in before after; do echo "== $b"; "$W/$b.app/Contents/MacOS/app" measure "$W/t" 200 -AppleLanguages '(ja)' | grep -v "without conv"; done; done
for f in "$W"/p/*.png; do sips -s format jpeg -s formatOptions 75 "$f" --out "${f%.png}.jpg" > /dev/null; echo "PICTURE $(basename "$f" .png) $(base64 -i "${f%.png}.jpg" | tr -d '\n')"; done
