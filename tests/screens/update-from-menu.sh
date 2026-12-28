#!/bin/bash
# upaa > Update and Restart… asks, installs the newer version and opens upaa again, whatever sheet the window shows:
# the update's own notice, or another one after Later took the notice away. Escape closes the notice and leaves its
# button in the toolbar. A quit kept back once the version is installed leaves it too (#579), and only the restart is
# left, which the button, the notice and the menu say (#593): the third round. They say it as well once `upaa update` in
# a pane has replaced the app (#605), and so does About upaa (#612): the fourth. The installer is a stand-in that writes
# down what it was asked for and waits, so that the toolbar's button can be seen to say Updating…, also after Later; from the
# third round on it then puts a newer app in place, as install.sh does. The footer says Updating… too, and opens the
# notice again after a Later during the update. Fails if upaa does not ask, does not say so, does not quit or does not come
# back. Also takes pictures of the notice: with the footer while the version is being installed, and once only the restart
# is left. Then the installer fails, and upaa says why. While it says so, and while it asks before it quits, the upaa command
# still gets its answer (#751). Then two upaas run (#614): one updates and opens again while the other goes on, which then
# only restarts.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
domain=com.matuyuhi.upaa
newer=v99.0.0
work="$(cd "$(mktemp -d)" && pwd -P)"
app="$work/upaa.app"
# What the running copies' command lines have in common, whichever way the folder's path is written.
executable="${work##*/}/upaa.app/Contents/MacOS/upaa"
failed=
dark_mode='tell appearance preferences to set dark mode to'
trap 'pkill -f "$executable" || true; events "$dark_mode false" || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

# For the pictures.
events "$dark_mode true"
# Outside the checkout, as an installed app: the copy built in it installs nothing.
ditto build/upaa.app "$app"
cat > "$app/Contents/Resources/bin/upaa" <<SH
#!/bin/sh
echo "\$@" > "$work/asked"
until [ -e "$work/go" ] || [ ! -d "$work" ]; do sleep 0.1; done
[ ! -e "$work/fail" ] || { echo 'no network'; exit 1; }
[ ! -d "$work/new" ] || { rm -rf "$app"; mv "$work/new/upaa.app" "$app"; }
SH
sign_again "$app"
ditto "$app" "$work/old/upaa.app"
mkdir -p "$work/config/upaa"
printf '%s\n' 'mascot = false' 'remote-control = true' > "$work/config/upaa/config"

shows() { [ "$(events "exists $1 of $process" 2>/dev/null)" = true ]; }
# Whether the sheet has come down: it stays where it is.
settled() { local at; at="$(sheet_place)" && sleep 0.2 && [ "$at" = "$(sheet_place)" ]; }
sheet_place() { events "get position of sheet 1 of window 1 of $process" 2>/dev/null; }
ended() { ! kill -0 "$pid" 2>/dev/null; }
# The upaa that opened by itself: none of those in $started.
again() { pgrep -f "$executable" | grep -vxF "$(printf '%s\n' $started)"; }
opened_again() { process="(first process whose unix id is $(again))" && shows 'window 1'; }
gone() { ! pgrep -f "$executable" > /dev/null; }
click_menu() { events "click menu item \"$1\" of menu 1 of menu bar item $2 of menu bar 1 of $process"; }
# Does $3 with the button in $1 (of the app) that says $2, and fails while there is none.
button() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of '"$1"')' -e 'try' \
    -e 'set texts to {name of candidate, description of candidate, help of candidate}' \
    -e 'if role of candidate is "AXButton" and texts contains "'"$2"'" then return '"$3" \
    -e 'end try' -e 'end repeat' -e 'error "no button"' -e 'end tell' > /dev/null
}
wrong() { echo "wrong: $round: $1"; failed=1; }
stop() {
  echo "$round: $1. The windows:"
  events "get entire contents of every window of $process" || true
  exit 1
}

# Presses the toolbar's button that says $1.
open_notice() {
  reached button 'toolbar 1 of window 1' "$1" 'click candidate' 2> /dev/null || stop 'the toolbar has no button for the update'
  reached shows 'sheet 1 of window 1' || stop 'the notice did not open'
}
later() {
  reached button 'sheet 1 of window 1' 'Later' 'click candidate' 2> /dev/null || stop 'the notice has no Later'
  reached absent has_sheet || stop 'Later did not close the notice'
}
# Chooses the app menu's $1, and says yes with the button $2.
update() {
  # The click may return only once the alert it opens is answered.
  click_menu "$1" 2 > /dev/null 2>&1 &
  click=$!
  reached shows "button \"$2\" of window 1" || stop "the menu's $1 did not ask"
  # upaa may be gone before it answers this one.
  events "click button \"$2\" of window 1 of $process" > /dev/null 2>&1 || true
}
photograph() {
  reached settled || stop 'the notice did not come to rest'
  screencapture -x -R "$(swift tests/screens/bounds.swift "$pid")" "$pictures/$1.png"
}

# Has the installer put a newer app in place, which upaa reads from the disk.
newer_app() {
  ditto "$app" "$work/new/upaa.app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${newer#v}" "$work/new/upaa.app/Contents/Info.plist"
  sign_again "$work/new/upaa.app"
}
# Whether the front window has a text with $1 in it.
says() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of window 1)' -e 'try' \
    -e 'if (value of candidate as text) contains "'"$1"'" then return true' \
    -e 'end try' -e 'end repeat' -e 'error "no such text"' -e 'end tell' > /dev/null 2>&1
}
about_says() {
  click_menu 'About upaa' 2 > /dev/null
  reached says "$1" || stop "About upaa does not say $1"
  events "click (first button of window 1 of $process whose subrole is \"AXCloseButton\")" > /dev/null
  reached absent says "$1" || stop 'About upaa did not close'
}
# Whether the upaa command gets an answer, asked with the built app's, as $app has a stand-in.
answers() {
  rm -f "$work/list"
  (app=build/upaa.app; upaa list) > "$work/list" &
  reached test -s "$work/list"
}
# Only the restart is left: the toolbar, the notice and the menu say so, and nothing is installed again.
restart_only() {
  open_notice 'Restart to Update'
  reached button 'sheet 1 of window 1' 'Restart' 'role of candidate' 2> /dev/null || wrong 'the notice has no Restart'
  [ -z "${1:-}" ] || photograph "$1"
  events 'key code 53'
  reached absent has_sheet || stop 'Escape did not close the notice'
  [ "$(cat "$work/asked")" = "$expected" ] || wrong "the installer was asked for '$(cat "$work/asked")'"
  rm "$work/asked"
  expected=
  update 'Restart upaa…' 'Restart'
}

# An app and settings as they were at first.
fresh() {
  rm -rf "$work/asked" "$work/go" "$work/fail" "$work/new" "$app"
  ditto "$work/old/upaa.app" "$app"
  expected="update $newer"
  defaults delete "$domain" 2>/dev/null || true
  started=
}
launch() {
  # Without a window that macOS kept from an earlier launch, whose size the pictures would have (#597), and with the
  # version that an earlier check found, which a launch tells of at once. Not from the settings on the disk, where an upaa
  # that runs already writes what GitHub answers it.
  XDG_CONFIG_HOME="$work/config" "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES \
    -updateCheck.latestTag "$newer" &
  pid=$!
  started="$started $pid"
  process="(first process whose unix id is $pid)"
  reached shows 'window 1' || stop 'upaa showed no window'
  events "set frontmost of $process to true"
}
# upaa quits and opens again, and the installer was asked for what it should have been.
came_back() {
  if reached ended; then
    reached opened_again || wrong 'upaa did not open again'
  else
    wrong 'upaa did not quit'
  fi
  asked="$(cat "$work/asked" 2> /dev/null || true)"
  [ "$asked" = "$expected" ] || wrong "the installer was asked for '$asked'"
}
finish() {
  pkill -f "$executable" || true
  wait "$click" $started 2> /dev/null || true
  reached gone || stop 'upaa did not end'
  [ -n "$failed" ] || echo "ok: $round"
}

for round in 'with the notice open' 'with another sheet open' 'with no sheet open' 'after upaa update in a pane'; do
  fresh
  launch
  open_notice 'Update Available'
  if [ "$round" != 'with the notice open' ]; then
    events 'key code 53'
    reached absent has_sheet || stop 'Escape did not close the notice'
  fi
  if [ "$round" = 'with another sheet open' ]; then
    # Fails if Escape took the button away.
    open_notice 'Update Available'
    later
    click_menu 'Open Past Claude Session…' '"File"' > /dev/null
    reached shows 'sheet 1 of window 1' || stop 'the past sessions did not open'
  fi
  if [ "$round" = 'after upaa update in a pane' ]; then
    newer_app
    touch "$work/go"
    expected=update
    type_line "'$app/Contents/Resources/bin/upaa' update"
    reached button 'toolbar 1 of window 1' 'Restart to Update' 'role of candidate' 2> /dev/null || stop 'the toolbar does not say so'
    about_says "Restart to use ${newer#v}"
    restart_only
  else
    update 'Update and Restart…' 'Update and Restart'
    reached button 'toolbar 1 of window 1' 'Updating…' 'role of candidate' 2> /dev/null || wrong 'the toolbar does not say Updating…'
  fi
  if [ "$round" = 'with the notice open' ]; then
    # After Later, the footer is all that says it.
    later
    reached button 'window 1' 'Updating…' 'click candidate' 2> /dev/null || stop 'the footer does not say Updating…'
    reached shows 'sheet 1 of window 1' || stop 'the footer did not open the notice'
    photograph updating
  fi
  if [ "$round" = 'with no sheet open' ]; then
    # A program that was not there when upaa asked, so it asks again before it quits.
    type_line 'sleep 600'
    sleep_runs() { pgrep -P "$(pgrep -P "$pid" | tr '\n' ',' | sed 's/,$//')" -x sleep > /dev/null; }
    reached sleep_runs || stop 'the program did not start'
    newer_app
    touch "$work/go"
    reached shows 'button "Quit" of window 1' || stop 'upaa did not ask before it quit'
    answers || wrong 'upaa stands still while it asks before it quits'
    events "click button \"Cancel\" of window 1 of $process" > /dev/null
    restart_only restart
  fi
  touch "$work/go"
  came_back
  finish
done

round='with an installer that fails'
fresh
launch
touch "$work/fail" "$work/go"
update 'Update and Restart…' 'Update and Restart'
reached says 'no network' || stop 'upaa does not say why the update failed'
answers || wrong 'upaa stands still while it says that the update failed'
events "click button \"OK\" of window 1 of $process" > /dev/null
reached absent says 'no network' || stop 'OK did not close the alert'
finish

round='with two upaas running'
fresh
launch
other="$pid"
launch
newer_app
touch "$work/go"
update 'Update and Restart…' 'Update and Restart'
came_back
started="$started $(again || true)"
# The other one, whose app was replaced: nothing is installed again.
rm -f "$work/asked"
expected=
pid="$other"
process="(first process whose unix id is $pid)"
events "set frontmost of $process to true"
reached button 'toolbar 1 of window 1' 'Restart to Update' 'role of candidate' 2> /dev/null || stop 'the other upaa does not say so'
update 'Restart upaa…' 'Restart'
came_back
finish
[ -z "$failed" ]
