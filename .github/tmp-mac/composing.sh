#!/bin/bash
# TEMPORARY: the whole of composing.sh with the new app, $1 times.
mkdir -p shots
for n in $(seq "$1"); do
  if bash tests/screens/composing.sh shots > /tmp/composing.txt 2>&1; then r=ok; else r=FAILED; fi
  echo "WHOLE $n $r $(md5 -q shots/composing.png) $(grep -E '^ok|^the |^a ' /tmp/composing.txt | tr '\n' ';')"
done
