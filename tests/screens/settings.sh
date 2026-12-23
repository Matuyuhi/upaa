#!/bin/bash
# The Settings window (Cmd-,), alone, with the config file. Pressing keys needs the runner to allow it,
# so a missing picture does not fail here.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
XDG_CONFIG_HOME="$PWD/$dir/config" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
sleep 1
osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
  -e 'tell application "System Events" to keystroke "," using command down' || echo "could not press Cmd-,"
sleep 2
id="$(swift tests/screens/window.swift "$pid")"
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings.png"
# The file changed by hand reaches the open window: the size shows 20, and the lines it could not read are gone.
sed -i '' -e '/^cursor-style/d' -e '/^window-height/d' "$dir/config/upaa/config"
printf '%s\n' 'font-size = 20' >> "$dir/config/upaa/config"
sleep 2
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings-reload.png"
# Restore Defaults… asks in a sheet, photographed with the window under it. Restore All then takes every page's
# lines out of the file and keeps the file as it was beside it; fails if it pressed Restore All and either is not so.
process="first process whose unix id is $pid"
# The button is deep in the window's views, so it is looked for among all of them.
osascript -e "tell application \"System Events\" to tell ($process)" \
  -e 'repeat with candidate in (get entire contents of window "Settings")' \
  -e 'if role of candidate is "AXButton" and name of candidate is "Restore Defaults…" then return click candidate' \
  -e 'end repeat' -e 'error "no button"' -e 'end tell' || echo "could not click Restore Defaults…"
sleep 2
frame=
[ -z "$id" ] || frame="$(swift tests/screens/window-frame.swift "$id")"
[ -z "$frame" ] || screencapture -x -R "$frame" "$dir/settings-restore.png"
failed=
if osascript -e "tell application \"System Events\" to tell ($process) to click button \"Restore All\" of sheet 1 of window \"Settings\""; then
  sleep 2
  cat "$dir/config/upaa/config"
  if grep -q '^font-size' "$dir/config/upaa/config"; then echo "Restore All left font-size in the file"; failed=1; fi
  if ! grep -q '^font-size = 20' "$dir"/config/upaa/config.*.bak; then echo "Restore All kept no copy of the file"; failed=1; fi
else
  echo "could not click Restore All"
fi
# The Colors page, the third row of the sidebar, with the background's two sliders: at full opacity, so the
# gradient's slider is turned off.
echo 'background-opacity = 1' >> "$dir/config/upaa/config"
osascript -e "tell application \"System Events\" to tell ($process)" -e 'set found to {}' \
  -e 'repeat with candidate in (get entire contents of window "Settings")' \
  -e 'if role of candidate is "AXRow" then set end of found to contents of candidate' \
  -e 'end repeat' -e 'set selected of item 3 of found to true' -e 'end tell' || echo "could not select Colors"
sleep 1
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings-colors.png"
# Settings made larger, its groups as wide as the page, and as small as it goes. Fails if it does not take a size.
resize() {
  osascript -e "tell application \"System Events\" to tell ($process)" -e "set position of window \"Settings\" to {$WINDOW_PLACE}" \
    -e "set size of window \"Settings\" to {$1, $2}" -e 'delay 1' -e 'get size of window "Settings"' -e 'end tell'
}
size="$(resize 900 640)" || true
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings-large.png"
[ "$size" = '900, 640' ] || { echo "Settings did not take the size 900, 640 ($size)"; failed=1; }
echo "the smallest Settings: $(resize 1 1)"
[ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings-small.png"
# Cmd-W closes Settings, and not the tab behind it. Then the same for About upaa, a panel and not a main window,
# so File's commands go on from it to the terminal (#409): Option-Cmd-W leaves the tab, and Cmd-W closes the
# panel. Fails if a key could not be pressed, or if the terminal is not what is left.
press() { osascript -e "tell application \"System Events\" to keystroke \"w\" using $1"; }
# The windows' names, front to back. About upaa has none.
names() { osascript -e "tell application \"System Events\" to get name of every window of ($process)" 2>/dev/null || echo 'no upaa'; }
shows() { [ "$(names)" = "$1" ]; }
# Waits up to 10 seconds for the given command to succeed.
reached() { for _ in $(seq 50); do "$@" && return; sleep 0.2; done; return 1; }
if reached shows 'Settings, upaa' && press 'command down' && reached shows upaa; then
  echo "ok: Cmd-W closed Settings and left the terminal"
else
  echo "wrong: after Cmd-W in Settings, the windows are: $(names)"
  failed=1
fi
if osascript -e "tell application \"System Events\" to click menu item 1 of menu 1 of menu bar item 2 of menu bar 1 of ($process)" &&
  reached shows ', upaa' && press '{command down, option down}' && press 'command down' && reached shows upaa; then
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
process="first process whose unix id is $pid"
swift tests/screens/window.swift "$pid" wait > /dev/null
size() { osascript -e "tell application \"System Events\" to get size of window \"Settings\" of ($process)"; }
# Waited for too: a window whose name is there can still be missing when its size is asked for right after.
has_size() { [ "$(size 2>/dev/null)" = "$1" ]; }
front() { [ "$(osascript -e "tell application \"System Events\" to get frontmost of ($process)")" = true ]; }
if osascript -e "tell application \"System Events\" to set frontmost of ($process) to true" && reached front &&
  osascript -e 'tell application "System Events" to keystroke "," using command down' &&
  reached shows 'Settings, upaa' && reached has_size '720, 320'; then
  echo "ok: Settings opened at the size it was given last"
else
  echo "wrong: opened again, the windows are: $(names), and Settings is $(size || echo 'not open')"
  failed=1
fi
kill "$pid" || true
wait "$pid" || true
[ -z "$failed" ]
