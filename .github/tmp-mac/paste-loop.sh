#!/bin/bash
# TEMPORARY: typed-text.sh without its pictures, again and again, by turns with Paste off when there is nothing to paste
# (#649, "gray") and without that ("plain"), after the steps of the screens job that come before it.
mkdir -p shots
use() { rm -rf build/upaa.app; cp -R "apps/$1" build/upaa.app; }
sed '/shoot\.sh/d' tests/screens/typed-text.sh > tests/screens/typed-text-tmp.sh
run() {
  local kind="$1" name="$2" script="$3"
  use "$kind"
  if bash "tests/screens/$script" shots > /tmp/step.txt 2>&1; then echo "PASTE $name $kind passed"; else echo "PASTE $name $kind FAILED"; tail -12 /tmp/step.txt; fi
  grep NOTE /tmp/step.txt
}
use "$FIRST"
bash tests/screens/prepare.sh build/screenshots
for step in launch-screenshots open-folder settings licenses whole-text reopen-tabs two-upaas ask-about-a-line tabs-by-project; do
  if bash "tests/screens/$step.sh" build/screenshots > /tmp/step.txt 2>&1; then echo "STEP $step"; else echo "STEP $step failed"; tail -3 /tmp/step.txt; fi
done
run "$FIRST" sequence typed-text.sh
SECONDS=0
while [ "$SECONDS" -lt 1500 ]; do
  run gray loop typed-text-tmp.sh
  run plain loop typed-text-tmp.sh
done
