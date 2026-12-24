#!/bin/bash
# TEMPORARY: the steps of the screens job up to composing.sh, $1 seconds long, with what macOS told the app when it fails.
n=0
while [ "$SECONDS" -lt "$1" ]; do
  n=$((n + 1)); echo "##### $n"
  bash tests/screens/prepare.sh build/screenshots screens > /dev/null 2>&1
  for step in launch-screenshots open-folder settings licenses whole-text reopen-tabs ask-about-a-line tabs-by-project typed-text; do
    bash "tests/screens/$step.sh" build/screenshots > "/tmp/$step.txt" 2>&1 || { echo "STEP $step failed"; tail -3 "/tmp/$step.txt"; }
  done
  if bash tests/screens/composing.sh build/screenshots > /tmp/composing.txt 2>&1; then echo "SEQUENCE $n passed"; else echo "SEQUENCE $n FAILED"; fi
  grep -nE 'EV|ok:|not so|did not|Space|composing.png' /tmp/composing.txt | sed "s/^/LOG $n /"
done
echo "SEQUENCE end"
