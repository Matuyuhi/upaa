#!/bin/bash
# TEMPORARY: the first half of composing.sh again and again for $1 seconds, with what macOS told upaa when it fails (#687).
# plain: as it is. killed: the input method started anew just before the key for Japanese. fresh: before it is put among the
# inputs, as on a Mac where nothing used it. $2 is a command that keeps the Mac busy, if any.
mkdir -p shots /tmp/bin
swiftc -o /tmp/bin/input tests/screens/input-source.swift
swiftc -o /tmp/bin/forget .github/tmp-mac/forget.swift
swiftc -o /tmp/bin/frames tests/screens/window-frames.swift
sed -e 's|^swiftc -o "$work/input".*|cp /tmp/bin/input "$work/input"|' -e 's|^swiftc -o "$work/frames".*|cp /tmp/bin/frames "$work/frames"|' \
  -e 's|^echo "ok: composed $(cat "$work/entered")"|&; exit 0|' \
  -e 's|^# The clause in hiragana.*|echo "windows above: $("$work/frames" "$pid" above \| tr "\\n" "\|")" >\&2|' tests/screens/composing.sh > tests/screens/first-plain.sh
sed "s/^press 'key code 104'/pkill -KILL JapaneseIM || true; press 'key code 104'/" tests/screens/first-plain.sh > tests/screens/first-killed.sh
sed 's#^"$work/input" com.apple.inputmethod.*#pkill -KILL JapaneseIM || true; &#' tests/screens/first-plain.sh > tests/screens/first-fresh.sh
sed 's#^"$work/input" com.apple.inputmethod.*#/tmp/bin/forget; pkill -KILL JapaneseIM || true; pkill -KILL TextInputMenuAgent || true; &#' tests/screens/first-plain.sh > tests/screens/first-new.sh
diff tests/screens/composing.sh tests/screens/first-plain.sh; diff tests/screens/first-plain.sh tests/screens/first-killed.sh; diff tests/screens/first-plain.sh tests/screens/first-fresh.sh
n=0
one() {
  n=$((n + 1)); rm -f shots/composing.png
  if bash "tests/screens/first-$1.sh" shots > /tmp/round.txt 2>&1; then r=passed; else r=FAILED; fi
  echo "FIRST $1 $n $r $(md5 -q shots/composing.png 2> /dev/null) $(grep -E '^ok:|^the |^a |^not|^windows' /tmp/round.txt | cut -c1-110 | tr '\n' ';')"
  if [ "$r" = FAILED ] || [ "$n" -le 2 ]; then
    grep -E '^EV|IMKCF|^windows' /tmp/round.txt | awk '/key 104|key 46/ {p = 1} /IMKCF/ || p' | cut -c1-170 | sed "s/^/LOG $n /"
    [ "$r" = passed ] || swift .github/tmp-mac/ocr.swift shots/composing.png 2> /dev/null | sed "s/^/OCR $n /"
  fi
}
one plain
while [ "$SECONDS" -lt "$1" ]; do for how in ${HOWS:-new}; do one "$how"; done; done
echo "FIRST end"
