#!/bin/bash
# TEMPORARY: the steps of the screens job up to composing.sh with the key, $1 times.
for n in $(seq "$1"); do
  bash tests/screens/prepare.sh build/screenshots screens > /dev/null 2>&1
  for step in launch-screenshots open-folder settings licenses whole-text reopen-tabs ask-about-a-line tabs-by-project typed-text; do
    bash "tests/screens/$step.sh" build/screenshots > "/tmp/$step.txt" 2>&1 || { echo "STEP $step failed"; tail -3 "/tmp/$step.txt"; }
  done
  if bash .github/tmp-mac/with-key.sh shots > /tmp/round.txt 2>&1; then echo "SEQUENCE $n passed"; else echo "SEQUENCE $n FAILED"; fi
  grep -E '^EV|^ok:|not so|STOPPED|FILE' /tmp/round.txt | awk '/EV .* marked/{m = 1} m' | head -200 | sed "s/^/LOG $n /"
done
echo "SEQUENCE end"
