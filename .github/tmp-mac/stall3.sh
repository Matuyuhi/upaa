#!/bin/bash
# TEMPORARY: "modoranai" and two Spaces, one of which macOS answers itself since the input method is stopped, which then goes
# on; then a key, and Return (#687):
# what the program gets, and what macOS told upaa. Waits up to 10 s for it, since a round of stall2.sh ended with nothing. $1 seconds long.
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
step() { # step <name> <key>
  if [ "$1" = "$where" ]; then
    pkill -STOP JapaneseIM; { sleep "$stall"; pkill -CONT JapaneseIM; } &
    events "$2"; wait $!
  else events "$2"; fi
  sleep 0.15
}
bytes() { od -An -tx1 "$work/bytes-$n" | tr -s ' \n' ' '; }
round() {
  where="$1" stall="$2"
  local name="$3" key="$4" log="$work/log" above slow fast
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
  start -ApplePersistenceIgnoreState YES 2> "$log"
  type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.4
  press 'key code 104' 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34'
  sleep 0.8
  step space1 'key code 49'; step space2 'key code 49'; sleep 0.7
  above="$("$work/frames" "$pid" above | tr '\n' ';')"; slow="$(bytes)"
  events "$key"; sleep 0.6; fast="$(bytes)"
  events 'key code 36'; sleep 0.4; slow="$slow|$fast|$(bytes)"; events 'key code 36'
  local from="$SECONDS" took
  while [ ! -s "$work/bytes-$n" ] && [ $((SECONDS - from)) -lt 10 ]; do sleep 0.1; done
  took=$((SECONDS - from)); sleep 0.5
  [ -s "$work/bytes-$n" ] || { events 'key code 36'; sleep 2; name="$name(LOST, third Return)"; }
  echo "SLOW $where $stall $name $n: after Space|$name|Return [$slow] after ${took}s in all [$(bytes)] $(tr '\r\n' '^J' < "$work/bytes-$n") windows $above"
  grep -E '^EV' "$log" | cut -c1-190 | awk '/marked m/{p = 1} p' | sed 's/Composition(mayCompose: \([a-z]*\).*/may=\1/' | sed "s/^/LOG $n /"
  kill "$pid"; wait "$pid" 2> /dev/null
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
while [ "$SECONDS" -lt "$1" ]; do
  for where in ${2:-space2 space1}; do
    round "$where" 3.5 none 'delay 0'
    round "$where" 3.5 ^J 'key code 38 using {control down}'
  done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "SLOW end"
