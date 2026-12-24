#!/bin/bash
# TEMPORARY: composing.sh again and again for $1 seconds, first on a fresh Mac, then also with the input method started anew
# just before the key for Japanese. old: with the bubble taken for the candidates, as in #674.
mkdir -p shots
cp tests/screens/composing.sh tests/screens/composing-now.sh
[ "${2:-}" != old ] || sed -i '' "s/ | awk '\$4 > 100'//" tests/screens/composing-now.sh
sed "s/^press 'key code 104'/pkill -KILL JapaneseIM; press 'key code 104'/" tests/screens/composing-now.sh > tests/screens/composing-killed.sh
grep -c 'pkill -KILL' tests/screens/composing-killed.sh; grep -n '^candidates' tests/screens/composing-now.sh
n=0
one() {
  n=$((n + 1)); rm -f shots/composing.png
  if bash "tests/screens/composing-$1.sh" shots > /tmp/round.txt 2>&1; then r=passed; else r=FAILED; fi
  echo "AGAIN ${2:-new} $1 $n $r $(md5 -q shots/composing.png 2> /dev/null) $(grep -E '^ok:|^the |^a |^not' /tmp/round.txt | cut -c1-90 | tr '\n' ';')"
}
one now "${2:-}"
while [ "$SECONDS" -lt "$1" ]; do one killed "${2:-}"; one now "${2:-}"; done
echo "AGAIN end"
