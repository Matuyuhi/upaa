#!/bin/bash
# Temporary (#730): whether each command with a limit fails past it and leaves its record. Taken out before the review.
. "$(dirname "$0")/keys.sh"
keys="$PWD/tests/screens/keys.sh"
work="$(mktemp -d)"
trap 'sudo pkill -CONT -x WindowServer' EXIT
echo 'import Foundation; sleep(120)' > "$work/slow.swift"
# Runs the lines of a script, with a limit of 4 seconds, and says how it ended.
try() {
  local name="$1" from status=0; shift
  printf '%s\n' 'set -euo pipefail' ". '$keys'" 'answer_limit=4' "trap 'echo cleaned up' EXIT" "$@" 'echo "went on, wrong"' > "$work/one.sh"
  echo "== $name"
  from="$(date +%s)"
  bash "$work/one.sh" || status=$?
  echo "RESULT $name: $(($(date +%s) - from)) s, status $status, left: $(pgrep -lf 'slow.swift|delay 99|screencapture|input-source' | tr '\n' ';')"
}
swiftc -o "$work/frames" tests/screens/window-frames.swift
try 'all well' 'osascript -e "return 1"' 'swift tests/screens/window.swift 1' "screencapture -x $work/one.png" "ls $work/one.png" 'echo "RESULT quick ones: ok"; exit 0'
try 'osascript' 'osascript -e "delay 99"'
try 'swift' "id=\"\$(swift $work/slow.swift)\""
try 'screencapture in the background' "screencapture -x -v -V 60 $work/slow.mov &" 'wait $!'
# WindowServer itself, for 25 seconds at most, before macOS would end it.
for command in "screencapture -x $work/two.png" 'id="$(swift tests/screens/window.swift 1)"' "limited frames $work/frames 1"; do
  (sleep 2; sudo pkill -STOP -x WindowServer; sleep 25; sudo pkill -CONT -x WindowServer) &
  sleep 3
  try "WindowServer stopped: $command" "$command"
  wait $!
  sleep 5
done
from="$(date +%s)"; /usr/sbin/screencapture -x "$work/three.png"; echo "RESULT afterwards: a picture in $(($(date +%s) - from)) s, $(pgrep -lx WindowServer)"
