#!/bin/bash
# TEMPORARY: "modoranai", two Spaces, Control-J and Return, with the input method (ime) or upaa (app) stopped for a moment while it
# works on one of them (#687):
# what the program gets, and what macOS told upaa. $1 seconds long.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
n=0
step() { # step <name> <key>: stops $who $after seconds after the key is asked for, for $stall seconds
  if [ "$1" = "$where" ]; then
    { sleep "$after"; if [ "$who" = app ]; then kill -STOP "$pid"; else pkill -STOP JapaneseIM; fi
      sleep "$stall"; if [ "$who" = app ]; then kill -CONT "$pid"; else pkill -CONT JapaneseIM; fi; } &
    local waker=$!; events "$2"; [ "${3:-}" = go ] || wait "$waker"
  else events "$2"; fi
}
round() {
  where="$1" stall="$2" who="$3" after="$4"
  local log="$work/log"
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
  start -ApplePersistenceIgnoreState YES 2> "$log"
  type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.4
  press 'key code 104' 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34'
  sleep 0.8
  step space1 'key code 49' go; step space2 'key code 49' go; sleep 0.5; sleep "$stall"
  local above="$("$work/frames" "$pid" above | tr '\n' '|')"
  events 'key code 38 using {control down}'; sleep 1
  local before="$(od -An -c "$work/bytes-$n" | tr -s ' \n' ' ')"
  events 'key code 36'; sleep 0.3; events 'key code 36'; sleep 0.7
  local got="$(tr '\r\n' '^J' < "$work/bytes-$n")" odd=ODD
  [ "$got" = 'もどらない^' ] && ! grep -q '^EV.*insert " "' <(awk '/command insertNewline/ {p = 1} p' "$log") && odd=usual
  echo "STOPPED $who $where after $after for $stall, $n: $odd [$before] $got windows $above"
  [ $odd = usual ] || grep -E '^EV' "$log" | awk '/command insertNewline/ {p = 1} p' | cut -c1-190 | sed 's/Composition(mayCompose: \([a-z]*\).*/may=\1/' | sed "s/^/LOG $n /"
  kill "$pid"; wait "$pid" 2> /dev/null
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
while [ "$SECONDS" -lt "$1" ]; do
  for stall in 0.5 1.5 3.5; do for after in 0.05 0.1 0.15 0.2 0.25 0.3; do round "$2" "$stall" "$3" "$after"; done; done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "STALL end"
