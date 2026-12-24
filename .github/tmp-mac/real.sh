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
  echo "REAL $n $(grep -E 'typed after the password' /tmp/round.txt)"
  grep -v 'AXS' /tmp/part.txt | cut -c1-130 | sed "s/^/LOG $n /"
  pkill -KILL JapaneseIM; sleep 1
done
echo "REAL end"
