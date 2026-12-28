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
assets() { sudo find /System/Library/AssetsV2 -maxdepth 2 -name '*.asset' | sort; }
# Takes out what macOS downloaded for the input method since the first round.
forget_assets() {
  local asset
  for asset in $(assets | comm -13 /tmp/assets-before -); do [ "${asset##*.}" = asset ] && sudo rm -rf "$asset"; done
  sudo pkill -KILL mobileassetd; sleep 1
}
one() {
  n=$((n + 1)); local kind="$1" began=$SECONDS from; from="$(date '+%Y-%m-%d %H:%M:%S')"
  case "$kind" in gone) sudo pkill -KILL JapaneseIM; forget_assets ;; gone-anew) anew; forget_assets ;; esac
  bash tests/screens/exc-cut.sh build/screenshots > "logs/$n.out" 2>&1
  sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" OR process == "upaa" AND (sender == "InputMethodKit" OR sender == "HIToolbox")' > "logs/$n.log" 2> /dev/null
  echo "EXC $n $kind $((SECONDS - began))s $(grep -E '^ok|LOST|^the |^a |^Japanese|^not' "logs/$n.out" | cut -c1-80 | tr '\n' ';') exceptions=$(grep -c 'exception in' "logs/$n.log") times=$(grep -o 'with time [0-9.]*' "logs/$n.log" | cut -c11- | tr '\n' ' ')"
  grep -E '\(InputMethodKit\) (Overriding|Setting marked|Inserting|Deactivate|exception)|MADownload|MANotPresent' "logs/$n.log" | awk '/Setting marked/ { m = $2; c++; next } c && !d { print m, "marked", c; d = 1 } { print $2, $0 }' | awk '/Overriding|Inserting|Deactivate|exception/ && !s { } { print }' | tail -14 | cut -c1-30,60-230 | sed "s/^/LINE $n /"
  if grep -q 'exception in' "logs/$n.log"; then
    shown=$((${shown:-0} + 1))
    [ "$shown" -gt 4 ] || grep -B60 -A70 'exception in' "logs/$n.log" | cut -c1-500 | sed "s/^/MSG $n /"
  fi
}
assets > /tmp/assets-before
grep -iE 'dict|linguistic' /tmp/assets-before | sed 's/^/BEFORE /'
one first
assets | comm -13 /tmp/assets-before - | sed 's/^/NEW /'
while [ "$SECONDS" -lt "$1" ]; do for kind in gone gone-anew; do one "$kind"; done; done
assets | comm -13 /tmp/assets-before - | sed 's/^/NEW /'
echo 'EXC end'
