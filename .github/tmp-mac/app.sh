#!/bin/bash
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/app"; A="$W/Stand.app/Contents"; mkdir -p "$A/MacOS" "$A/Resources" "$W/p"
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>t.stand</string><key>CFBundleExecutable</key><string>app</string><key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>ja</string></array></dict></plist>' > "$A/Info.plist"
cp -R Resources/ja.lproj "$A/Resources/"
swiftc -O -swift-version 5 -o "$A/MacOS/app" "$T/main.swift" "$T/Chrome.swift" $(cat "$T/sources.txt") 2>&1 | grep -E "error|warning"; [ -x "$A/MacOS/app" ] || exit 1
sysctl -n machdep.cpu.brand_string hw.memsize
"$A/MacOS/app" pictures "$W/p" -AppleLanguages '(ja)' & p=$!; for _ in $(seq 60); do kill -0 $p 2>/dev/null || break; sleep 1; done; kill $p 2>/dev/null
python3 "$T/make.py" "$W/t" 200 5 60
echo "== read before"; "$A/MacOS/app" measure "$W/t" 200 -AppleLanguages '(ja)'
("$A/MacOS/app" measure "$W/t" 200 -AppleLanguages '(ja)' > /dev/null & p=$!; sleep 6; sample $p 2 -mayDie -file "$W/s.txt" > /dev/null 2>&1; sed -n '/Sort by top of stack/,/Binary Images/p' "$W/s.txt" | head -40; grep -nE "ConversationLine|SearchWords|FileLines|memmem|jsonObject" "$W/s.txt" | head -20; kill $p)
sudo purge; echo "== not read before (purge)"; "$A/MacOS/app" measure "$W/t" 200 -AppleLanguages '(ja)' | sed -n 1,2p
for f in "$W"/p/*.png; do sips -s format jpeg -s formatOptions 70 "$f" --out "${f%.png}.jpg" > /dev/null; echo "PICTURE $(basename "$f" .png) $(base64 -i "${f%.png}.jpg" | tr -d '\n')"; done
