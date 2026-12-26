#!/bin/bash
# The Settings window (Cmd-,), alone, with the config file. Fails if a key or a button could not be pressed.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

dir="$1"
# Settings' picture, once it has stopped changing. The second argument is how many seconds it may take to start: System
# Events can tell what Settings shows only by going through all of its views, which takes longer.
picture() { bash tests/screens/shoot.sh "$dir/$1.png" "$2" -x -o -l "$id"; }
# The windows' names, front to back. About upaa has none.
names() { events "get name of every window of $process" 2>/dev/null || echo 'no upaa'; }
shows() { [ "$(names)" = "$1" ]; }
XDG_CONFIG_HOME="$PWD/$dir/config" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
process="(first process whose unix id is $pid)"
swift tests/screens/window.swift "$pid" wait > /dev/null
press 'keystroke "," using command down'
reached shows 'Settings, upaa' || { echo "wrong: after Cmd-,, the windows are: $(names)"; exit 1; }
id="$(swift tests/screens/window.swift "$pid")"
picture settings 0
# The file changed by hand reaches the open window: the size shows 20, and the lines it could not read are gone.
sed -i '' -e '/^cursor-style/d' -e '/^window-height/d' "$dir/config/upaa/config"
printf '%s\n' 'font-size = 20' >> "$dir/config/upaa/config"
picture settings-reload 2
# Restore Defaults… asks in a sheet, photographed with the window under it. Restore All then takes every page's
# lines out of the file and keeps the file as it was beside it; fails if either is not so.
# The button is deep in the window's views, so it is looked for among all of them.
osascript -e "tell application \"System Events\" to tell $process" \
  -e 'repeat with candidate in (get entire contents of window "Settings")' \
  -e 'if role of candidate is "AXButton" and name of candidate is "Restore Defaults…" then return click candidate' \
  -e 'end repeat' -e 'error "no button"' -e 'end tell'
reached has_sheet
bash tests/screens/shoot.sh "$dir/settings-restore.png" 0 -x -R "$(swift tests/screens/window-frame.swift "$id")"
events "click button \"Restore All\" of sheet 1 of window \"Settings\" of $process"
restored() { ! grep -q '^font-size' "$dir/config/upaa/config" && absent has_sheet; }
failed=
reached restored || { echo "Restore All left font-size in the file, or its sheet"; failed=1; }
cat "$dir/config/upaa/config"
if ! grep -q '^font-size = 20' "$dir"/config/upaa/config.*.bak; then echo "Restore All kept no copy of the file"; failed=1; fi
# The Colors page, the third row of the sidebar, with the background's two sliders: at full opacity, so the
# gradient's slider is turned off.
echo 'background-opacity = 1' >> "$dir/config/upaa/config"
reached osascript -e "tell application \"System Events\" to tell $process" -e 'set found to {}' \
  -e 'repeat with candidate in (get entire contents of window "Settings")' \
  -e 'if role of candidate is "AXRow" then set end of found to contents of candidate' \
  -e 'end repeat' -e 'set selected of item 3 of found to true' -e 'end tell'
picture settings-colors 2
# Settings made larger, its groups as wide as the page, and as small as it goes. Fails if it does not take a size.
resize() {
  osascript -e "tell application \"System Events\" to tell $process" -e "set position of window \"Settings\" to {$WINDOW_PLACE}" \
    -e "set size of window \"Settings\" to {$1, $2}" -e 'end tell'
}
size() { events "get size of window \"Settings\" of $process"; }
# Waited for too: a window whose name is there can still be missing when its size is asked for right after.
has_size() { [ "$(size 2>/dev/null)" = "$1" ]; }
reached resize 900 640
reached has_size '900, 640' || { echo "Settings did not take the size 900, 640 ($(size))"; failed=1; }
picture settings-large 0
reached resize 1 1
picture settings-small 0
echo "the smallest Settings: $(size)"
# Cmd-W closes Settings, and not the tab behind it. Then the same for About upaa, a panel and not a main window,
# so File's commands go on from it to the terminal (#409): Option-Cmd-W leaves the tab, and Cmd-W closes the
# panel. Fails if a key could not be pressed, or if the terminal is not what is left.
if reached shows 'Settings, upaa' && events 'keystroke "w" using command down' && reached shows upaa; then
  echo "ok: Cmd-W closed Settings and left the terminal"
else
  echo "wrong: after Cmd-W in Settings, the windows are: $(names)"
  failed=1
fi
if events "click menu item 1 of menu 1 of menu bar item 2 of menu bar 1 of $process" &&
  reached shows ', upaa' && events 'keystroke "w" using {command down, option down}' && events 'keystroke "w" using command down' && reached shows upaa; then
  echo "ok: Cmd-W closed About upaa and left the terminal"
else
  echo "wrong: after Option-Cmd-W and Cmd-W in About upaa, the windows are: $(names)"
  failed=1
fi
kill "$pid" || true
wait "$pid" || true
# Launched again, Settings opens at the size it was given last.
XDG_CONFIG_HOME="$PWD/$dir/config" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
process="(first process whose unix id is $pid)"
swift tests/screens/window.swift "$pid" wait > /dev/null
if press 'keystroke "," using command down' &&
  reached shows 'Settings, upaa' && reached has_size '720, 320'; then
  echo "ok: Settings opened at the size it was given last"
else
  echo "wrong: opened again, the windows are: $(names), and Settings is $(size || echo 'not open')"
  failed=1
fi
kill "$pid" || true
wait "$pid" || true
[ -z "$failed" ]
