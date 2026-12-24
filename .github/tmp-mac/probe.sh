#!/bin/bash
# TEMPORARY: for which keys macOS says nothing (neither a text nor a command), with a plain layout and with Japanese input,
# and what it says later when the input method answers late.
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
ime() { pgrep -f '/Input Methods/.*(Japanese|Kotoeri)'; }
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
say() { sleep 0.5; echo "EV ==== $*"; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
"$work/input" com.apple.keylayout.US
start -ApplePersistenceIgnoreState YES
type_line 'stty raw -echo; cat > /dev/null'
sleep 1
special=(36 76 48 53 51 117 114 115 119 116 121 123 124 125 126 122 120 99 118 96 97 98 100 101 109 71 105)
letters=($(seq 0 47) 50)
enumerate() {
  local how="$1" keys=() code
  for code in "${special[@]}"; do keys+=("key code $code"); done
  say "$how special"; press "${keys[@]}"
  keys=(); for code in 36 51 117 114 116 121 122 120 48 53; do keys+=("key code $code using {shift down}"); done
  say "$how shift special"; press "${keys[@]}"
  keys=(); for code in 36 51 117 123 124 53; do keys+=("key code $code using {option down}"); done
  say "$how option special"; press "${keys[@]}"
  keys=(); for code in 36 51 117 53; do keys+=("key code $code using {control down}"); done
  say "$how control special"; press "${keys[@]}"
  keys=(); for code in "${letters[@]}"; do keys+=("key code $code using {control down}"); done
  say "$how control letters"; press "${keys[@]}"
  keys=(); for code in "${letters[@]}"; do keys+=("key code $code using {control down, shift down}"); done
  say "$how control shift letters"; press "${keys[@]}"
  keys=(); for code in "${letters[@]}"; do keys+=("key code $code using {control down, option down}"); done
  say "$how control option letters"; press "${keys[@]}"
}
enumerate US
press 'key code 104'; reached in_japanese
sleep 2
enumerate Kotoeri
say 'Kotoeri done'; press 'key code 53'; sleep 1
four=('key code 126' 'key code 126' 'key code 36' 'key code 51')
for wait in 0 0.1 0.3 0.6; do
  say "killed, then keys after $wait"; kill -9 $(ime); sleep "$wait"; press "${four[@]}"; sleep 4
done
for seconds in 0.5 1 2; do
  say "stopped for $seconds, then keys"; ids="$(ime)"; kill -STOP $ids; { sleep "$seconds"; kill -CONT $ids; echo "EV - going on"; } &
  press "${four[@]}"; sleep 5
  say "stopped for $seconds, then letters and two Returns"; ids="$(ime)"; kill -STOP $ids; { sleep "$seconds"; kill -CONT $ids; echo "EV - going on"; } &
  press 'key code 46' 'key code 31' 'key code 36' 'key code 36'; sleep 5; press 'key code 53' 'key code 53'
done
kill "$pid"; sleep 1
for round in 1 2 3 4 5 6 7 8; do
  for how in stopped killed plain; do
    "$work/input" com.apple.keylayout.US > /dev/null
    say "new app, $how $round"
    ids="$(ime)"
    [ "$how" != stopped ] || { kill -STOP $ids; { sleep 4; kill -CONT $ids; echo "EV - going on"; } & }
    [ "$how" != killed ] || kill -9 $ids
    start -ApplePersistenceIgnoreState YES
    press 'key code 104' 'key code 126' 'key code 126' 'key code 46' 'key code 31' 'key code 36' 'key code 36' 'key code 51' 'key code 126'
    sleep 5
    kill "$pid"; sleep 1
  done
done
"$work/input" com.apple.keylayout.US
