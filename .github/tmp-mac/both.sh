#!/bin/bash
# TEMPORARY: round.sh again and again, by turns in upaa and in the app with only a text view, with the input method as on a
# Mac that never used it and nothing of it in memory (#687). $1 seconds.
set -uo pipefail
sudo mkdir -p /Library/Preferences/Logging
sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Private-Data -bool true
sudo pkill -KILL -x logd; sleep 1
mkdir -p logs /tmp/bin build/field.app/Contents/MacOS
swiftc -O -o build/field.app/Contents/MacOS/field .github/tmp-mac/main.swift .github/tmp-mac/Note.swift || exit 1
cat > build/field.app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.matuyuhi.field</string><key>CFBundleExecutable</key><string>field</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>field</string><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
codesign --force --sign - build/field.app
for one in forget:.github/tmp-mac/forget.swift input:tests/screens/input-source.swift frames:tests/screens/window-frames.swift; do swiftc -o "/tmp/bin/${one%%:*}" "${one#*:}"; done
anew() {
  /tmp/bin/forget
  sudo pkill -KILL JapaneseIM; sudo pkill -KILL imklaunchagent; sudo pkill -KILL TextInputMenuAgent; pkill -KILL TextInputSwitcher
  sudo rm -rf /Users/runner/Library/Containers/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Containers/*JapaneseIM* /Users/runner/Library/Group\ Containers/*Kotoeri* /Users/runner/Library/Preferences/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Application\ Support/*Kotoeri* /Users/runner/Library/Caches/com.apple.inputmethod.Kotoeri*
  sudo pkill -KILL cfprefsd; sudo pkill -KILL containermanagerd
  sudo purge
}
n=0
one() {
  n=$((n + 1)); local target="$1" began=$SECONDS out="logs/$n.out" log="logs/$n.log" from result; from="$(date '+%Y-%m-%d %H:%M:%S')"
  anew
  bash .github/tmp-mac/round.sh "$target" > "$out" 2>&1
  sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" AND sender == "InputMethodKit"' 2> /dev/null | grep -vE '\) Get ' | awk '/^20[0-9][0-9]-/ { print "IM", $2, substr($0, index($0, "(InputMethodKit)") + 17); next } NF { print "IM", "-", $0 }' | cut -c1-200 > "$log"
  # In the order of time. Every line of an exception stays under its first.
  { grep '^EV ' "$out"; awk '{ if ($2 == "-") $2 = last; last = $2; print }' "$log"; } | sort -s -k2,2 > "logs/$n.all"
  result="$(grep -E '^ok|^LOST|^the |^a |^Japanese' "$out" | head -1 | cut -c1-60)"
  # What went on between the candidates and the first Return after them.
  echo "RND $n $target $((SECONDS - began))s ${result:-?} exceptions=$(grep -c 'exception in' "$log") late=$(grep -o 'with time [0-9.]*' "$log" | cut -c11- | sort -n | tail -1) $(awk '/TEST the candidates/ { on = 1 } on && / key 36 / { exit } on && /Deactivate/ { d++ } on && /context deactivate/ { c++ } on && /app resigns/ { r++ } on && /app active/ { a++ } on && /^EV .* marked/ { m++ } END { print "after the candidates: Deactivate", d + 0, "context", c + 0, "app off", r + 0, "on", a + 0, "marked", m + 0 }' "logs/$n.all")"
  if [ "$result" = LOST ] || [ "$(cat "/tmp/shown-$target" 2> /dev/null | wc -l)" -lt 2 ]; then
    [ "$result" = LOST ] || echo >> "/tmp/shown-$target"
    awk '/key 49 / && !on { on = 1 } { line[NR] = $0 } on && !from { from = NR - 14 } END { for (i = from < 1 ? 1 : from; i <= NR && i < from + 90; i++) print line[i] }' "logs/$n.all" | cut -c1-900 | sed "s/^/ALL $n $target /"
  fi
}
while [ "$SECONDS" -lt "$1" ]; do for target in upaa field field upaa; do one "$target"; done; done
echo 'RND end'
