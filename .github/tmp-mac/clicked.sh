#!/bin/bash
# TEMPORARY: what a program gets of a Return after a click on a candidate, while macOS's Japanese input does not answer.
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/pointer" tests/screens/pointer.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
input_method() { pkill "-$1" JapaneseIM; }
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
size() { wc -c < "$work/bytes" | tr -d ' '; }
since() { tail -c "+$(($1 + 1))" "$work/bytes" | od -An -tx1 | tr -s ' \n' ' '; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
"$work/input" com.apple.keylayout.US > /dev/null
printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes'" > "$work/program"
start -ApplePersistenceIgnoreState YES
type_line "sh $work/program"
reached test -e "$work/bytes"; sleep 1
press 'key code 104'; reached in_japanese; sleep 2
candidates() { "$work/frames" "$pid" above | head -1; }
shown() { [ -n "$(candidates)" ]; }
# Composes "ka", opens the candidates and clicks the one at the height $1 of the list, twice if $2 says so.
clicked() {
  local at="$1" x y w h from
  press 'key code 40' 'key code 0' 'key code 49' 'key code 49'; reached shown || { echo "CLICKED $KIND no candidates"; return; }
  sleep 1; read -r x y w h <<< "$(candidates)"; echo "CLICKED $KIND candidates $x $y $w $h"
  from="$(size)"
  for _ in $(seq "$2"); do "$work/pointer" $((x + w / 3)) $((y + h * at / 100)) click; done; sleep 1.5
  echo "CLICKED $KIND at $at%, $2 times: $(since "$from"), candidates now: $(candidates)"
  from="$(size)"; input_method STOP; press 'key code 36'; sleep 5
  echo "CLICKED $KIND at $at%, $2 times, a Return without an answer: $(since "$from")"
  input_method CONT; sleep 2
  press 'key code 36'; sleep 1
  echo "CLICKED $KIND at $at%, $2 times, a Return more: $(since "$from")"
  press 'key code 53' 'key code 53' 'key code 53'; sleep 1
}
for round in 1 2; do clicked 30 1; clicked 30 2; clicked 50 1; done
"$work/input" com.apple.keylayout.US > /dev/null
kill "$pid"
echo "CLICKED end"
