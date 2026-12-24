#!/bin/bash
# TEMPORARY: what a program in raw mode gets for each key, with a plain layout and with Japanese input (#653).
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
size() { wc -c < "$work/bytes" | tr -d ' '; }
settled() { local was; while was="$(size)"; sleep 0.25; [ "$(size)" != "$was" ]; do :; done; }
# The name, then the keys; prints the bytes they gave.
got() {
  local name="$1" from; shift
  from="$(size)"; press "$@"; settled
  echo "BYTES $mode $name: $(tail -c "+$((from + 1))" "$work/bytes" | od -An -tx1 | tr -s ' \n' ' ')"
}
plain=(36 76 48 53 51 117 115 119 116 121 123 124 125 126 122 120 96 97 0 49)
shifted=(36 48 53 51 123 0)
control=(8 2 38 40 4 46 12 13 0 6 33 42 30 32 36 51)
option=(11 3 2 36 51 123 124)
all() {
  local code
  for code in "${plain[@]}"; do got "$1 $code" "${@:2}" "key code $code"; "$after"; done
  for code in "${shifted[@]}"; do got "$1 shift-$code" "${@:2}" "key code $code using {shift down}"; "$after"; done
  for code in "${control[@]}"; do got "$1 control-$code" "${@:2}" "key code $code using {control down}"; "$after"; done
  for code in "${option[@]}"; do got "$1 option-$code" "${@:2}" "key code $code using {option down}"; "$after"; done
}
nothing() { :; }
# Ends what is composed.
escape() { press 'key code 53' 'key code 53' 'key code 53' 'key code 53'; settled; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
"$work/input" com.apple.keylayout.US
for mode in legacy kitty; do
  rm -f "$work/bytes" "$work/ready"
  printf '%s\n' '[ "$1" != kitty ] || printf "\033[>1u"' 'stty raw -echo' "touch '$work/ready'" "exec cat > '$work/bytes'" > "$work/program"
  start -ApplePersistenceIgnoreState YES
  type_line "sh $work/program $mode"
  reached test -e "$work/bytes"; sleep 1
  after=nothing
  all US
  press 'key code 104'; reached in_japanese; sleep 2
  all Japanese
  after=escape
  all composing 'key code 40' 'key code 0'
  after=nothing
  got 'composing 102' 'key code 40' 'key code 0' 'key code 102'
  got 'after 102' 'key code 0'
  got 'composing 104' 'key code 104' 'key code 40' 'key code 0' 'key code 104' 'key code 36'
  press 'key code 102'; sleep 1
  "$work/input" com.apple.keylayout.US > /dev/null
  kill "$pid"; sleep 1
done
echo "BYTES end"
