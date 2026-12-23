#!/bin/bash
# upaa > Update and Restart… asks, installs the newer version and opens upaa again, whatever sheet the window shows:
# the update's own notice, or another one after Later took the notice away. The installer is a stand-in that only
# writes down what it was asked for and waits, so that the toolbar's button can be seen to say Updating…, also after
# Later. Fails if upaa does not ask, does not say so, does not quit or does not come back.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail

domain=com.matuyuhi.upaa
newer=v99.0.0
work="$(cd "$(mktemp -d)" && pwd -P)"
app="$work/upaa.app"
# What the running copies' command lines have in common, whichever way the folder's path is written.
executable="${work##*/}/upaa.app/Contents/MacOS/upaa"
failed=
trap 'pkill -f "$executable" || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

# Outside the checkout, as an installed app: the copy built in it installs nothing.
ditto build/upaa.app "$app"
cat > "$app/Contents/Resources/bin/upaa" <<SH
#!/bin/sh
echo "\$@" > "$work/asked"
until [ -e "$work/go" ] || [ ! -d "$work" ]; do sleep 0.1; done
SH
codesign --force --sign - "$app"

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }
events() { osascript -e "tell application \"System Events\" to $1"; }
shows() { [ "$(events "exists $1 of $process" 2>/dev/null)" = true ]; }
has_no_sheet() { ! shows 'sheet 1 of window 1'; }
ended() { ! kill -0 "$pid" 2>/dev/null; }
again() { pgrep -f "$executable" | grep -vx "$pid"; }
opened_again() { process="(first process whose unix id is $(again))" && shows 'window 1'; }
gone() { ! pgrep -f "$executable" > /dev/null; }
click_menu() { events "click menu item \"$1\" of menu 1 of menu bar item $2 of menu bar 1 of $process"; }
# Does $2 with the toolbar's button for the update, and fails while there is none that says $1.
update_button() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of toolbar 1 of window 1)' -e 'try' \
    -e 'set texts to {name of candidate, description of candidate, help of candidate}' \
    -e 'if role of candidate is "AXButton" and texts contains "'"$1"'" then return '"$2" \
    -e 'end try' -e 'end repeat' -e 'error "no button"' -e 'end tell' > /dev/null
}
wrong() { echo "wrong: with $sheet open: $1"; failed=1; }
stop() {
  echo "with $sheet open: $1. The windows:"
  events "get entire contents of every window of $process" || true
  exit 1
}

for sheet in 'the notice' 'another sheet'; do
  rm -f "$work/asked" "$work/go"
  defaults delete "$domain" 2>/dev/null || true
  # The version that an earlier check found, which a launch tells of at once.
  defaults write "$domain" updateCheck.latestTag "$newer"
  XDG_CONFIG_HOME="$work/config" "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached shows 'window 1' || stop 'upaa showed no window'
  events "set frontmost of $process to true"
  reached update_button 'Update Available' 'click candidate' 2> /dev/null || stop 'the toolbar has no button for the update'
  reached shows 'sheet 1 of window 1' || stop 'the notice did not open'
  if [ "$sheet" = 'another sheet' ]; then
    events 'key code 53'
    reached has_no_sheet || stop 'Later did not close the notice'
    click_menu 'Open Past Claude Session…' '"File"' > /dev/null
    reached shows 'sheet 1 of window 1' || stop 'the past sessions did not open'
  fi
  # The click may return only once the alert it opens is answered.
  click_menu 'Update and Restart…' 2 > /dev/null 2>&1 &
  click=$!
  reached shows 'button "Update and Restart" of window 1' || stop 'the menu item did not ask'
  # upaa may be gone before it answers this one.
  events "click button \"Update and Restart\" of window 1 of $process" > /dev/null 2>&1 || true
  reached update_button 'Updating…' 'role of candidate' 2> /dev/null || wrong 'the toolbar does not say Updating…'
  touch "$work/go"
  if reached ended; then
    reached opened_again || wrong 'upaa did not open again'
  else
    wrong 'upaa did not quit'
  fi
  [ "$(cat "$work/asked")" = "update $newer" ] || wrong "the installer was asked for '$(cat "$work/asked")'"
  pkill -f "$executable" || true
  wait "$click" "$pid" || true
  reached gone || stop 'upaa did not end'
  [ -n "$failed" ] || echo "ok: with $sheet open"
done
[ -z "$failed" ]
