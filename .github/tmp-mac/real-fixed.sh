#!/bin/bash
# TEMPORARY: secure-keyboard-entry.sh as the unit job runs it, and then again and again for $1 seconds with a Japanese
# input that is started anew, with what macOS told upaa of the keys.
out=build/screenshots
bash tests/screens/prepare.sh "$out" unit > /dev/null 2>&1
bash tests/screens/close-without-asking.sh "$out" > /dev/null 2>&1 || echo "STEP close-without-asking failed"
bash tests/screens/upaa-command.sh "$out" > /dev/null 2>&1 || echo "STEP upaa-command failed"
n=0
while [ "$SECONDS" -lt "$1" ]; do
  n=$((n + 1)); rm -f "$out/word.txt"
  bash tests/screens/secure-keyboard-entry.sh "$out" > /tmp/round.txt 2>&1
  awk '/off from the menu/{p = 1} /on before upaa is killed/{exit} p' /tmp/round.txt > /tmp/part.txt
  composed="$(sed '/letters while su asks/q' /tmp/part.txt | grep -c 'marked か')"
  echo "REAL $n composed before su: $composed, $(grep -E 'typed after the password' /tmp/round.txt), wrong: $(grep -c '^wrong' /tmp/round.txt)"
  if [ "$composed" = 0 ] || grep -q '^wrong' /tmp/round.txt; then sed -n '/TSM Adj/,$p' /tmp/part.txt | cut -c1-130 | head -40 | sed "s/^/LOG $n /"; grep '^wrong' /tmp/round.txt; fi
  pkill -KILL JapaneseIM; sleep 1
done
echo "REAL end"
