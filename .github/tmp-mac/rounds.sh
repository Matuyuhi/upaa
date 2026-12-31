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
  bash .github/tmp-mac/round.sh "$1" "$2" > /tmp/out.txt 2>&1
  out="$(grep -E '^LINES|^OTHER' /tmp/out.txt | head -1)"
  result="$(python3 -I .github/tmp-mac/judge.py "$2" "$out")"
  echo "RND $n $1 $2 $result $((SECONDS - began))s exceptions=$(sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" AND sender == "InputMethodKit"' 2> /dev/null | grep -c 'exception in') $out"
  case "$result $out" in
    "ok LINES waited 0 "*) ;;
    *) [ "$1 $result" = "old LOST" ] || { awk '/^EV .* down 3 / { on = 1 } on || !/^EV/' /tmp/out.txt | cut -c1-200 | head -150 | sed "s/^/OUT $n /"
       sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM" AND sender == "InputMethodKit"' 2> /dev/null | grep -vE '\) Get ' | cut -c12-220 | head -60 | sed "s/^/IMK $n /"; } ;;
  esac
}
while [ "$SECONDS" -lt "$1" ]; do
  for round in 'new control' 'old control' 'new control' 'new return' 'new control' 'old control' 'new three'; do [ "$SECONDS" -ge "$1" ] || one ${round% *} ${round#* }; done
done
echo 'RND end'
