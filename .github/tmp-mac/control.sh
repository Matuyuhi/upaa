#!/bin/bash
# TEMPORARY: what a program gets of a Control key while macOS's Japanese input composes, after macOS took the composed text
# away because the input method did not answer a Space in time.
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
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
# $1 names the key, $2 presses it. slow: the Space gets no answer in time. stopped: neither does the key.
one() {
  local how="$1" name="$2" key="$3" from
  press 'key code 40' 'key code 0' 'key code 49'; sleep 1
  from="$(size)"; echo "EV ## $how $name"
  if [ "$how" != quick ]; then input_method STOP; press 'key code 49'; sleep 3.6; fi
  if [ "$how" = slow ]; then input_method CONT; sleep 0.5; fi
  press "$key"; [ "$how" = stopped ] && sleep 4 || sleep 1
  echo "CONTROL $KIND $how, $name:$(since "$from")"
  [ "$how" != stopped ] || { input_method CONT; sleep 1.5; }
  press 'key code 36'; sleep 1; press 'key code 36'; sleep 1
  echo "CONTROL $KIND $how, $name, then Return twice:$(since "$from")"
  press 'key code 53' 'key code 53' 'key code 53'; sleep 0.7
}
for how in quick slow stopped; do
  one "$how" Control-J 'key code 38 using {control down}'
  one "$how" Control-K 'key code 40 using {control down}'
  one "$how" Control-Q 'key code 12 using {control down}'
  one "$how" Control-C 'key code 8 using {control down}'
  one "$how" Return 'key code 36'
done
"$work/input" com.apple.keylayout.US > /dev/null
kill "$pid"
echo "CONTROL end"
