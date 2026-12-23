#!/bin/bash
# The app menu with Licenses in it, and the Licenses window it opens. Clicking the menu needs the runner to allow
# it, so a missing picture does not fail here.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
sleep 1
menu="menu bar item 2 of menu bar 1 of (first process whose unix id is $pid)"
osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
  -e "tell application \"System Events\" to set position of window 1 of (first process whose unix id is $pid) to {$WINDOW_PLACE}" ||
  echo "could not bring upaa to the front and place its window"
# A click that opens a menu returns only once the menu closes, so it runs in the background while the menu is
# photographed, and Escape closes the menu.
osascript -e "tell application \"System Events\" to click $menu" &
opener=$!
sleep 2
# The top left of the screen, where the app menu opens.
screencapture -x -R 0,0,520,360 "$dir/licenses-menu.png" || true
osascript -e 'tell application "System Events" to key code 53' || echo "could not press Escape"
wait "$opener" || echo "could not open the app menu"
osascript -e "tell application \"System Events\" to click menu item \"Licenses\" of menu 1 of $menu" || echo "could not click Licenses"
sleep 2
id="$(swift tests/screens/window.swift "$pid")"
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/licenses.png"
kill "$pid"
wait "$pid" || true
