#!/bin/bash
# TEMPORARY: composing.sh as on main (old) and with a first text that does not count (new), again and again (#687).
# $1 seconds, then the kinds: old, new; -cut: macOS's connection to the input method ends between the first two Spaces typed;
# -anew: the input method is taken out of the inputs and started anew before.
mkdir -p shots /tmp/bin
swiftc -o /tmp/bin/input tests/screens/input-source.swift
swiftc -o /tmp/bin/frames tests/screens/window-frames.swift
swiftc -o /tmp/bin/forget .github/tmp-mac/forget.swift
for kind in old new; do
  sed -e 's|^swiftc -o "$work/input".*|cp /tmp/bin/input "$work/input"|' -e 's|^swiftc -o "$work/frames".*|cp /tmp/bin/frames "$work/frames"|' ".github/tmp-mac/composing-$kind.sh" > "tests/screens/$kind.sh"
  sed 's#^"$work/input" com.apple.inputmethod.*#/tmp/bin/forget; pkill -KILL JapaneseIM || true; &#' "tests/screens/$kind.sh" > "tests/screens/$kind-anew.sh"
done
cut='events "key code 49"; if [ ! -e "$work/cut" ]; then touch "$work/cut"; sleep 0.3; sudo pkill -KILL imklaunchagent; fi; events "key code 49"'
sed -e 's/ 14 49 49; do/ 14; do/' -e "s#^  press \"\${keys\[@\]}\"#&; $cut#" tests/screens/old.sh > tests/screens/old-cut.sh
sed -e 's/ 14 49 49; do/ 14; do/' -e "s#^  press \"\${sentence\[@\]}\"#&; events 'key code 49'; events 'key code 49'#" -e "s#^warm() { press 'key code 102' 'key code 104' \"\${sentence\[@\]}\"#& \&\& { $cut; }#" tests/screens/new.sh > tests/screens/new-cut.sh
for kind in old new; do diff "tests/screens/$kind.sh" "tests/screens/$kind-cut.sh"; bash -n "tests/screens/$kind-cut.sh"; done
n=0; seconds=$1; shift
while [ "$SECONDS" -lt "$seconds" ]; do for kind; do
  n=$((n + 1)); rm -f shots/composing.png; began=$SECONDS
  if bash "tests/screens/$kind.sh" shots > /tmp/round.txt 2>&1; then r=passed; else r=FAILED; fi
  echo "WARM $kind $n $r $((SECONDS - began))s $(md5 -q shots/composing.png 2> /dev/null) $(grep -E '^ok:|^the |^a |^no|^the' /tmp/round.txt | cut -c1-140 | tr '\n' ';')"
done; done
echo "WARM end"
