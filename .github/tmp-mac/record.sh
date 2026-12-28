#!/bin/bash
# TEMPORARY: what macOS's log and the process list say of the Japanese input when the text reaches the program, and when the
# input method or its launcher was stopped for good while it composed, which loses the text as in #687.
set -uo pipefail
UPAA_VERSION=v1.25.0 UPAA_APP_DIR="$PWD/build" UPAA_BIN_DIR="$PWD/build/bin" sh install.sh | tail -1
mkdir -p build/screenshots logs
# composing.sh up to its first text, with a program ended once the candidates are there.
awk '{ print } /^compose$/ && !n { n = 1; print "[ -z \"${KILLS:-}\" ] || sudo pkill -KILL \"$KILLS\"" }
  /^echo "ok: composed \$\(cat "\$work\/entered"\)"/ { print "echo NORMAL; what_the_input_method_did; exit 0" }' tests/screens/composing.sh > tests/screens/composing-cut.sh
grep -n 'KILLS\|^exit 0' tests/screens/composing-cut.sh
who() { ps -axo pid=,lstart=,comm= | grep -E 'JapaneseIM|imklaunchagent|TextInputMenuAgent' | awk '{ print $1, $5, $7 }' | sed 's#[^ ]*/##' | tr '\n' ';'; }
n=0
for kills in '' JapaneseIM imklaunchagent ''; do
  n=$((n + 1)); from="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "REC == $n kills [$kills] before: $(who)"
  KILLS="$kills" bash tests/screens/composing-cut.sh build/screenshots > "logs/$n.out" 2>&1; echo "REC exit $?"
  grep -v 'take\|Apple' "logs/$n.out" | cut -c1-230 | sed 's/^/REC out /'
  echo "REC after: $(who)"
done
echo 'REC end'
