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
mark rest
for _ in $(seq 20); do key b; sleep 0.25; done
osascript -e 'tell application "System Events" to key code 32 using control down'
sleep 1
mark claude
type_line "perl scripts/measure/claude.pl both 14; clear"
sleep 2
before=$(cpu)
for _ in $(seq 20); do key b; sleep 0.25; done
record claude_keys_cpu_s "$(calc 2 "$(cpu) - $before")"
sleep 8
osascript -e 'tell application "System Events" to key code 32 using control down'
mark flood
type_line "perl $out/flood.pl; clear"
sleep 1.5
for _ in $(seq 20); do key b; sleep 0.25; done
sleep 7
osascript -e 'tell application "System Events" to key code 32 using control down'
mark bulk
for _ in 1 2 3; do timed cat_15mb "cat $PWD/build/bench.txt"; done
timed yes_2m "sh -c 'yes | head -n 2000000'"
mark tabs
for _ in 1 2 3; do command_key t; type_line 'ls -la /usr/bin'; sleep 0.5; done
for _ in 1 2 3 4 5; do for t in 1 2 3 4; do osascript -e "tell application \"System Events\" to keystroke \"$t\" using command down"; sleep 0.4; done; done
sleep 15
record four_tabs_mib "$(footprint)"
record four_tabs_images "$(images)"
quit
awk -v w="$which" '/^MARK/ { m = $2; next } /^(WAIT|DONE|SHOWN|LATE) / { print m, $1, $2, $3 > ("/tmp/two-" w ".txt") }' "$err"
python3 -I scripts/measure/tmp/stats.py "$which" "/tmp/two-$which.txt"
