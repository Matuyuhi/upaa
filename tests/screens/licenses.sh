#!/bin/bash
# The app menu with Licenses in it, and the Licenses window it opens. Fails if the menu could not be clicked.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

dir="$1"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
process="(first process whose unix id is $pid)"
swift tests/screens/window.swift "$pid" wait > /dev/null
menu="menu bar item 2 of menu bar 1 of $process"
reached events "set position of window 1 of $process to {$WINDOW_PLACE}"
events "set frontmost of $process to true"
reached in_front
# A click that opens a menu returns only once the menu closes, so it runs in the background while the menu is
# photographed, and Escape closes the menu. System Events does not say when the menu is open.
events "click $menu" &
opener=$!
sleep 2
# The top left of the screen, where the app menu opens.
screencapture -x -R 0,0,520,360 "$dir/licenses-menu.png"
events 'key code 53'
wait "$opener"
events "click menu item \"Licenses\" of menu 1 of $menu"
has_licenses() { [ "$(events "exists window \"Licenses\" of $process")" = true ]; }
reached has_licenses
bash tests/screens/shoot.sh "$dir/licenses.png" 0 -x -o -l "$(swift tests/screens/window.swift "$pid")"
kill "$pid"
wait "$pid" || true
