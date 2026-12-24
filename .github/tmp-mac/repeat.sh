#!/bin/bash
# TEMPORARY: composing.sh with the input method slow, cold or gone, or after the steps before it. $1 is the kind: full (the
# steps of the screens job first), fault or old (1.17.2).
set -uo pipefail
kind="$1"
swiftc -o /tmp/on-screen .github/tmp-mac/on-screen.swift
python3 .github/tmp-mac/patch.py "$kind"
mkdir -p shots
if [ "$kind" = full ]; then
  bash tests/screens/prepare.sh build/screenshots
  for step in launch-screenshots open-folder settings licenses whole-text reopen-tabs two-upaas ask-about-a-line tabs-by-project typed-text; do
    if bash "tests/screens/$step.sh" build/screenshots > /tmp/step.txt 2>&1; then echo "STEP $step"
    else echo "STEP $step failed"; tail -5 /tmp/step.txt; fi
  done
  faults=(none cold cold cold cold cold cold cold cold cold cold cold cold cold cold)
else
  bash tests/screens/prepare.sh /tmp/prepared
  round=(none cold kill-keys kill-return stop-keys:1.5 stop-keys:4 stop-return:1.5 stop-return:4 stop-return:12)
  faults=("${round[@]}" "${round[@]}" "${round[@]}" "${round[@]}")
fi
pictures=0
n=0
for FAULT in "${faults[@]}"; do
  export FAULT
  n=$((n + 1))
  echo "##### $n $FAULT"; rm -f shots/*
  [ "$FAULT" != cold ] || pkill -9 -f '/Input Methods/.*(Japanese|Kotoeri)'
  if bash tests/screens/composing-tmp.sh shots; then echo "PASSED $n $FAULT"
  else
    echo "FAILED $n $FAULT"; pictures=$((pictures + 1))
    [ "$pictures" -gt 4 ] || for f in shots/composing.png shots/failed.png; do [ ! -e "$f" ] || echo "PNG $n-$(basename "$f" .png) $(base64 -i "$f" | tr -d '\n')"; done
  fi
  [ "$n" != 1 ] || ps -axo pid,command | grep -i "input method" | sed 's/^/PS /'
done
echo "##### end"
