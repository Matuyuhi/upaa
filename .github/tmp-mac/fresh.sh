#!/bin/bash
# TEMPORARY: the first half of composing.sh once on a Mac where nothing used Japanese input, with the whole log when it is not
# as usual (#687).
usual=もどらない不具合を治して
sed -e 's|^echo "ok: composed $(cat "$work/entered")"|&; exit 0|' \
  -e 's|^# The clause in hiragana.*|echo "windows above: $("$work/frames" "$pid" above \| tr "\\n" "\|")" >\&2|' \
  -e 's|^press .key code 38 using.*|echo "EV before Control-J" >\&2; &|' \
  -e 's|^bash tests/screens/shoot.sh.*|echo "EV before the picture" >\&2; &; echo "EV after the picture" >\&2|' \
  -e 's|^IFS= read -r text|IFS= read -r -t 3 text|' tests/screens/composing.sh > tests/screens/first.sh
mkdir -p shots
if bash tests/screens/first.sh shots > /tmp/round.txt 2>&1; then r=passed; else r=FAILED; fi
text="$(sed -n 's/^ok: composed //p' /tmp/round.txt)"
[ "$text" = "$usual" ] || odd=odd
echo "FRESH $KIND $r ${odd:-usual} [$text] $(md5 -q shots/composing.png 2> /dev/null) $(grep -E '^the |^a |^not|^windows' /tmp/round.txt | cut -c1-110 | tr '\n' ';')"
grep -E '^EV|IMKCF|^windows' /tmp/round.txt | awk '/key 36 /{p = 1} p' | cut -c1-190 | sed 's/^/LOG /'
