#!/bin/bash
# TEMPORARY: finds the click that enters a candidate of macOS's Japanese input, then what a program gets of a Return after
# it, while the input method does not answer.
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/mouse" .github/tmp-mac/mouse.swift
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
# The list is the leftmost of the windows over upaa's; the other one tells of the chosen candidate.
list() { "$work/frames" "$pid" above | sort -n | head -1; }
shown() { [ -n "$(list)" ]; }
open_list() { press 'key code 40' 'key code 0' 'key code 49' 'key code 49'; reached shown; sleep 1; read -r x y w h <<< "$(list)"; }
way=""
for try in "1 40" "2 40" "1 60"; do
  read -r clicks at <<< "$try"
  open_list; from="$(size)"
  echo "FOUND $KIND list $x $y $w $h"
  "$work/mouse" $((x + w / 2)) $((y + h * at / 100)) "$clicks"; sleep 1.5
  got="$(since "$from")"
  echo "FOUND $KIND $clicks click(s) at $at%:$got, list now: $(list)"
  if [ "$KIND" = main ]; then
    screencapture -x -R"$((x - 60)),$((y - 60)),560,260" "$work/shot.png"
    sips -s format jpeg -s formatOptions 45 --resampleWidth 560 "$work/shot.png" --out "$work/shot.jpg" > /dev/null
    echo "SHOT-$clicks-$at $(base64 < "$work/shot.jpg" | tr -d '\n')"
  fi
  press 'key code 53' 'key code 53' 'key code 53'; sleep 1
  if [ -n "${got// /}" ]; then way="$try"; break; fi
done
echo "FOUND $KIND way: ${way:-none}"
[ -n "$way" ] && for round in 1 2 3; do
  read -r clicks at <<< "$way"
  open_list; from="$(size)"
  "$work/mouse" $((x + w / 2)) $((y + h * at / 100)) "$clicks"; sleep 1.5
  echo "CLICKED $KIND $round entered:$(since "$from"), list now: $(list)"
  from="$(size)"; input_method STOP; press 'key code 36'; sleep 4.5
  echo "CLICKED $KIND $round a Return without an answer:$(since "$from")"
  input_method CONT; sleep 2
  from="$(size)"; press 'key code 36'; sleep 1
  echo "CLICKED $KIND $round the next Return, with one:$(since "$from")"
  press 'key code 53' 'key code 53' 'key code 53'; sleep 1
done
"$work/input" com.apple.keylayout.US > /dev/null
kill "$pid"
echo "CLICKED end"
