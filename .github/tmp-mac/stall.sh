#!/bin/bash
# TEMPORARY: "modoranai", two Spaces, Control-J and Return, with the input method stopped for a moment at one of them (#687):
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
step() { # step <name> <key>
  if [ "$1" = "$where" ]; then
    pkill -STOP JapaneseIM; { sleep "$stall"; pkill -CONT JapaneseIM; } &
    events "$2"; wait $!
  else events "$2"; fi
  sleep 0.15
}
round() {
  where="$1" stall="$2"
  local log="$work/log"
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
  start -ApplePersistenceIgnoreState YES 2> "$log"
  type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.4
  press 'key code 104' 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34'
  sleep 0.8
  step space1 'key code 49'; step space2 'key code 49'; sleep 0.3
  local above="$("$work/frames" "$pid" above | tr '\n' '|')"
  step J 'key code 38 using {control down}'; sleep 1
  local before="$(od -An -c "$work/bytes-$n" | tr -s ' \n' ' ')"
  step return 'key code 36'; sleep 0.3; events 'key code 36'; sleep 0.7
  echo "STALL $where $stall $n: before Return [$before] in all [$(od -An -tx1 "$work/bytes-$n" | tr -s ' \n' ' ')] $(tr '\r\n' '^J' < "$work/bytes-$n") windows $above"
  grep -E '^EV' "$log" | cut -c1-190 | awk '/key 49 /{p = 1} p' | sed 's/Composition(mayCompose: \([a-z]*\).*/may=\1/' | sed "s/^/LOG $n /"
  kill "$pid"; wait "$pid" 2> /dev/null
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
round none 0
while [ "$SECONDS" -lt "$1" ]; do
  for stall in 0.2 0.5 1 2; do for where in space1 space2 J return; do round "$where" "$stall"; done; done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "STALL end"
