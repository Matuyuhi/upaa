#!/bin/bash
# TEMPORARY: か, two Spaces and Control-J typed while the Japanese input is only being started, as on a Mac where nothing used
# it before (#676): what the program gets, and what macOS told upaa. $1 seconds long.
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
round() {
  local how="$1" key="$2" log="$work/log" code
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
  start -ApplePersistenceIgnoreState YES 2> "$log"
  type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.5
  [ "$key" = J ] && code='key code 38 using {control down}' || code='delay 0'
  if [ "$how" = killed ]; then pkill -KILL JapaneseIM; fi
  press 'key code 104' 'key code 40' 'key code 0' 'key code 49' 'key code 49' "$code"
  echo "EARLY $how $key $n windows above: $("$work/frames" "$pid" above | tr '\n' '|')"
  sleep 4
  echo "EARLY $how $key $n: $(od -An -tx1 "$work/bytes-$n" | tr -s ' \n' ' ')"
  events 'key code 36'; sleep 1; events 'key code 36'; sleep 0.7
  echo "EARLY $how $key $n, then Return twice: $(od -An -tx1 "$work/bytes-$n" | tr -s ' \n' ' ') windows above: $("$work/frames" "$pid" above | tr '\n' '|')"
  grep -E '^EV|IMKCF' "$log" | cut -c1-110 | tail -22 | awk '/key 40/{p = 1} /IMKCF/ || p' | sed "s/^/LOG $n /"
  kill "$pid"; wait "$pid" 2> /dev/null
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
round plain J
while [ "$SECONDS" -lt "$1" ]; do round killed J; round plain J; round killed none; done
"$work/input" com.apple.keylayout.US > /dev/null
echo "EARLY end"
