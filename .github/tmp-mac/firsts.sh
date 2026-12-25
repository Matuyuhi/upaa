#!/bin/bash
# TEMPORARY: composing.sh on a Mac where nothing used Japanese input, then a few times with an input method started anew, with
# upaa's log when a text or the picture is not as usual (#687). $1 seconds, $2 old or new.
mkdir -p shots /tmp/bin
swiftc -o /tmp/bin/input tests/screens/input-source.swift
swiftc -o /tmp/bin/frames tests/screens/window-frames.swift
swiftc -o /tmp/bin/forget .github/tmp-mac/forget.swift
sed -e 's|^swiftc -o "$work/input".*|cp /tmp/bin/input "$work/input"|' -e 's|^swiftc -o "$work/frames".*|cp /tmp/bin/frames "$work/frames"|' \
  -e 's#^"$work/input" com.apple.inputmethod.*#/tmp/bin/forget; pkill -KILL JapaneseIM || true; &#' \
  -e 's|^input_method STOP|echo "EV STOP" >\&2; &|' -e 's|^bash tests/screens/shoot.sh.*|echo "EV picture" >\&2; &|' ".github/tmp-mac/composing-$2.sh" > tests/screens/firsts.sh
n=0
while :; do
  n=$((n + 1)); rm -f shots/composing.png
  if bash tests/screens/firsts.sh shots > /tmp/round.txt 2>&1; then r=passed; else r=FAILED; fi
  sum="$(md5 -q shots/composing.png 2> /dev/null)"
  texts="$(grep -E '^ok: comp' /tmp/round.txt | awk '{ print $3 }' | tr '\n' ' ')"
  case "$sum $texts" in "58bf958ec57044c94ed21cffe0e1cc88 もどらない不具合を治して 戻らない不具合を治して ") odd=usual ;; *) odd=ODD ;; esac
  echo "FIRSTS $2 $n $r $odd $sum $(grep -E '^ok:|^the |^a |^no|^the' /tmp/round.txt | cut -c1-140 | tr '\n' ';')"
  [ "$odd" = usual ] || grep -E '^EV|IMKCF|^the|^not|^ok' /tmp/round.txt | cut -c1-190 | sed "s/^/LOG $n /"
  [ "$SECONDS" -lt "$1" ] || break
done
echo "FIRSTS end"
