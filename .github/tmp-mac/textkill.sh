#!/bin/bash
# TEMPORARY: what is left in TextEdit of a text that is composed while macOS's connection to the input method, or the input
# method, ends just before the first Space (#687). $1 seconds.
set -uo pipefail
. tests/screens/keys.sh
work="$(mktemp -d)"
swiftc -o "$work/input" tests/screens/input-source.swift
n=0
round() {
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  open -a TextEdit; reached pgrep -x TextEdit > /dev/null; pid="$(pgrep -x TextEdit)"; process="(first process whose unix id is $pid)"
  reached has_window 2> /dev/null; [ "$(events "exists text area 1 of scroll area 1 of window 1 of $process")" = true ] || { press 'keystroke "n" using command down'; sleep 1; }
  text() { events "get value of text area 1 of scroll area 1 of window 1 of $process" 2>&1 | tr '\n' '|'; }
  press 'key code 104' 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34'
  sleep 0.8; local typed spaces; typed="$(text)"
  [ "$1" = none ] || sudo pkill -KILL "$1" || sudo pkill -KILL -f "$1"
  events 'key code 49'; events 'key code 49'; sleep 1; spaces="$(text)"
  events 'key code 38 using {control down}'; sleep 0.5; events 'key code 36'; sleep 0.4; events 'key code 36'; sleep 0.5
  echo "TEXTEDIT $1 $n: typed [$typed] after two Spaces [$spaces] at the end [$(text)]"
  kill -KILL "$pid"; sleep 0.5
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
while [ "$SECONDS" -lt "$1" ]; do round none; round imklaunchagent; round JapaneseIM; done
"$work/input" com.apple.keylayout.US > /dev/null
echo "TEXTEDIT end"
