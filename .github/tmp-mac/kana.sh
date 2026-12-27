#!/bin/bash
# TEMPORARY: whether the switch to Japanese input with the key 104 lasts, in upaa or TextEdit (#723). $1 is the app, $2 how
# many seconds. Every fourth time the input method starts anew, and か is typed right after the switch, as in the test.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "KANA stopped: $1"; exit 1; }
mkdir "$work/upaa"; echo 'mascot = false' > "$work/upaa/config"
swiftc -O -o "$work/input" tests/screens/input-source.swift
swiftc -O -o "$work/watch" .github/tmp-mac/watch.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
"$work/input" com.apple.keylayout.US > /dev/null
if [ "$1" = upaa ]; then
  start -ApplePersistenceIgnoreState YES 2> "$work/log"; type_line 'cat > /dev/null'
else
  : > "$work/note.txt"; open -a TextEdit "$work/note.txt"; sleep 3
  pid="$(pgrep -x TextEdit)"; process='process "TextEdit"'
fi
"$work/watch" > "$work/sources" & watcher=$!
n=0 bad=0; end=$((SECONDS + $2))
while [ "$SECONDS" -lt "$end" ]; do
  n=$((n + 1)); kind=plain
  [ $((n % 4)) != 0 ] || { kind=anew; pkill -KILL JapaneseIM; sleep 0.3; }
  press 'key code 102' > /dev/null; sleep 0.4
  before="$(wc -l < "$work/sources")"
  osascript -e 'tell application "System Events"' -e 'key code 104' -e 'key code 40' -e 'key code 0' -e 'end tell' > /dev/null
  sleep 1
  got="$(tail -n +$((before + 1)) "$work/sources")"
  if [ "$(echo "$got" | wc -l)" != 1 ] || [[ "$got" != *Japanese* ]]; then
    bad=$((bad + 1)); echo "KANA $1 ODD $n $kind: $(echo "$got" | tr '\n' ';')"
  fi
  events 'key code 53' > /dev/null; events 'key code 53' > /dev/null
done
kill "$watcher"; "$work/input" com.apple.keylayout.US > /dev/null
[ "$1" = upaa ] && kill "$pid"
echo "KANA $1 end: $n switches, $bad odd; $(grep -c . "$work/sources") changes seen"
