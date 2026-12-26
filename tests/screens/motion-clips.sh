#!/bin/bash
# Short videos of the window while keys are pressed, for the animations a screenshot cannot show. Each records the
# window's place on the screen with screencapture -v, so anything over the window would show too.
# screenshots-comment puts them on the page its comment links to. A clip that could not be made, or whose keys could
# not be pressed, does not fail here: people look at the clips, and nothing is checked in them.
# The clips take about 70 seconds. A recording once hung until the job's limit (#125), so the step has a limit of
# its own, a hang only loses the clips, not the test result, and set -x shows the command it stopped on.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
. "$(dirname "$0")/keys.sh"
export UPAA_NO_UPDATE_CHECK=1

set -x
dir="$1"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
# Without the two windows that macOS kept from Restart.
XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null && sleep 1 && read -r x y w h < <(swift tests/screens/window-frames.swift "$pid" | head -n 1) ||
  { echo "no window to record"; kill "$pid"; exit 0; }
# Records the given seconds while the given AppleScript lines run, starting a second in, as screencapture
# takes about that long to start.
clip() {
  name="$1" seconds="$2"
  shift 2
  screencapture -x -v -V "$seconds" -R "$x,$y,$w,$h" "$dir/$name.mov" &
  rec=$!
  sleep 1
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
    "$@" || echo "could not press the keys ($name)"
  wait "$rec" || echo "could not record $name"
  ls -l "$dir/$name.mov" || true
}
se='tell application "System Events" to keystroke'
# Tabs added to the list on the left and closed again.
clip tabs 6 -e "$se \"t\" using command down" -e 'delay 1' -e "$se \"t\" using command down" -e 'delay 1' \
  -e "$se \"w\" using command down" -e 'delay 1' -e "$se \"w\" using command down"
# The list hidden (Cmd-B), so the tabs go along the top, a tab added and closed there, and the list shown again.
clip tabs-top 7 -e "$se \"b\" using command down" -e 'delay 1' -e "$se \"t\" using command down" -e 'delay 1' \
  -e "$se \"w\" using command down" -e 'delay 1' -e "$se \"b\" using command down"
# The changes panel (Cmd-J) and the links panel (Shift-Cmd-J), each shown and hidden.
clip panels 7 -e "$se \"j\" using command down" -e 'delay 1' -e "$se \"j\" using command down" -e 'delay 1' \
  -e "$se \"j\" using {command down, shift down}" -e 'delay 1' -e "$se \"j\" using {command down, shift down}"
# The find bar (Cmd-F) shown, a word typed, and closed with Escape.
clip find 5 -e "$se \"f\" using command down" -e 'delay 1' -e "$se \"upaa\"" -e 'delay 1' \
  -e 'tell application "System Events" to key code 53'
# 40 seconds with nothing happening, then a key, for the mascot to rest after 30 seconds and wake again.
clip idle 40 -e 'delay 35' -e "$se \"a\""
kill "$pid"
wait "$pid" || true
