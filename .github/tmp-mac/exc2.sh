#!/bin/bash
# TEMPORARY: the first text of composing.sh again and again, with the input method started cold, and what it says of its own
# exception, in rounds that pass too (#687). $1 seconds.
set -uo pipefail
csrutil status
sudo mkdir -p /Library/Preferences/Logging
sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Private-Data -bool true
sudo pkill -KILL logd; sleep 2
UPAA_VERSION=v1.25.0 UPAA_APP_DIR="$PWD/build" UPAA_BIN_DIR="$PWD/build/bin" sh install.sh | tail -1
mkdir -p build/screenshots logs /tmp/bin
swiftc -o /tmp/bin/forget .github/tmp-mac/forget.swift
swiftc -o /tmp/bin/input tests/screens/input-source.swift
swiftc -o /tmp/bin/frames tests/screens/window-frames.swift
sed -e 's|^swiftc -o "$work/input".*|cp /tmp/bin/input "$work/input"|' -e 's|^swiftc -o "$work/frames".*|cp /tmp/bin/frames "$work/frames"|' \
  -e 's|^bash tests/screens/shoot.sh.*|sleep 1|' \
  -e 's#^reached entered entered || .*#reached entered entered || stop "LOST"#' \
  -e 's|^echo "ok: composed $(cat "$work/entered")"|&; exit 0|' tests/screens/composing.sh > tests/screens/exc-cut.sh
diff tests/screens/composing.sh tests/screens/exc-cut.sh
touch /tmp/mark
n=0
state() { sudo find /Users/runner/Library /private/var/folders /Library/Caches -newer /tmp/mark \( -iname '*kotoeri*' -o -iname '*JapaneseIM*' -o -iname '*inputmethod*' -o -path '*Kotoeri*' -o -path '*JapaneseIM*' -o -ipath '*LanguageModel*' -o -ipath '*japanese*' \) 2> /dev/null; }
# As on a Mac where nothing used the input method: out of the inputs, with no files of its own.
anew() {
  /tmp/bin/forget
  sudo pkill -KILL JapaneseIM; sudo pkill -KILL imklaunchagent; sudo pkill -KILL TextInputMenuAgent; pkill -KILL TextInputSwitcher
  sudo rm -rf /Users/runner/Library/Containers/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Containers/*JapaneseIM* /Users/runner/Library/Group\ Containers/*Kotoeri* /Users/runner/Library/Preferences/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Application\ Support/*Kotoeri* /Users/runner/Library/Caches/com.apple.inputmethod.Kotoeri*
  sudo pkill -KILL cfprefsd; sudo pkill -KILL containermanagerd
}
one() {
  n=$((n + 1)); local kind="$1" began=$SECONDS from; from="$(date '+%Y-%m-%d %H:%M:%S')"
  case "$kind" in anew) anew ;; anew-cold) anew; sudo purge ;; esac
  bash tests/screens/exc-cut.sh build/screenshots > "logs/$n.out" 2>&1
  sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" OR process == "upaa" AND (sender == "InputMethodKit" OR sender == "HIToolbox")' > "logs/$n.log" 2> /dev/null
  echo "EXC $n $kind $((SECONDS - began))s $(grep -E '^ok|LOST|^the |^a |^Japanese|^not' "logs/$n.out" | cut -c1-80 | tr '\n' ';') exceptions=$(grep -c 'exception in' "logs/$n.log") times=$(grep -o 'with time [0-9.]*' "logs/$n.log" | cut -c11- | tr '\n' ' ')"
  if grep -q 'exception in' "logs/$n.log"; then
    shown=$((${shown:-0} + 1))
    [ "$shown" -gt 4 ] || grep -B40 -A60 'exception in' "logs/$n.log" | cut -c1-400 | sed "s/^/MSG $n /"
  fi
}
one first
echo "private lines: $(grep -c '<private>' logs/1.log) of $(wc -l < logs/1.log)"
state | head -60 | sed 's/^/FILE /'
cut -c12-300 logs/1.log | awk '/Setting marked text/ { n++ } n >= 24' | head -150 | sed 's/^/ONE /'
while [ "$SECONDS" -lt "$1" ]; do for kind in anew anew-cold; do one "$kind"; done; done
ls ~/Library/Containers | grep -iE 'kotoeri|japanese' | sed 's/^/LEFT /'
echo 'EXC end'
