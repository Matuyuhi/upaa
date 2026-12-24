#!/bin/bash
# TEMPORARY: what a program gets of Return, Esc and an arrow while macOS's Japanese input does not answer.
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
# The name, how long it is stopped, then the keys before it is stopped, "stop", and the keys after.
frozen() {
  local name="$1" seconds="$2" key before=() after=() stopped= from began at; shift 2
  for key; do
    if [ "$key" = stop ]; then stopped=1; elif [ -z "$stopped" ]; then before+=("key code $key" 'delay 0.1'); else after+=("key code $key"); fi
  done
  press "${before[@]}"; sleep 1.5
  from="$(size)"; input_method STOP; began=$SECONDS
  press "${after[@]}"
  for at in 4 8 12 20 30 45; do
    [ "$at" -le "$seconds" ] || break
    while [ $((SECONDS - began)) -lt "$at" ]; do sleep 0.2; done
    echo "FROZEN $KIND $name, after $at s: $(since "$from")"
  done
  input_method CONT; sleep 3
  echo "FROZEN $KIND $name, going on: $(since "$from")"
  press 'key code 36'; sleep 1
  echo "FROZEN $KIND $name, a Return more: $(since "$from")"
  press 'key code 53' 'key code 53' 'key code 53'; sleep 1
}
frozen 'entered, then Return Esc Up' 45 40 0 36 stop 36 53 126
frozen 'entered, then a Return' 12 40 0 36 stop 36
frozen 'entered, English, then a b Return' 12 40 0 36 102 stop 0 11 36
press 'key code 104'; sleep 1
frozen 'left out with Esc, then Return' 12 40 0 53 53 stop 36
frozen 'left out with Delete, then Return' 12 0 51 stop 36
frozen 'composing, then Return Return' 12 40 0 stop 36 36
frozen 'composing, then Space Return' 12 40 0 stop 49 36
frozen 'composing, then a letter and Return' 12 40 0 stop 40 36
"$work/input" com.apple.keylayout.US > /dev/null
kill "$pid"
echo "FROZEN end"
