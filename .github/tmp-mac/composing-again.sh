#!/bin/bash
# TEMPORARY: composing.sh $1 times; with full, after the steps of the screens job that come before it.
mkdir -p shots
passed=0
for n in $(seq "$1"); do
  if [ "${2:-}" = full ]; then
    bash tests/screens/prepare.sh build/screenshots
    for step in launch-screenshots open-folder settings licenses whole-text reopen-tabs two-upaas ask-about-a-line tabs-by-project typed-text; do
      if bash "tests/screens/$step.sh" build/screenshots > /tmp/step.txt 2>&1; then echo "STEP $step"
      else echo "STEP $step failed"; tail -5 /tmp/step.txt; fi
    done
  fi
  echo "##### $n"
  if bash tests/screens/composing.sh shots; then echo "PASSED $n"; passed=$((passed + 1)); else echo "FAILED $n"; fi
done
echo "TOTAL $passed of $1"
