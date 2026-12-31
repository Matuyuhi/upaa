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
  n=$((n + 1)); local target="$1" how="$2" began=$SECONDS out="logs/$n.out" log="logs/$n.log" from result; from="$(date '+%Y-%m-%d %H:%M:%S')"
  anew
  bash .github/tmp-mac/round.sh "$target" "$how" > "$out" 2>&1
  sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" AND sender == "InputMethodKit"' 2> /dev/null | grep -vE '\) Get ' | awk '/^20[0-9][0-9]-/ { print "IM", $2, substr($0, index($0, "(InputMethodKit)") + 17); next } NF { print "IM", "-", $0 }' | cut -c1-200 > "$log"
  # In the order of time. Every line of an exception stays under its first.
  { grep '^EV ' "$out"; awk '{ if ($2 == "-") $2 = last; last = $2; print }' "$log"; } | sort -s -k2,2 > "logs/$n.all"
  result="$(grep -E '^ok|^LOST|^the |^a |^Japanese' "$out" | head -1 | cut -c1-60)"
  # Seconds from the second Space to Control-J, and what macOS did from then to the first Return.
  awk -v head="RND $n $target $how $((SECONDS - began))s ${result:-?} exceptions=$(grep -c 'exception in' "$log") late=$(grep -o 'with time [0-9.]*' "$log" | cut -c11- | sort -n | tail -1)" '
    function at(t,  p) { split(t, p, ":"); return p[1] * 3600 + p[2] * 60 + p[3] }
    / down 34 / { spaces = 0; last = 0 } / key 49 flags/ { spaces++; if (spaces <= 2) { last = at($2); split($0, q, " in "); took = took " " q[2] } }
    last && !done && /Overriding/ && !j { j = at($2) } last && / key 38 flags/ { split($0, q, " in "); took = took " J" q[2] }
    last && !done && / key 36 / { done = 1 }
    last && !done && /Deactivate/ { d++ } last && !done && /context deactivate/ { c++ } last && !done && /app resigns/ { r++ }
    last && !done && /^EV .* marked ""/ { e++ }
    END { printf "%s J+%.2f took%s Deactivate %d context %d off %d emptied %d\n", head, j - last, took, d, c, r, e }' "logs/$n.all"
  if [ "$result" = LOST ] || [ "$(cat "/tmp/shown-$target$how" 2> /dev/null | wc -l)" -lt 1 ]; then
    [ "$result" = LOST ] || echo >> "/tmp/shown-$target$how"
    awk '{ line[NR] = $0 } / down 3 / { from = NR - 3 } END { for (i = from < 1 ? 1 : from; i <= NR && i < from + 75; i++) print line[i] }' "logs/$n.all" | cut -c1-1200 | sed "s/^/ALL $n $target /"
  fi
}
export TEXT=short
while [ "$SECONDS" -lt "$1" ]; do
  for round in 'upaa 0' 'upaa 0.3' 'upaa 1' 'upaa human' 'upaa noj' 'field 0' 'field human'; do one ${round% *} ${round#* }; done
done
echo 'RND end'
