#!/bin/sh
# The memory of a window that fills a Retina screen: retina.sh <old|new> <app> <out> <results> <width> <height>. The main
# screen is already one of that size in points (VirtualDisplay.m). A pane's memory follows its pixels, so the small
# window on the CI Mac's own screen does not show it (#371). The mascot is off, so that the pane comes to rest.
set -eu
which=$1 app=$2 out=$3 results=$4 width=$5 height=$6
. "$(dirname "$0")/app.sh"

# Until the pane has rested and let go of what it does not need.
rest_s=15
# Until the new window can be moved: it is on the screen a moment before System Events can.
settle_s=2

mkdir -p "$out/config/upaa"
echo 'mascot = false' > "$out/config/upaa/config"
launch
wait_window
sleep "$settle_s"
keys -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" \
  -e "set position of window 1 to {0, 0}" -e "set size of window 1 to {$width, $height}" -e 'end tell'
type_line ls
sleep "$rest_s"
record retina_footprint_mib "$(footprint)"
command_key t; command_key t; command_key t
sleep "$rest_s"
record retina_four_tabs_footprint_mib "$(footprint)"
quit
rm "$out/config/upaa/config"
