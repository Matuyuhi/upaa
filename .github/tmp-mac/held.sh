#!/bin/bash
# TEMPORARY: what a program gets from keys held down, in both keyboard protocols (#653).
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/hold" .github/tmp-mac/hold.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
"$work/input" com.apple.keylayout.US
hold() {
  local from code
  for code in 38 14 49 36 51 125; do
    from="$(wc -c < "$work/bytes" | tr -d ' ')"
    "$work/hold" "$code"; sleep 0.6
    echo "HELD $1 $mode $2 $code: $(tail -c "+$((from + 1))" "$work/bytes" | od -An -tx1 | tr -s ' \n' ' ')"
    press 'key code 53'; sleep 0.4
  done
}
for mode in legacy kitty all; do
  rm -f "$work/bytes"
  printf '%s\n' '[ "$1" != kitty ] || printf "\033[>1u"' '[ "$1" != all ] || printf "\033[>11u"' 'stty raw -echo' "exec cat > '$work/bytes'" > "$work/program"
  start -ApplePersistenceIgnoreState YES
  type_line "sh $work/program $mode"
  reached test -e "$work/bytes"; sleep 1
  press 'key code 53'; sleep 0.5
  hold "$1" US
  press 'key code 104'; reached in_japanese; sleep 1
  hold "$1" Japanese
  press 'key code 53' 'key code 53'; "$work/input" com.apple.keylayout.US > /dev/null
  kill "$pid"; sleep 1
done
