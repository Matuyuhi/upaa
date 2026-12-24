#!/bin/bash
# TEMPORARY: what a program gets from accents typed with two keys, and from other languages' input methods (#653).
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. tests/screens/keys.sh
size() { wc -c < "$work/bytes" | tr -d ' '; }
settled() { local was; while was="$(size)"; sleep 0.5; [ "$(size)" != "$was" ]; do :; done; }
# The name, then the keys; prints what they gave.
got() {
  local name="$1" from code keys=(); shift
  for code; do case $code in o*) keys+=("key code ${code#o} using {option down}");; *) keys+=("key code $code");; esac; keys+=('delay 0.15'); done
  from="$(size)"; echo "EV ## $name"; press "${keys[@]}"; settled
  echo "ACCENT $mode $name: $(tail -c "+$((from + 1))" "$work/bytes") = $(tail -c "+$((from + 1))" "$work/bytes" | od -An -tx1 | tr -s ' \n' ' ')"
  press 'key code 53' 'key code 53'; settled
}
# Selects it, and leaves upaa and comes back, as an input method only comes to a window then.
use() {
  "$work/input" "$1" | grep -q "^$1$" || echo "NOT USED $1"
  events 'set frontmost of process "Finder" to true'; sleep 0.7
  press 'delay 0.7'
}
input_method() { pkill "-$1" JapaneseIM; }
"$work/input" com.apple.keylayout.US > /dev/null
for mode in legacy kitty; do
  rm -f "$work/bytes"
  printf '%s\n' '[ "$1" != kitty ] || printf "\033[>1u"' 'stty raw -echo' "exec cat > '$work/bytes'" > "$work/program"
  start -ApplePersistenceIgnoreState YES
  type_line "sh $work/program $mode"
  reached test -e "$work/bytes"; sleep 1
  for pair in "14 14" "14 0" "32 32" "45 45" "34 14" "14 49" "14 40" "14 36" "14 51"; do got "US option-${pair% *} then ${pair#* }" "o${pair% *}" "${pair#* }"; done
  got 'US option-14 twice' o14 o14
  use com.apple.keylayout.USInternational-PC
  got "International ' then e" 39 14
  got "International ' then space" 39 49
  got "International ' twice" 39 39
  got "International ' then s" 39 1
  use com.apple.keylayout.French
  for next in 14 49 40; do got "French ^ then $next" 33 "$next"; done
  use com.apple.inputmethod.Korean.2SetKorean
  got 'Korean gks space' 5 40 1 49
  got 'Korean gks return' 5 40 1 36
  got 'Korean zzzz return' 6 6 6 6 36
  got 'Korean zzzz space' 6 6 6 6 49
  got 'Korean gks 1' 5 40 1 18
  got 'Korean gks .' 5 40 1 47
  use com.apple.inputmethod.SCIM.ITABC
  got 'Pinyin ni space' 45 34 49
  got 'Pinyin a return' 0 36
  got 'Pinyin ni ,' 45 34 43
  got 'Pinyin ni 2' 45 34 19
  use com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
  got 'Japanese a 1 return' 0 18 36
  got 'Japanese iti space space 1' 34 17 34 49 49 18 36
  got 'Japanese a .' 0 47 36
  # The keys after the first two get no answer for the first 7 seconds.
  for rest in "40 0" "18 0" "49 0"; do
    press 'key code 40' 'key code 0'; sleep 1
    from="$(size)"; echo "EV ## stopped, then $rest"
    input_method STOP; { sleep 7; input_method CONT; } &
    press "key code ${rest% *}"; press "key code ${rest#* }"; wait $!; sleep 1.5
    press 'key code 36'; sleep 1.5
    echo "ACCENT $mode Japanese ka, stopped, then $rest: $(tail -c "+$((from + 1))" "$work/bytes") = $(tail -c "+$((from + 1))" "$work/bytes" | od -An -tx1 | tr -s ' \n' ' ')"
    press 'key code 53' 'key code 53' 'key code 53'; sleep 0.5
  done
  use com.apple.keylayout.US
  kill "$pid"; sleep 1
done
echo "ACCENT end"
