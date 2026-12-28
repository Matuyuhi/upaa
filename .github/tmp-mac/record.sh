#!/bin/bash
# TEMPORARY: what macOS's log and the process list say of the Japanese input when the text reaches the program, and when the
# input method or its launcher was stopped for good while it composed, which loses the text as in #687.
set -uo pipefail
UPAA_VERSION=v1.25.0 UPAA_APP_DIR="$PWD/build" UPAA_BIN_DIR="$PWD/build/bin" sh install.sh | tail -1
mkdir -p build/screenshots logs
# composing.sh up to its first text, with a program ended once the candidates are there.
awk '{ print } /^compose$/ && !n { n = 1; print "[ -z \"${KILLS:-}\" ] || sudo pkill -KILL -x \"$KILLS\"" }
  /^echo "ok: composed \$\(cat "\$work\/entered"\)"/ { print "exit 0" }' tests/screens/composing.sh > tests/screens/composing-cut.sh
grep -n 'KILLS\|^exit 0' tests/screens/composing-cut.sh
who() { ps -axo pid=,lstart=,comm= | grep -E 'JapaneseIM|imklaunchagent|TextInputMenuAgent' | awk '{ print $1, $5, $7 }' | sed 's#[^ ]*/##' | tr '\n' ';'; }
n=0
for kills in '' JapaneseIM imklaunchagent ''; do
  n=$((n + 1)); from="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "REC == $n kills [$kills] before: $(who)"
  KILLS="$kills" bash tests/screens/composing-cut.sh build/screenshots > "logs/$n.out" 2>&1; echo "REC exit $?"
  grep -v 'take\|Apple' "logs/$n.out" | tail -4 | sed 's/^/REC out /'
  echo "REC after: $(who)"
  /usr/bin/time -p sudo log show --start "$from" --style compact --info --predicate 'process IN {"JapaneseIM", "imklaunchagent", "upaa", "TextInputMenuAgent"} OR (process == "launchd" AND (eventMessage CONTAINS "JapaneseIM" OR eventMessage CONTAINS "imklaunch" OR eventMessage CONTAINS "inputmethod"))' > "logs/$n.log" 2> "logs/$n.time"
  echo "REC lines $(wc -l < "logs/$n.log") $(grep real "logs/$n.time")"
  awk '{ p = $4; sub(/\[.*/, "", p); s = $5 ~ /^\[/ ? $5 : "-"; print $3, p, s }' "logs/$n.log" | sort | uniq -c | sort -rn | head -25 | sed 's/^/REC count /'
  grep -iE 'invalid|interrupt|exit|crash|terminat|lost|fail|timed? ?out|SIGKILL' "logs/$n.log" | cut -c12-260 | tail -40 | sed 's/^/REC line /'
done
ls -lt ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports 2> /dev/null | head -12 | sed 's/^/REC report /'
echo 'REC end'
