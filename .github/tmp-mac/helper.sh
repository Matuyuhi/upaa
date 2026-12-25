#!/bin/bash
# TEMPORARY: which processes work while Japanese is composed, and what macOS says when one of them is stopped at the second
# Space, beside the input method itself (#687). $1 seconds.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
n=0
processes() { ps -axo pid=,comm= | sort -k2 | awk '{ print $1, $2, $3 }' | sort; }
round() { # round <pid of the process to stop at the second Space, or 0> <its name>
  local log="$work/log" above
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
  start -ApplePersistenceIgnoreState YES 2> "$log"
  type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.4
  press 'key code 104' 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34'
  sleep 0.8; events 'key code 49'; sleep 0.3
  [ "$1" = 0 ] || { sudo kill -STOP "$1"; { sleep 2; sudo kill -CONT "$1"; } & }
  events 'key code 49'; sleep 2.6
  above="$("$work/frames" "$pid" above | tr '\n' ';')"
  events 'key code 38 using {control down}'; sleep 0.5; events 'key code 36'; sleep 0.4; events 'key code 36'; sleep 0.5
  echo "HELPER $n $2: [$(od -An -tx1 "$work/bytes-$n" | tr -s ' \n' ' ')] $(tr '\r\n' '^J' < "$work/bytes-$n") windows $above"
  grep -E '^EV' "$log" | cut -c1-170 | awk '/insertNewline/ {p = 1} p' | awk '/key 49 /{p = 1} p' | sed 's/Composition(mayCompose: \([a-z]*\).*/may=\1/' | sed "s/^/LOG $n /"
  kill "$pid"; wait "$pid" 2> /dev/null
}
processes > "$work/before"
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
round 0 none
processes > "$work/after"
comm -13 "$work/before" "$work/after" | sed 's/^/NEW /'
ps -axo pid=,comm= | grep -iE 'input|kana|japanese|imk|textinput|cursorui|predict|linguist|lexic|suggest|spell' | grep -v grep | sed 's/^/HAS /'
round 0 none
while read -r id name; do
  case "$name" in *JapaneseIM*|*/upaa*|*bash|*osascript|*swift*|*sleep|*/ps|*System\ Events*) continue ;; esac
  [ "$SECONDS" -lt "$1" ] || break
  kill -0 "$id" 2> /dev/null || sudo kill -0 "$id" 2> /dev/null || continue
  round "$id" "$name"
done < <({ comm -13 "$work/before" "$work/after"; ps -axo pid=,comm= | grep -iE 'kana|imk|textinput|cursorui|predict|linguist|lexic|suggest|spell|intelligence' | grep -v grep; } | awk '{ print $1, $2 }' | sort -u -k2)
"$work/input" com.apple.keylayout.US > /dev/null
echo "HELPER end"
