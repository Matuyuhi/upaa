#!/bin/bash
# The tabs open when upaa ends come back with File > Reopen Tabs from Last Time (#422), however it ends: its last window
# is closed, it quits, or it is killed. Tabs with shells only, splits, a Claude Code (a stand-in) and a second window
# with a split inside a split (#466) are open. Fails if a pane is missing, is there twice, has moved, is in another window
# (#436) or in another folder, if a shell comes back without the screen it had, or if an empty tab of the new launch stays.
# Then closed tabs chosen from the list of them open together, split and in the order they had (#512).
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has window.swift, from the step Prepare the launches).
set -euo pipefail

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
closed="$HOME/Library/Caches/$domain/closed-tabs"
work="$(cd "$(mktemp -d)" && pwd -P)"
session=44444444-4444-4444-8444-444444444444
failed=
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$closed"' EXIT

project="$work/claude/projects/${work//[^A-Za-z0-9]/-}"
mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions" "$project"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
# The stand-in says in its status file that its turn is over, as Claude Code does, and stays in the foreground. It clears
# the screen first, for the picture: a shell that is still starting when upaa types the line shows it twice (#483).
echo "{\"type\":\"user\",\"cwd\":\"$work\"}" > "$project/$session.jsonl"
cat > "$work/bin/claude" <<SH
#!/bin/sh
clear
echo '{"status":"idle","sessionId":"'"\$2"'","cwd":"$work"}' > "$work/claude/sessions/\$\$.json"
exec sleep 600
SH
chmod +x "$work/bin/claude"
# Typed into the first pane's own shell, whose folder each new tab and pane takes. A new tab opens right after this one,
# so the last opened comes first.
cat > "$work/open" <<SH
u="$app/Contents/Resources/bin/upaa"
cd /usr/bin && "\$u" new-tab
cd /usr/lib && tab=\$("\$u" new-tab) && "\$u" color --pane "\$tab" --text red && "\$u" split --down --pane "\$tab"
cd /usr/share && "\$u" split
cd "$work" && claude --resume $session
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" PATH="$work/bin:$PATH"

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }
events() { osascript -e "tell application \"System Events\" to $1"; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
has_sheet() { [ "$(events "exists sheet 1 of window 1 of $process" 2>/dev/null)" = true ]; }
asks_to_quit() { [ "$(events "exists button \"Quit\" of window 1 of $process" 2>/dev/null)" = true ]; }
ended() { ! kill -0 "$pid" 2>/dev/null; }
press() { events "set frontmost of $process to true" && events "$1"; }
type_line() { press "keystroke \"$1\"" && events 'key code 36'; }
upaa() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" "$app/Contents/Resources/bin/upaa" "$@"; }
# A line per window, in the order of the text: for each pane its tab, its folder, and what its Claude Code does.
tabs() {
  upaa list | awk -F '\t' '{ windows[$2] = windows[$2] $3 " " $5 " " $9 "; " } END { for (window in windows) print windows[window] }' | sort
}
tabs_are() { [ "$(tabs)" = "$1" ]; }
panes_in() { [ "$(upaa list | cut -f 5 | grep -cxF "$1")" = "$2" ]; }
# Where the window is that has the keyboard, and its size.
front_frame() { events "get {position, size} of window 1 of $process"; }
# Whether the window with the panes in the folder is there.
is_at() {
  upaa focus --pane "$(upaa list | awk -F '\t' -v folder="$1" '$5 == folder { pane = $1 } END { print pane }')" &&
    [ "$(front_frame)" = "$2" ]
}
has_tab_in() { upaa list | cut -f 5 | grep -qxF "$1"; }
panes_kept() { [ "$(defaults export "$domain" - | grep -cF "<string>$1</string>")" = "$2" ]; }
kept_for_next_launch() { defaults export "$domain" - | grep -q "$1"; }
wrong() { echo "wrong: $way: $1"; failed=1; }
stop() { echo "$way: $1"; exit 1; }

start() {
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
}

quit() {
  press 'keystroke "q" using command down'
  reached asks_to_quit || stop 'it did not ask about Claude Code'
  events 'key code 36'
  reached ended || stop 'upaa did not end'
}

for way in close quit kill; do
  defaults delete "$domain" 2>/dev/null || true
  rm -rf "$closed"
  # A quit first, so that the system has no windows of an earlier launch to bring back.
  defaults write "$domain" NSQuitAlwaysKeepsWindows -bool false
  start
  press 'keystroke "q" using command down'
  reached ended || stop 'an empty upaa did not quit'
  wait "$pid" || true
  defaults write "$domain" NSQuitAlwaysKeepsWindows -bool "$([ "$way" = quit ] && echo true || echo false)"
  start
  type_line ". $work/open"
  expected="1 $work idle; 1 /usr/share -; 2 /usr/lib -; 2 /usr/lib -; 3 /usr/bin -; "
  reached tabs_are "$expected" || { tabs; stop 'the tabs did not open'; }
  press 'keystroke "n" using command down'
  reached has_tab_in "$HOME" || stop 'no second window'
  type_line 'cd /usr/libexec'
  reached has_tab_in /usr/libexec || stop 'could not type cd'
  press 'keystroke "d" using command down'
  reached panes_in /usr/libexec 2 || stop 'the pane did not split'
  press 'keystroke "d" using {command down, shift down}'
  reached panes_in /usr/libexec 3 || stop 'the pane in a split did not split'
  rm -f "$work/size"
  type_line "stty size > $work/size"
  reached test -s "$work/size" || stop 'could not type into the last pane'
  # Its share of the window, which is 100 by 30 or so, not the one row or column of a pane with no room.
  awk '{ exit !($1 >= 5 && $2 >= 20) }' "$work/size" || wrong "the last pane has $(cat "$work/size") rows and columns"
  by_hand=0
  if [ "$way" = close ]; then
    # Closed by hand while another window is open: it stays in File > Recent Tabs only.
    press 'keystroke "w" using {command down, shift down}'
    reached tabs_are "$expected" || stop 'the second window did not close'
    by_hand=1
  else
    expected="$(printf '%s\n' "$expected" '1 /usr/libexec -; 1 /usr/libexec -; 1 /usr/libexec -; ' | sort)"
  fi

  case "$way" in
    close)
      press 'keystroke "w" using {command down, shift down}'
      reached has_sheet || stop 'closing the window did not ask about Claude Code'
      events 'key code 36' ;;
    quit)
      frame="$(front_frame)"
      quit ;;
    kill)
      reached panes_kept /usr/libexec 3 || wrong 'the second window was not kept while upaa ran'
      kill -9 "$pid" ;;
  esac
  reached ended || stop 'upaa did not end'
  wait "$pid" || true

  start
  if [ "$way" = close ]; then
    id="$(swift "$pictures/window.swift" "$pid" wait)"
    screencapture -x -o -l "$id" "$pictures/last-tabs.png"
  elif [ "$way" = quit ]; then
    reached tabs_are "$(printf '1 %s -; \n' "$HOME" "$HOME")" || { tabs; wrong 'the system did not bring both windows back'; }
  fi
  press "click (first menu item of menu 1 of menu bar item \"File\" of menu bar 1 of $process whose name contains \"from Last Time\")"
  if reached tabs_are "$expected"; then
    echo "ok: $way: every pane came back"
  else
    wrong 'the panes are not as they were (< then, > now)'
    diff <(echo "$expected") <(tabs) || true
  fi
  # A tab opened again is not offered a second time.
  mkdir -p "$closed"
  recent="$(find "$closed" -type f | wc -l | tr -d ' ')"
  [ "$recent" = "$by_hand" ] || wrong "File > Recent Tabs has $recent tabs, not $by_hand"
  if [ "$way" = close ]; then
    screencapture -x -o -l "$id" "$pictures/last-tabs-reopened.png"
    for pane in $(upaa list | awk -F '\t' '$5 ~ "^/usr/" { print $1 }'); do
      upaa read --pane "$pane" > "$work/screen" &
      reached has_sheet || stop 'upaa read did not ask'
      events "click button \"Allow\" of sheet 1 of window 1 of $process" > /dev/null
      wait $!
      grep -q '^Restored from ' "$work/screen" || wrong "pane $pane has no screen from before"
    done
    # Two of the tabs, closed now, and the one of the window closed by hand before, by keys alone.
    for tab in 3 2; do
      press "keystroke \"$tab\" using command down"
      events 'keystroke "w" using {command down, option down}'
    done
    first="1 $work idle; 1 /usr/share -; "
    reached tabs_are "$first" || stop 'the two tabs did not close'
    press 'keystroke "t" using {command down, option down, shift down}'
    reached has_sheet || stop 'the list of closed tabs did not show'
    events 'key code 125 using shift down'
    events 'key code 125 using shift down'
    IFS=', ' read -r x y width height <<< "$(front_frame)"
    screencapture -x -R "$x,$y,$width,$height" "$pictures/recent-tabs.png"
    events 'key code 36'
    expected="${first}2 /usr/libexec -; 2 /usr/libexec -; 2 /usr/libexec -; 3 /usr/lib -; 3 /usr/lib -; 4 /usr/bin -; "
    if reached tabs_are "$expected"; then
      echo 'ok: the closed tabs chosen opened together'
    else
      wrong 'the closed tabs chosen are not as they were (< then, > now)'
      diff <(echo "$expected") <(tabs) || true
    fi
  fi
  if [ "$way" = kill ]; then
    # The front window with the edges of the one behind it.
    IFS=', ' read -r x y width height <<< "$(front_frame)"
    screencapture -x -R "$x,$y,$((width + 40)),$((height + 40))" "$pictures/last-tabs-windows.png"
  fi
  if [ "$way" = quit ]; then
    # Each window that the system brought back has its own tabs again.
    reached is_at /usr/libexec "$frame" || wrong "the second window is not where it was ($frame): $(front_frame)"
    # The empty tab of a new window would come back with them, one more at each launch.
    press 'keystroke "n" using command down'
    reached has_tab_in "$HOME" || stop 'no new window'
    quit
    ! kept_for_next_launch ">$HOME<" || wrong 'an empty tab was kept'
  fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" || true
  pid=
done
[ -z "$failed" ]
