#!/bin/bash
# TEMPORARY: the variants again and again, with the input method as on a Mac that never used it (#687). $1 seconds.
set -uo pipefail
mkdir -p /tmp/bin shots
for one in forget:.github/tmp-mac/forget.swift input:tests/screens/input-source.swift frames:tests/screens/window-frames.swift; do swiftc -o "/tmp/bin/${one%%:*}" "${one#*:}"; done
python3 -I .github/tmp-mac/variants.py; for v in old-short new-short old-full new-full; do bash -n "tests/screens/$v.sh" || exit 1; done
anew() {
  /tmp/bin/forget
  sudo pkill -KILL JapaneseIM; sudo pkill -KILL imklaunchagent; sudo pkill -KILL TextInputMenuAgent; pkill -KILL TextInputSwitcher
  sudo rm -rf /Users/runner/Library/Containers/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Containers/*JapaneseIM* /Users/runner/Library/Group\ Containers/*Kotoeri* /Users/runner/Library/Preferences/com.apple.inputmethod.Kotoeri* /Users/runner/Library/Application\ Support/*Kotoeri* /Users/runner/Library/Caches/com.apple.inputmethod.Kotoeri*
  sudo pkill -KILL cfprefsd; sudo pkill -KILL containermanagerd
  sudo purge
}
n=0
while [ "$SECONDS" -lt "$1" ]; do for kind in old-short new-short old-short new-short old-short new-short old-full new-full; do
  n=$((n + 1)) began=$SECONDS; rm -f shots/composing.png; anew
  if bash "tests/screens/$kind.sh" shots > /tmp/round.txt 2>&1; then r=ok; else r=FAILED; fi
  echo "RND $n $kind $r $((SECONDS - began))s $(md5 -q shots/composing.png 2> /dev/null | cut -c1-8) $(grep -E '^READY|^ok:|^the |^a |^Japanese|^upaa|^stopped|^not so' /tmp/round.txt | cut -c1-110 | tr '\n' ';')"
  [ "$kind" != new-short -a "$kind" != new-full ] || [ "$r" = ok ] || sed "s/^/OUT $n /" /tmp/round.txt | head -40
done; done
echo 'RND end'
