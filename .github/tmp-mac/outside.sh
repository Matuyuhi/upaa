#!/bin/bash
# TEMPORARY: what enters composed text without a key, and what a program gets of a Return after it, while the input method does
# not answer.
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
compose() { press 'key code 40' 'key code 0'; sleep 0.7; }
window() { "$work/frames" "$pid" | head -1; }
by_source() { "$work/input" com.apple.keylayout.US > /dev/null; sleep 0.7; "$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null; reached in_japanese; }
by_click() { read -r x y w h <<< "$(window)"; "$work/mouse" $((x + w * 2 / 3)) $((y + h * 2 / 3)) 1; }
by_app() { osascript -e 'tell application "Finder" to activate'; sleep 1; events "set frontmost of $process to true"; }
for round in 1 2; do for way in source click app; do
  echo "WAY $KIND $way"; compose; from="$(size)"
  "by_$way"; sleep 1.2
  echo "WAY $KIND $way entered:$(since "$from")"
  from="$(size)"; input_method STOP; press 'key code 36'; sleep 4.5
  echo "WAY $KIND $way a Return without an answer:$(since "$from")"
  input_method CONT; sleep 2
  from="$(size)"; press 'key code 36'; sleep 1
  echo "WAY $KIND $way the next Return, with one:$(since "$from")"
  press 'key code 53' 'key code 53' 'key code 53'; sleep 1
done; done
"$work/input" com.apple.keylayout.US > /dev/null
kill "$pid"
echo "WAY end"
