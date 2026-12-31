#!/bin/bash
# TEMPORARY: round.sh again and again, with the input method as on a Mac that never used it (#687). $1 seconds.
set -uo pipefail
anew() {
  /tmp/bin/forget
  sudo pkill -KILL JapaneseIM; sudo pkill -KILL imklaunchagent; sudo pkill -KILL TextInputMenuAgent; pkill -KILL TextInputSwitcher
  sudo rm -rf /Users/runner/Library/Containers/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Containers/*JapaneseIM* /Users/runner/Library/Group\ Containers/*Kotoeri* /Users/runner/Library/Preferences/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Application\ Support/*Kotoeri* /Users/runner/Library/Caches/com.apple.inputmethod.Kotoeri*
  sudo pkill -KILL cfprefsd; sudo pkill -KILL containermanagerd
  sudo purge
}
n=0
one() {
  n=$((n + 1)); local began=$SECONDS from out result
  anew; from="$(date '+%Y-%m-%d %H:%M:%S')"
  out="$(bash .github/tmp-mac/round.sh "$1" "$2" 2>&1 | grep -E '^LINES|^OTHER' | head -1)"
  result="$(python3 -I .github/tmp-mac/judge.py "$2" "$out")"
  echo "RND $n $1 $2 $result $((SECONDS - began))s exceptions=$(sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" AND sender == "InputMethodKit"' 2> /dev/null | grep -c 'exception in') $out"
}
while [ "$SECONDS" -lt "$1" ]; do
  for round in 'new control' 'old control' 'new enter' 'new control' 'new return' 'new enter' 'old control' 'new three' 'new escape'; do [ "$SECONDS" -ge "$1" ] || one ${round% *} ${round#* }; done
done
echo 'RND end'
