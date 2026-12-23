#!/bin/bash
# The upaa command in a pane, on the app itself (#405): a script typed into the pane (upaa-command-pane.sh) runs it, stands in
# for Claude Code by what Claude Code says it is doing (OSC 7501), and writes what it finds to a file, while this presses
# Allow in the sheets that ask. Fails if anything there is wrong, or the script does not get to its end.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
found="$PWD/$dir/commands.txt"
# A claude that says where it was started.
mkdir -p "$dir/bin"
printf '#!/bin/sh\npwd > "%s.claude"\n' "$found" > "$dir/bin/claude"
chmod +x "$dir/bin/claude"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
PATH="$PWD/$dir/bin:$PATH" XDG_CONFIG_HOME="$PWD/$dir/remote" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
sleep 1
osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
  -e "tell application \"System Events\" to keystroke \"sh $PWD/tests/screens/upaa-command-pane.sh $PWD/build/upaa.app/Contents/Resources/bin/upaa $found\"" \
  -e 'tell application "System Events" to key code 36' || echo "could not type sh"
for _ in $(seq 60); do
  ! grep -qx end "$found" 2>/dev/null || break
  osascript -e "tell application \"System Events\" to click button \"Allow\" of sheet 1 of window 1 of (first process whose unix id is $pid)" > /dev/null 2>&1 || true
  sleep 1
done
# notify's words are on the tab that is not looked at, on one line. System Events names the window by its title,
# which may change on the way once the script is over, so this looks again for a while.
for _ in $(seq 10); do
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e 'set found to ""' \
    -e 'repeat with candidate in (get entire contents of window 1)' \
    -e 'if role of candidate is "AXStaticText" then set found to found & (value of candidate as text) & linefeed' \
    -e 'end repeat' -e 'return found' -e 'end tell' > "$dir/commands-window.txt" || true
  ! grep -qx 'Build done' "$dir/commands-window.txt" || break
  sleep 1
done
kill "$pid"
wait "$pid" || true
grep -qx 'Build done' "$dir/commands-window.txt" ||
  { echo "wrong: notify's words are not on the tab"; cat "$dir/commands-window.txt"; } >> "$found"
cat "$found"
grep -qx end "$found" || { echo "the script did not end"; exit 1; }
! grep '^wrong' "$found"
