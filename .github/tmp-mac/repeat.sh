#!/bin/bash
# TEMPORARY: composing.sh again and again for $1 seconds; says what it saw when it fails. $2 is what to add to it.
set -uo pipefail
kind="$2"
swiftc -o /tmp/on-screen .github/tmp-mac/on-screen.swift
python3 - "$kind" <<'P'
import sys
t = open("tests/screens/composing.sh", encoding="utf8").read()
def sub(old, new):
    global t
    assert t.count(old) == 1, old
    t = t.replace(old, new)
sub("stop() { echo \"$1\"; exit 1; }", '''stop() {
  echo "$1"
  echo "SEEN front: $(events 'name of first process whose frontmost is true') upaa=$pid front=$(events "frontmost of $process")"
  echo "SEEN source: $("$work/input")"
  ls -l "$work" | sed 's/^/SEEN /'
  od -c "$work/entered" 2>&1 | head -5 | sed 's/^/SEEN /'
  /tmp/on-screen | sed 's/^/SEEN /'
  ps -t "$(ps -axo ppid,tty | awk -v p="$pid" '$1 == p { print $2; exit }')" -o pid,stat,command | sed 's/^/SEEN /'
  upaa read 2>&1 | head -12 | sed 's/^/SEEN screen: /'
  screencapture -x "$pictures/failed.png"
  exit 1
}''')
if sys.argv[1] == "old":
    sub("reached over_window ||", "shown() { [ -n \"$(candidates)\" ]; }\nreached shown ||")
open("tests/screens/composing-tmp.sh", "w", encoding="utf8").write(t)
P
[ "$kind" != load ] || for _ in $(seq "$(sysctl -n hw.ncpu)"); do yes > /dev/null & done
bash tests/screens/prepare.sh /tmp/prepared
mkdir -p shots
passed=0 failed=0
while [ "$SECONDS" -lt "$1" ]; do
  n=$((passed + failed + 1))
  echo "##### $n"; rm -f shots/*
  [ "$kind" != after ] || bash tests/screens/typed-text.sh shots > /tmp/typed.txt 2>&1 || { tail -3 /tmp/typed.txt; echo "typed-text failed"; }
  if bash tests/screens/composing-tmp.sh shots; then passed=$((passed + 1)); echo "PASSED $n"
  else
    failed=$((failed + 1)); echo "FAILED $n"
    [ "$failed" -gt 4 ] || for f in shots/composing.png shots/failed.png; do [ ! -e "$f" ] || echo "PNG $n-$(basename "$f" .png) $(base64 -i "$f" | tr -d '\n')"; done
  fi
done
echo "TOTAL $kind passed=$passed failed=$failed"
