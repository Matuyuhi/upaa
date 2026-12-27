#!/bin/bash
# TEMPORARY: Japanese input, か being composed, a question that hides the typing, another app, upaa again, the end of the
# question, over and over, with the input method slow to start or stopped for a while at each of these (#723). $1 seconds long. Says when Japanese input does not come back, with what upaa noted.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "BACK stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -O -o "$work/input" tests/screens/input-source.swift
swiftc -O -o "$work/watch" .github/tmp-mac/watch.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
typing() { case "$("$work/input")" in *Kotoeri*) echo Japanese ;; *) echo letters ;; esac; }
is() { [ "$(typing)" = "$1" ]; }
# As in the failed test, but not for as long.
within() { local end=$((SECONDS + 9)); while ! is "$1"; do [ "$SECONDS" -lt "$end" ] || return 1; sleep 0.1; done; }
cat > "$work/ask" <<SH
i=0
while :; do
  i=\$((i + 1))
  until test -e "$work/go-\$i"; do sleep 0.05; done
  stty -echo; printf 'Password:'; IFS= read -r _; stty echo; echo
  touch "$work/heard-\$i"
done
SH
uptime_now() { python3 -c 'import time; print("%.3f" % time.clock_gettime(time.CLOCK_UPTIME_RAW))'; }
bad=0 n=0 all=0
cases=()
for long in 0.4 0.8 1.3 2 2.8 4; do for at in start key letter question finder back answer; do cases+=("$at $long"); done; done
# Stops the input method for a while, when this is the round's place for it.
freeze() {
  [ "$at" = "$1" ] || return 0
  { pkill -STOP JapaneseIM; sleep "$long"; pkill -CONT JapaneseIM; } &
}
in_finder() { [ "$(events 'frontmost of process "Finder"' 2> /dev/null)" = true ]; }
bring_back() { events "set frontmost of $process to true" > /dev/null; sleep 0.05; in_front; }
wrong() {
  bad=$((bad + 1))
  echo "BACK WRONG launch $launch round $i ($kind): $1, at $(uptime_now)"
  awk -v from="$began" '$1 == "EV" && $2 >= from' "$work/log" | tail -60 | sed 's/^/  /'
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
"$work/input" com.apple.keylayout.US > /dev/null
launch=0 rounds="${2:-6}"
"$work/watch" > "$work/sources" & watcher=$!
while [ "$SECONDS" -lt "$1" ]; do
  launch=$((launch + 1)); rm -f "$work"/go-* "$work"/heard-*
  "$work/input" com.apple.keylayout.US > /dev/null
  start -ApplePersistenceIgnoreState YES 2> "$work/log"
  type_line "sh $work/ask"
  for i in $(seq "$rounds"); do
    [ "$SECONDS" -lt "$1" ] || break
    case_number=$((all % ${#cases[@]})); all=$((all + 1)); read -r at long <<< "${cases[$case_number]}"
    kind="$at $long"; began="$(uptime_now)"
    if [ "$at" = start ]; then
      # A new input method that takes $long seconds more to start.
      pkill -KILL JapaneseIM
      { for _ in $(seq 400); do new="$(pgrep -x JapaneseIM)" && break; sleep 0.005; done; kill -STOP $new; sleep "$long"; kill -CONT $new; } 2> /dev/null &
    fi
    press 'key code 102' > /dev/null
    freeze key; events 'key code 104' > /dev/null; within Japanese || wrong 'no Japanese at first'
    freeze letter; events 'key code 40' > /dev/null; events 'key code 0' > /dev/null
    freeze question; touch "$work/go-$i"
    within letters || wrong 'no letters while it asks'
    freeze finder; events 'set frontmost of process "Finder" to true' > /dev/null
    within Japanese || wrong 'no Japanese in the other app'
    reached in_finder || echo 'BACK Finder is not in front'
    freeze back; reached bring_back || echo 'BACK upaa did not come to the front'
    within letters || wrong 'no letters back in upaa'
    freeze answer; events 'key code 36' > /dev/null
    within Japanese || wrong 'no Japanese after the question'
    wait "$(jobs -p | grep -vxE "$watcher|$pid" | tail -1)" 2> /dev/null
    echo "ROUND $launch $i $kind: $(awk -v from="$began" '$1 == "SRC" && $2 >= from { printf "%.2f %s, ", $2 - from, $3 }' "$work/sources")"
    reached test -e "$work/heard-$i" || { echo "BACK the question did not end"; tail -5 "$work/log"; break; }
  done
  # Of every launch, without the repeats: what was kept, put back, and how the source changed.
  awk -v launch="$launch" '$1 == "EV" { split($0, half, " \\| "); text = half[1]; sub(/^EV [0-9.]+ /, "", text); time = $2
      if (text ~ /^heard com.apple|^heard NSText/) text = "~"
      if (half[2] == last && text == "~") next
      last = half[2]; printf "NOTE %s %s %s | %s\n", launch, time, text, half[2] }' "$work/log" | sed 's/com.apple.inputmethod.Kotoeri.RomajiTyping.//; s/NSApplication//; s/Notification//'
  kill "$pid"; wait "$pid" 2> /dev/null
done
kill "$watcher"; "$work/input" com.apple.keylayout.US > /dev/null
echo "BACK end: $all rounds, $bad wrong"
