#!/bin/bash
# TEMPORARY: how long keyDown takes for a letter ($1 = speed), and what macOS says of keys when the input method is not
# there yet (late).
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
say() { sleep 0.5; echo "EV ==== $*"; }
signal() { pkill "-$1" JapaneseIM; }
if [ "$1" = speed ]; then
  "$work/input" com.apple.keylayout.US
  start -ApplePersistenceIgnoreState YES
  say "$2"
  for _ in 1 2 3 4 5 6 7 8 9 10; do press 'keystroke "the quick brown fox jumps over the lazy dog the quick brown fox jumps over the lazy dog"' "key code 32 using {control down}"; done
  say end
  kill "$pid"
  exit
fi
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
seven=('key code 126' 'key code 36' 'key code 46' 'key code 31' 'key code 36' 'key code 36' 'key code 51')
for round in 1 2 3 4 5 6; do
  for seconds in 0 0.3 1 2; do
    "$work/input" com.apple.keylayout.US > /dev/null
    say "round $round, stopped before the app and $seconds more"
    signal STOP
    start -ApplePersistenceIgnoreState YES
    { sleep "$seconds"; signal CONT; echo "EV - going on"; } &
    press 'key code 104' "${seven[@]}"
    sleep 5; kill "$pid"; sleep 1
  done
  "$work/input" com.apple.keylayout.US > /dev/null
  say "round $round, killed just before"
  start -ApplePersistenceIgnoreState YES
  signal KILL
  press 'key code 104' "${seven[@]}"
  sleep 5; kill "$pid"; sleep 1
done
"$work/input" com.apple.keylayout.US
