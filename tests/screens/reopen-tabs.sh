#!/bin/bash
# The tabs open when upaa ends come back with File > Reopen Tabs from Last Time (#422), however it ends: its last window
# is closed, it quits, or it is killed. Tabs with shells only, splits, a Claude Code (a stand-in) and a second window
# with a split inside a split (#466) are open. Fails if a pane is missing, is there twice, has moved, is in another window
# (#436) or in another folder, if a shell comes back without the screen it had, killed or not (#511), if an empty tab of the
# new launch stays, or if the windows are not where they were or another pane has the keyboard (#511). Then closed tabs
# chosen from the list of them, narrowed by typing, open together, split and in the order they had (#512).
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures. While upaa waits to be killed, it runs itself with quit after that, the one way that takes no pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
ways="${2:-close kill}"
app="$PWD/build/upaa.app"
work="$(cd "$(mktemp -d)" && pwd -P)"
session=44444444-4444-4444-8444-444444444444
failed=
pid=
# The identifier of the app for this way, under which macOS and upaa keep its settings, tabs and windows.
domain() { echo "com.matuyuhi.upaa.$way$$"; }
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  for way in $ways; do
    defaults delete "$(domain)" 2>/dev/null || true
    rm -rf "$HOME/Library/Caches/$(domain)" "$HOME/Library/Saved Application State/$(domain).savedState"
  done
  rm -rf "$work"' EXIT

project="$work/claude/projects/${work//[^A-Za-z0-9]/-}"
mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions" "$project"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
# The stand-in says in its status file that its turn is over, as Claude Code does, and stays in the foreground.
echo "{\"type\":\"user\",\"cwd\":\"$work\"}" > "$project/$session.jsonl"
cat > "$work/bin/claude" <<SH
#!/bin/sh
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

asks_to_quit() { [ "$(events "exists button \"Quit\" of window 1 of $process" 2>/dev/null)" = true ]; }
# A line per window, in the order of the text: for each pane its tab, its folder, and what its Claude Code does.
tabs() {
  upaa list | awk -F '\t' '{ windows[$2] = windows[$2] $3 " " $5 " " $9 "; " } END { for (window in windows) print windows[window] }' | sort
}
tabs_are() { [ "$(tabs)" = "$1" ]; }
panes_in() { [ "$(upaa list | cut -f 5 | grep -cxF "$1")" = "$2" ]; }
# Where a window is, from the front, and its size.
frame_of() { events "get {position, size} of window $1 of $process"; }
# Gives the keyboard to the last of the panes in the folder.
focus_in() { upaa focus --pane "$(upaa list | awk -F '\t' -v folder="$1" '$5 == folder { pane = $1 } END { print pane }')"; }
# Whether the window with the panes in the folder is there.
is_at() { focus_in "$1" && [ "$(frame_of 1)" = "$2" ]; }
# Whether the pane that has the keyboard is this one of those in the folder, from 1.
has_keyboard() {
  [ "$(upaa list | awk -F '\t' -v folder="$1" '$5 == folder { pane++; if ($4 == "*") print pane }')" = "$2" ]
}
has_tab_in() { upaa list | cut -f 5 | grep -qxF "$1"; }
# Whether upaa runs the shells of its panes and none of what closed, which would keep its terminal and memory too (#560).
runs_only_its_panes() { [ "$(pgrep -P "$pid" | sort)" = "$(upaa list | cut -f 1 | sort)" ]; }
panes_kept() { [ "$(defaults export "$domain" - | grep -cF "<string>$1</string>")" = "$2" ]; }
kept_for_next_launch() { defaults export "$domain" - | grep -q "$1"; }
# Whether so many open tabs have their screens on the disk, one of them with this text. They are written every 30 seconds,
# so it takes more than one wait. A file has another name than its tab's ID until it is whole and in its place: upaa killed
# before that has not kept it, and the next launch deletes it (#798).
screens_kept() {
  local files
  files="$(cd "$closed" 2>/dev/null && for file in *; do ! grep -qsF "\"id\":\"$file\"" "$file" || echo "$file"; done)"
  [ "$(grep -c . <<< "$files")" = "$1" ] && (cd "$closed" && grep -qF "$2" $files)
}
wrong() { echo "wrong: $way: $1"; failed=1; }
stop() { echo "$way: $1"; exit 1; }

quit() {
  press 'keystroke "q" using command down'
  reached asks_to_quit || stop 'it did not ask about Claude Code'
  events 'key code 36'
  reached ended || stop 'upaa did not end'
}

for way in $ways; do
  # An app with an identifier of its own: macOS has no windows of an earlier launch to bring back to it (#590), and it
  # shares no tabs with the one that runs at the same time.
  app="$work/$way.app"
  domain="$(domain)"
  closed="$HOME/Library/Caches/$domain/closed-tabs"
  ditto build/upaa.app "$app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $domain" "$app/Contents/Info.plist"
  sign_again "$app"
  defaults write "$domain" NSQuitAlwaysKeepsWindows -bool "$([ "$way" = quit ] && echo true || echo false)"
  start
  type_line ". $work/open"
  expected="1 $work idle; 1 /usr/share -; 2 /usr/lib -; 2 /usr/lib -; 3 /usr/bin -; "
  reached tabs_are "$expected" || { tabs; stop 'the tabs did not open'; }
  first_frame="$(reached frame_of 1)"
  press 'keystroke "n" using command down'
  # One prompt in each of the five panes, and one here.
  reached has_tab_in "$HOME" && reached prompted 6 || stop 'no second window'
  type_line 'cd /usr/libexec'
  reached has_tab_in /usr/libexec || stop 'could not type cd'
  press 'keystroke "d" using command down'
  reached panes_in /usr/libexec 2 || stop 'the pane did not split'
  press 'keystroke "d" using {command down, shift down}'
  # Another after the cd, and one in each new pane.
  reached panes_in /usr/libexec 3 && reached prompted 9 || stop 'the pane in a split did not split'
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
    reached runs_only_its_panes || wrong 'the shells of the closed window did not end'
    by_hand=1
  else
    last=/usr/libexec
    if [ "$way" = kill ]; then
      # Goes on once upaa asks whether to quit. The number is not in what is typed, so it shows only once echo ran.
      last=/usr/sbin
      type_line "$(gate asked); cd $last; echo "'under-$((700 + 63))'
    fi
    expected="$(printf '%s\n' "$expected" "1 /usr/libexec -; 1 /usr/libexec -; 1 $last -; " | sort)"
    # The first window in front of it, with another tab than its first and another pane than the tab's first, and neither
    # where a launch or Cmd-N puts one.
    focus_in /usr/lib
    reached has_keyboard /usr/lib 2 || stop 'could not go to another tab'
    IFS=', ' read -r x y width height <<< "$(reached frame_of 1)"
    reached events "set position of window 1 of $process to {$((x - 40)), $((y - 30))}" > /dev/null
    reached events "set position of window 2 of $process to {$((x + 40)), $((y + 30))}" > /dev/null
    reached events "set size of window 2 of $process to {$((width - 40)), $((height - 20))}" > /dev/null
    first_frame="$(reached frame_of 1)"
    second_frame="$(reached frame_of 2)"
  fi

  case "$way" in
    close)
      press 'keystroke "w" using {command down, shift down}'
      reached has_sheet || stop 'closing the window did not ask about Claude Code'
      events 'key code 36' ;;
    quit) quit ;;
    kill)
      # The question whether to quit may be left open for long. What the panes do then is kept too (#763).
      press 'keystroke "q" using command down'
      reached asks_to_quit || stop 'it did not ask about Claude Code'
      go asked
      reached tabs_are "$expected" || { tabs; stop 'the shell did not go on while upaa asked'; }
      reached panes_kept "$last" 1 || wrong 'the second window was not kept while upaa asked'
      # With its size, which was set last: the panes are kept every few seconds, also between the lines that set the frames.
      reached kept_for_next_launch "{{${second_frame%%,*}, .*}, {${second_frame#*, *, }}}" ||
        wrong 'where the second window is was not kept while upaa ran'
      # The screens are written 30 seconds after the launch, which the quit takes about as long as.
      bash "$0" "$1" quit || failed=1
      reached screens_kept 4 under-763 || reached screens_kept 4 under-763 || reached screens_kept 4 under-763 ||
        wrong 'the screens were not kept while upaa asked'
      kill -9 "$pid" ;;
  esac
  reached ended || stop 'upaa did not end'
  wait "$pid" || true
  mkdir -p "$closed"
  kept="$(ls "$closed")"

  start
  if [ "$way" = close ]; then
    id="$(swift tests/screens/window.swift "$pid" wait)"
    screencapture -x -o -l "$id" "$pictures/last-tabs.png"
    # Not where it was, as after a crash, since only a close or a quit keeps where a launch opens its window.
    reached events "set position of window 1 of $process to {60, 60}" > /dev/null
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
  # A tab opened again is not offered a second time. The files of the tabs open now have other names.
  recent="$(ls "$closed" | grep -cxF "$kept" || true)"
  [ "$recent" = "$by_hand" ] || wrong "File > Recent Tabs has $recent tabs, not $by_hand"
  if [ "$way" = close ]; then
    screencapture -x -o -l "$id" "$pictures/last-tabs-reopened.png"
    # A shell has the screen from before, and Claude Code's the line that resumes it, not twice (#483).
    for pane in $(upaa list | cut -f 1); do
      upaa read --pane "$pane" > "$work/screen" &
      reached has_sheet || stop 'upaa read did not ask'
      events "click button \"Allow\" of sheet 1 of window 1 of $process" > /dev/null
      wait $!
      # Joined, as a narrow pane wraps the line.
      [ "$(tr -d '\n' < "$work/screen" | grep -oE 'Restored from |claude ?--resume' | grep -c .)" = 1 ] ||
        { cat "$work/screen"; wrong "pane $pane does not show it once"; }
    done
    # Two of the tabs, closed now, and the one of the window closed by hand before, by keys alone.
    for tab in 3 2; do
      press "keystroke \"$tab\" using command down"
      events 'keystroke "w" using {command down, option down}'
    done
    first="1 $work idle; 1 /usr/share -; "
    reached tabs_are "$first" || stop 'the two tabs did not close'
    reached runs_only_its_panes || wrong 'the shells of the closed tabs did not end'
    press 'keystroke "t" using {command down, option down, shift down}'
    reached has_sheet || stop 'the list of closed tabs did not show'
    events 'key code 125 using shift down'
    events 'key code 125 using shift down'
    IFS=', ' read -r x y width height <<< "$(reached frame_of 1)"
    screencapture -x -R "$x,$y,$width,$height" "$pictures/recent-tabs.png"
    # Words typed without a click leave the two tabs whose folder has them.
    events 'keystroke "lib"'
    events 'key code 125 using shift down'
    events 'key code 36'
    expected="${first}2 /usr/libexec -; 2 /usr/libexec -; 2 /usr/libexec -; 3 /usr/lib -; 3 /usr/lib -; "
    if reached tabs_are "$expected"; then
      echo 'ok: the closed tabs chosen opened together'
    else
      wrong 'the closed tabs chosen are not as they were (< then, > now)'
      diff <(echo "$expected") <(tabs) || true
    fi
  fi
  if [ "$way" = kill ]; then
    has_keyboard /usr/lib 2 || wrong "another pane has the keyboard: $(upaa list | cut -f 2-5 | grep -F '*')"
    # The front window with the edges of the one behind it.
    IFS=', ' read -r x y width height <<< "$(reached frame_of 1)"
    screencapture -x -R "$x,$y,$((width + 40)),$((height + 40))" "$pictures/last-tabs-windows.png"
  fi
  # Each window with its own tabs, brought back by the system or not.
  [ "$way" = close ] || reached is_at /usr/libexec "$second_frame" ||
    wrong "the second window is not where it was ($second_frame): $(frame_of 1)"
  reached is_at /usr/lib "$first_frame" || wrong "the first window is not where it was ($first_frame): $(frame_of 1)"
  if [ "$way" = kill ]; then
    # Each of the 7 shells has its screen from before the kill, which can be in the scrollback of a small pane, so it is
    # looked for in the files that a quit writes.
    quit
    restored="$(cat "$closed"/* | grep -ao 'Restored from ' | wc -l || true)"
    [ "$restored" -eq 7 ] || wrong "$restored shells have the screen from before, not 7"
    grep -qrF under-763 "$closed" || wrong 'the last line printed before the kill is gone'
  fi
  if [ "$way" = quit ]; then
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
