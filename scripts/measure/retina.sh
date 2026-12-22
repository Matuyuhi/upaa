#!/bin/sh
# The memory of a window that fills a Retina screen: retina.sh <old|new> <app> <out> <results>. The main screen is
# already one of that size (VirtualDisplay.m). A pane's memory follows its pixels, so the small window on the CI Mac's
# own screen does not show it (#371). The mascot is off, so that the pane comes to rest.
set -eu
which=$1 app=$2 out=$3 results=$4
. "$(dirname "$0")/app.sh"

# The window's size in points: more than the screen has, so that it takes all there is.
width=2560
height=1440
# Until the pane has rested and let go of what it does not need.
rest_s=15

mkdir -p "$out/config/upaa"
echo 'mascot = false' > "$out/config/upaa/config"
launch
wait_window
sleep 2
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
