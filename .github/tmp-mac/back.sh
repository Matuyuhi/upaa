#!/bin/bash
# TEMPORARY: Japanese input, か being composed, a question that hides the typing, another app, upaa again, the end of the
# question, over and over (#723). $1 seconds long. Says when Japanese input does not come back, with what upaa noted.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "BACK stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -O -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
typing() { case "$("$work/input")" in *Kotoeri*) echo Japanese ;; *) echo letters ;; esac; }
is() { [ "$(typing)" = "$1" ]; }
# As in the failed test, but not for as long.
within() { local end=$((SECONDS + 5)); while ! is "$1"; do [ "$SECONDS" -lt "$end" ] || return 1; sleep 0.1; done; }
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
wrong() {
  bad=$((bad + 1))
  echo "BACK WRONG launch $launch round $i ($kind): $1, at $(uptime_now)"
  awk -v from="$began" '$1 == "EV" && $2 >= from' "$work/log" | tail -60 | sed 's/^/  /'
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
"$work/input" com.apple.keylayout.US > /dev/null
launch=0
while [ "$SECONDS" -lt "$1" ]; do
  launch=$((launch + 1)); rm -f "$work"/go-* "$work"/heard-*
  start -ApplePersistenceIgnoreState YES 2> "$work/log"
  type_line "sh $work/ask"; sleep 0.5
  for i in $(seq 8); do
    [ "$SECONDS" -lt "$1" ] || break
    all=$((all + 1)); began="$(uptime_now)"; kind=plain
    # Every other round the input method starts anew, as on its first use.
    [ $((i % 2)) = 0 ] || { kind=anew; pkill -KILL JapaneseIM; sleep 0.3; }
    press 'key code 102' > /dev/null; within letters || wrong 'no letters at first'
    events 'key code 104' > /dev/null; within Japanese || { wrong 'no Japanese at first'; }
    events 'key code 40' > /dev/null; events 'key code 0' > /dev/null
    touch "$work/go-$i"
    within letters || wrong 'no letters while it asks'
    events 'set frontmost of process "Finder" to true' > /dev/null
    if within Japanese; then
      events "set frontmost of $process to true" > /dev/null
      within letters || wrong 'no letters back in upaa'
      events 'key code 36' > /dev/null
      within Japanese || wrong 'no Japanese after the question'
    else
      wrong 'no Japanese in the other app'
      events "set frontmost of $process to true" > /dev/null; sleep 0.3; press 'key code 36' > /dev/null; sleep 0.5
    fi
    reached test -e "$work/heard-$i" || { echo "BACK the question did not end"; break; }
  done
  if [ "$launch" = 1 ]; then echo "BACK the first launch's notes:"; grep '^EV' "$work/log" | head -90 | sed 's/^/  /'; fi
  kill "$pid"; wait "$pid" 2> /dev/null
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "BACK end: $all rounds, $bad wrong"
