#!/bin/sh
set -eu
which=$1 app=$2 out=$3 results=$4 width=$5 height=$6
. scripts/measure/app.sh
mkdir -p "$out/config/upaa"
echo 'mascot = false' > "$out/config/upaa/config"
err="$out/err.txt"
: > "$err"
launch 2>> "$err"
wait_window
sleep 2
keys -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" \
  -e "set position of window 1 to {0, 0}" -e "set size of window 1 to {$width, $height}" -e 'end tell'
mark() { echo "MARK $1" >> "$err"; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\""; }
images() { vmmap "$pid" 2> /dev/null | grep -c CAMetalLayer || true; }
type_line 'ls -la /usr/bin'
sleep 15
record one_tab_mib "$(footprint)"
record one_tab_images "$(images)"
# Typing while Claude Code draws, uneven so that the keys meet its frames at any time.
type_line "perl $PWD/scripts/measure/claude.pl both 75; clear"
sleep 2
mark claude
osascript -e 'tell application "System Events"' -e 'repeat 200 times' -e 'keystroke "b"' -e 'delay 0.12 + (random number from 0 to 100) / 700' -e 'end repeat' -e 'end tell'
mark after
osascript -e 'tell application "System Events" to key code 32 using control down'
sleep 1
quit
awk -v w="$which" 'BEGIN { m = "start" } /^MARK/ { m = $2; next } /^(WAIT|DONE|SHOWN|LATE) / { print m, $1, $2, $3 }' "$err" > "/tmp/two-$which.txt"
python3 -I scripts/measure/tmp/stats.py "$which" "/tmp/two-$which.txt"
sed "s/^/RAW $which /" "/tmp/two-$which.txt" | grep "claude .* key\|claude WAIT"
