#!/bin/bash
set -eu
which=$1 app=$2
out="$PWD/build/measure" results="$PWD/build/measure/results.tsv"
. scripts/measure/app.sh
mkdir -p "$out/config/upaa"; echo 'mascot = false' > "$out/config/upaa/config"
mem() { echo "MEM $1 $(footprint) $(vmmap --summary "$pid" 2>/dev/null | awk '/^owned unmapped/ { print $1, $2, $3, $NF } /^IOSurface/ { print $1, $2, $NF }' | tr '\n' ' ')"; }
export UPAA_VARIANT="$which"
launch 2> "$out/err"; wait_window; sleep 2; mem "$which-0"
for n in 1 2 3 4 5 6 7 8; do keys -e 'tell application "System Events" to keystroke "t" using command down' -e 'delay 0.6' -e 'tell application "System Events" to keystroke "w" using command down'; sleep 0.4; done
sleep 3; mem "$which-8"
type_line "sh $out/red.sh"
sleep 1
read -r x y w h < <(swift tests/screens/window-frames.swift "$pid" | head -n 1)
for n in 1 2 3; do
  keys -e 'tell application "System Events" to keystroke "t" using command down'; sleep 1
  type_line "sh $out/green.sh"; sleep 1
  screencapture -x -v -V 4 -R "$x,$y,$w,$h" "$out/$which-$n.mov" > /dev/null 2>&1 & rec=$!
  sleep 2
  keys -e 'tell application "System Events" to keystroke "w" using command down'
  wait "$rec" || true
  "$out/colors" "$out/$which-$n.mov" "$which-$n" || true
done
quit
