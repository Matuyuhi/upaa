#!/bin/bash
# Open the real window and photograph it, without and with a config file. The file has two lines upaa cannot read,
# for the footer and Settings to show. Only a launch failure, a crash, a missing window, an upaa command that does not
# return (#387) or a tab, or upaa wait, that does not say how a command ended (#496) fails here; screenshots-comment
# compares the pictures with main's.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
# upaa starts the account's login shell, bash on the runner, so the shots in zsh switch the account to it while
# they run.
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
# A repository with changed lines wider than the right panel, indented, for the changes shot.
repo="$PWD/$dir/repo"
git init -q "$repo"
printf '%s\n' 'func show() {' '    let panel = ChangesPanel()' '    panel.refresh(directory: root)' '}' > "$repo/Sample.swift"
# The panel shows the commit's hash and age: a fixed date keeps the hash the same on every run, and one years
# back keeps the age's words the same for a year.
git -C "$repo" add . && GIT_AUTHOR_DATE=2020-01-01T00:00:00Z GIT_COMMITTER_DATE=2020-01-01T00:00:00Z \
  git -C "$repo" -c user.name=ci -c user.email=ci@localhost commit -qm base
printf '%s\n' 'func show() {' '    let panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: Chrome.sidePanelWidth, height: 400))' \
  '    // 長い行はパネルの幅で折り返し、横にスクロールしなくても最後まで読める。' '    panel.refresh(directory: root)' '}' > "$repo/Sample.swift"
# A repository inside it that git does not track, for the heading's repository menu (#259).
git init -q "$repo/plugin"
# For the usage shots: a codex in the first folder upaa looks in, which answers upaa's two requests as
# codex app-server does, with a 5-hour and a weekly limit, so the panel has bars. Claude Code and gh are not
# signed in, so their rows show why they could not be read.
mkdir -p "$HOME/.local/bin"
cp tests/screens/stand-in-codex.sh "$HOME/.local/bin/codex"
cp tests/screens/stand-in-gh.sh "$HOME/.local/bin/gh"
chmod +x "$HOME/.local/bin/codex" "$HOME/.local/bin/gh"
# For the past shot: three sessions of Claude Code in the repository above, written as Claude Code writes them. The
# newest was renamed with /rename after it got its title; the next has its name only in the file Claude Code
# keeps beside the transcript, as when the name is in neither end of a long one; the oldest was not renamed. The
# list shows the two names and the title.
claude="$PWD/$dir/claude"
sessions="$claude/projects/$(printf '%s' "$repo" | tr -c 'A-Za-z0-9' -)"
mkdir -p "$sessions"
# Writes a transcript: the session, the message sent, the title Claude Code gave it, the name given with /rename
# (none if empty), and how many hours ago it was used.
past() {
  file="$sessions/$1.jsonl"
  title='{"type":"ai-title","aiTitle":"%s","sessionId":"%s"}\n'
  printf '{"type":"user","cwd":"%s","sessionId":"%s","message":{"role":"user","content":"%s"}}\n' "$repo" "$1" "$2" > "$file"
  printf "$title" "$3" "$1" >> "$file"
  if [ -n "$4" ]; then
    printf '{"type":"custom-title","customTitle":"%s","sessionId":"%s"}\n' "$4" "$1" >> "$file"
    printf "$title" "$3" "$1" >> "$file"
  fi
  touch -t "$(date -v-"$5"H +%Y%m%d%H%M)" "$file"
}
past 11111111-1111-4111-8111-111111111111 'Fix the build' 'Fix the release build' 'Release checklist' 1
past 22222222-2222-4222-8222-222222222222 'Tidy the docs' 'Tidy the docs' '' 2
mkdir -p "$sessions/22222222-2222-4222-8222-222222222222"
echo '{"customTitle":"Docs for 1.0"}' > "$sessions/22222222-2222-4222-8222-222222222222/custom-title.json"
past 33333333-3333-4333-8333-333333333333 'Look at the tab list' 'Tab list spacing' '' 3
# For the waiting shot: a stand-in Claude Code with a long title that waits for a permission, as Claude Code marks
# it in its status file per process and says it (OSC 7501, with its line "Run zig build test?" in base64), and
# then stays in the foreground.
mkdir -p "$claude/sessions"
cat > "$dir/waiting.sh" <<SH
echo '{"status":"waiting","waitingFor":"permission prompt"}' > "$claude/sessions/\$\$.json"
clear
printf '\033]0;Fix the redirect after login that happens twice, and add a test for it\a'
printf '\033]7501;state=blocked:kind=permission:app=claude-code:msg=UnVuIHppZyBidWlsZCB0ZXN0Pw==\a'
exec sleep 600
SH
# For the colors shots: this tab with a blue background, then four more after it: one with a red name, one green
# in both, one with no color and one orange, and this tab shown again. Its last line makes a file, for the step
# to know that it is done.
cat > "$dir/colors.sh" <<SH
u="$PWD/build/upaa.app/Contents/Resources/bin/upaa"
clear
"\$u" color --background blue
a=\$("\$u" new-tab) && "\$u" color --pane "\$a" --text red
b=\$("\$u" new-tab --pane "\$a") && "\$u" color --pane "\$b" --text green --background green
c=\$("\$u" new-tab --pane "\$b")
d=\$("\$u" new-tab --pane "\$c") && "\$u" color --pane "\$d" --background orange
"\$u" focus
touch "$PWD/$dir/colored"
SH
# Waits up to 10 seconds for the given command to succeed, for a shot to go on once the screen is as it should be.
reached() { for _ in $(seq 50); do "$@" && return; sleep 0.2; done; return 1; }
# Which runner image and screen took the pictures. Pictures from another differ all over (the window's size, the
# edges of the text), so screenshots-comment compares these only with main's from the same.
echo "${ImageOS:-} ${ImageVersion:-}, screen $(osascript -e 'tell application "Finder" to get bounds of window of desktop' || true)" | tee "$dir/runner.txt"
for name in default config plain clear panels top top-many tabs colors split reopen recent past find ja changes links usage usage-top copied notice notice-here ended dark close close-ja update waiting colors-dark; do
  # top: no config file, with the tab list hidden (Cmd-B), so the tabs are in the toolbar, and a second tab opened there (Cmd-T),
  # while the first one rings the bell and prints a line, for its bell mark (#270).
  # top-many: no config file, with the tab list hidden (Cmd-B) and eleven more tabs opened there (Cmd-T), more
  # than fit, so they scroll with the last one, which is selected, in view (#293). Then top-panel, with the
  # right panel shown too (Cmd-J), which leaves the tabs the room left of it.
  # tabs: no config file, with a second tab (Cmd-T) showing /etc/shells in less, whose screen is the same on every run, while the first one prints a line, for its dot of new output.
  # split: no config file, with a second tab (Cmd-T) split right (Cmd-D), so that the one mascot of the window shows
  # in its right pane only.
  # reopen: no config file, with a second tab (Cmd-T) moved to /usr and listing it in color, closed (Cmd-W) and
  # opened again (Cmd-Shift-T), so its screen shows above the new shell.
  # recent: no config file, with two tabs closed and File > Recent Tabs open; the screen from below the menu bar,
  # whose clock changes from run to run, to the window's bottom right, for the menus over the window.
  # past: no config file, with File > Open Past Claude Session showing the sessions above.
  # find: no config file, with a line echoed and the find bar (Cmd-F) looking for a word in it.
  # changes: no config file, in the repository above, with the right panel shown (Cmd-J).
  # links: no config file, with links.sh run and the links panel shown (Shift-Cmd-J), with how the pull
  # requests stand (#490).
  # usage: no config file, with the usage shown under the tab list (Option-Cmd-J).
  # usage-top: the same with the tab list hidden (Cmd-B), so the usage shows in a popover under the toolbar's button.
  # copied: no config file, with a program's copy arriving (OSC 52), so the mascot says so in its bubble (#320).
  # ja: with the config file, in Japanese, and its Settings window (Cmd-,) as well, so the problems show in Japanese.
  # plain, clear, panels: the config files of prepare.sh. clear is photographed with what is behind the window.
  # The others are in English.
  # dark: no config file, with the runner switched to dark mode. Then usage-dark, with the usage shown (Option-Cmd-J).
  # close, close-ja: no config file, in zsh with upaa's startup files, with a job left in the background and
  # Cmd-W pressed, so the sheet asking whether to close the window shows over it, in English and in Japanese.
  # waiting: no config file, in English, with the stand-in Claude Code above waiting in the repository above,
  # for the tab list's second line and the header, which show what for and its line (#350), and the count beside
  # the list's heading; shown again with Shift-Cmd-A from a second tab (Cmd-T) (#488).
  # colors, colors-dark: remote control on, with the script colors.sh above coloring the tabs (#302); colors-dark in dark
  # mode, as every shot after dark is. After colors, colors-top, with the tab list hidden (Cmd-B).
  # notice: a program in the first tab sends a notification and its progress at 62% (OSC 9 and
  # OSC 9;4) while a second tab (Cmd-T) is shown, where the cursor is set to a bar: the first tab's bell mark, the
  # notification's words on its second line and the line along its bottom (#314), and the bar (#313).
  # Then notice-top, with the tab list hidden (Cmd-B).
  # notice-here: the mascot off, with a program's notification in the one tab, the one looked at: it stays on
  # the tab, with the bell's mark (#314).
  # ended: in Japanese, in zsh with upaa's startup files, with two stand-in commands that take more than 10 seconds
  # in the first two tabs, one that succeeds and one that fails, while a third (Cmd-T) is shown: the first two
  # tabs' second lines. Then ended-dark, with the runner switched to dark mode and back.
  # update: no config file, in Japanese, with the update check's last result a newer version, checked just now
  # so that GitHub is not asked, for the toolbar's update button and its notice. It runs a copy outside the
  # checkout, as an installed app, so that the notice has Update and Restart in place of the command.
  conf="$name"
  lang=en
  shell="$login"
  case "$name" in close* | ended) shell=/bin/zsh ;; esac
  case "$name" in top* | tabs | split | reopen | recent | past | find | changes | links | usage* | copied | close | waiting) conf=default ;; esac
  case "$name" in colors*) conf=remote ;; esac
  if [ "$name" = notice ]; then conf=quiet; fi
  if [ "$name" = notice-here ]; then conf=alone; fi
  if [ "$name" = ja ]; then conf=config; lang=ja; fi
  if [ "$name" = ended ]; then lang=ja; fi
  if [ "$name" = close-ja ] || [ "$name" = update ]; then conf=default; lang=ja; fi
  if [ "$name" = dark ]; then
    conf=default
    osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
  fi
  # On the hour the mascot says the time for a few seconds (#262), which no shot is for: a launch that could
  # be running then waits until that is over.
  while [ "$(date +%M)" = 59 ] || [ "$(date +%M%S)" -lt 0010 ]; do sleep 1; done
  # Each launch starts at the config's size, not where the last one left its window, and with no closed tabs.
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  rm -rf "$HOME/Library/Caches/com.matuyuhi.upaa/closed-tabs"
  check=
  app=build/upaa.app
  if [ "$name" = update ]; then
    check="-u UPAA_NO_UPDATE_CHECK"
    app="$dir/installed/upaa.app"
    mkdir -p "$dir/installed"
    ditto build/upaa.app "$app"
    defaults write com.matuyuhi.upaa updateCheck.latestTag v99.0.0
    defaults write com.matuyuhi.upaa updateCheck.lastChecked -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
  fi
  # The sessions above, in place of the runner's own Claude Code folder.
  case "$name" in past | waiting) check="CLAUDE_CONFIG_DIR=$claude" ;; esac
  sudo dscl . -create "/Users/$USER" UserShell "$shell"
  env $check SHELL="$shell" ZDOTDIR="$PWD/$dir/zsh" XDG_CONFIG_HOME="$PWD/$dir/$conf" "$app/Contents/MacOS/upaa" -AppleLanguages "($lang)" &
  pid=$!
  swift tests/screens/window.swift "$pid" wait > /dev/null
  sleep 1
  # ended's other tabs open in zsh too, before this.
  [ "$name" = ended ] || sudo dscl . -create "/Users/$USER" UserShell "$login"
  kill -0 "$pid" || { echo "upaa exited during launch ($name)"; exit 1; }
  # How many seconds the screen may still change once a shot's keys are pressed, for shoot.sh to wait out: the
  # tab list, the panels and Claude Code are read every 3 seconds.
  settle=3
  if [ "$name" = top ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "(sleep 2; printf \\\\a; echo done) &"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'tell application "System Events" to keystroke "b" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "t" using command down' || echo "could not press Cmd-B, Cmd-T"
    settle=4
  fi
  if [ "$name" = top-many ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "b" using command down' \
      -e 'delay 1' \
      -e 'repeat 11 times' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 0.5' \
      -e 'end repeat' || echo "could not press Cmd-B, Cmd-T"
    settle=4
  fi
  if [ "$name" = tabs ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "(sleep 2; echo done) &"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 0.5' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "less /etc/shells"' \
      -e 'tell application "System Events" to key code 36' || echo "could not press Cmd-T, run less"
    settle=5
  fi
  if [ "$name" = split ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "d" using command down' || echo "could not press Cmd-T, Cmd-D"
    settle=4
  fi
  if [ "$name" = reopen ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "cd /usr && ls -G"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "w" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "t" using {command down, shift down}' || echo "could not press Cmd-T, Cmd-W, Cmd-Shift-T"
    settle=4
  fi
  if [ "$name" = recent ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to set position of window 1 of (first process whose unix id is $pid) to {$WINDOW_PLACE}" \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "cd /usr"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "w" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "cd /tmp"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "w" using command down' \
      -e 'delay 1' \
      -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu bar item \"File\" of menu bar 1" \
      -e 'delay 1' \
      -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu item \"Recent Tabs\" of menu 1 of menu bar item \"File\" of menu bar 1" \
      || echo "could not close two tabs and open File > Recent Tabs"
  fi
  if [ "$name" = past ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu item \"Open Past Claude Session…\" of menu 1 of menu bar item \"File\" of menu bar 1" \
      || echo "could not open File > Open Past Claude Session"
  fi
  if [ "$name" = find ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "echo upaa finds upaa"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "f" using command down' \
      -e 'delay 0.5' \
      -e 'tell application "System Events" to keystroke "upaa"' || echo "could not press Cmd-F"
  fi
  if [ "$name" = changes ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke \"cd $repo && clear\"" \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "j" using command down' || echo "could not type cd, Cmd-J"
    settle=4
  fi
  if [ "$name" = links ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke \"sh $PWD/tests/screens/links.sh\"" \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "j" using {command down, shift down}' || echo "could not type sh, Shift-Cmd-J"
    settle=5
  fi
  case "$name" in usage*)
    if [ "$name" = usage-top ]; then
      osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
        -e 'tell application "System Events" to keystroke "b" using command down' || echo "could not press Cmd-B"
      sleep 1
    fi
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "j" using {command down, option down}' || echo "could not press Option-Cmd-J"
    # The usage is read in the background when it shows.
    settle=4 ;;
  esac
  case "$name" in colors*)
    rm -f "$dir/colored"
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke \"sh $PWD/$dir/colors.sh\"" \
      -e 'tell application "System Events" to key code 36' || echo "could not type sh"
    reached test -e "$dir/colored" || { echo "the colors script did not end, so an upaa command in it did not return"; exit 1; }
    settle=4 ;;
  esac
  if [ "$name" = copied ]; then
    # The mouth moves for about a second after the copy, and the bubble stays for 8 (bubble_ms in
    # core/src/render/Mascot.zig), so shoot.sh is done in between.
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "printf \\\\033]52\\;c\\;dXBhYQ==\\\\a"' \
      -e 'tell application "System Events" to key code 36' || echo "could not type printf"
  fi
  if [ "$name" = notice-here ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "printf \\\\033]9\\;Tests\\ passed\\\\a"' \
      -e 'tell application "System Events" to key code 36' || echo "could not type printf"
  fi
  if [ "$name" = notice ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "sleep 3; printf \\\\033]9\\;Tests\\ passed\\\\a\\\\033]9\\;4\\;1\\;62\\\\a; sleep 60"' \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 0.5' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "printf \\\\033[6\\ q"' \
      -e 'tell application "System Events" to key code 36' || echo "could not type printf, press Cmd-T"
    settle=6
  fi
  if [ "$name" = ended ]; then
    printf '#!/bin/sh\nsleep 12\n' > "$dir/ended/gradle"
    printf '#!/bin/sh\nsleep 11; exit 1\n' > "$dir/ended/zig"
    chmod +x "$dir/ended/gradle" "$dir/ended/zig"
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke \"$PWD/$dir/ended/gradle\"" \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 0.5' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e "tell application \"System Events\" to keystroke \"$PWD/$dir/ended/zig\"" \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 0.5' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' || echo "could not type the commands, press Cmd-T"
    sudo dscl . -create "/Users/$USER" UserShell "$login"
    settle=14
  fi
  if [ "$name" = waiting ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke \"cd $repo && sh $PWD/$dir/waiting.sh\"" \
      -e 'tell application "System Events" to key code 36' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "t" using command down' \
      -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "a" using {command down, shift down}' ||
      echo "could not type cd, sh, press Cmd-T, Shift-Cmd-A"
    settle=5
  fi
  case "$name" in close*)
    pkill -fx 'sleep 600' || true
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "sleep 600 &"' \
      -e 'tell application "System Events" to key code 36' || echo "could not type sleep"
    reached pgrep -fx 'sleep 600' > /dev/null || echo "zsh did not start the job"
    osascript -e 'tell application "System Events" to keystroke "w" using command down' || echo "could not press Cmd-W"
    # Now and then a run had no sheet two seconds after Cmd-W, with the window still open; why is not known
    # (#323). Without the sheet there is no picture, rather than one of another screen, and a line for the cause.
    sheet() { [ "$(osascript -e "tell application \"System Events\" to exists sheet 1 of window 1 of (first process whose unix id is $pid)")" = true ]; }
    if ! reached sheet; then
      echo "no sheet showed after Cmd-W ($name), so it has no picture; upaa's window, if it still has one: $(swift tests/screens/window.swift "$pid" || true)"
      kill "$pid" 2>/dev/null || true
      wait "$pid" || true
      continue
    fi ;;
  esac
  id="$(swift tests/screens/window.swift "$pid")"
  [ -n "$id" ] || { echo "upaa opened no window ($name)"; exit 1; }
  if [ "$name" = update ] || [ "$name" = clear ] || [ "$name" = usage-top ] || [ "$name" = past ]; then
    bash tests/screens/shoot.sh "$dir/$name.png" "$settle" -x -R "$(swift tests/screens/bounds.swift "$pid")"
  elif [ "$name" = recent ]; then
    # The whole screen if the menu bar or the window is not found.
    bar="$(osascript -e "tell application \"System Events\" to get item 2 of (get size of menu bar 1 of (first process whose unix id is $pid))")" || bar=
    bounds="$(swift tests/screens/bounds.swift "$pid")" || bounds=
    if [ -n "$bar" ] && [ -n "$bounds" ]; then
      IFS=, read -r x y w h <<< "$bounds"
      bash tests/screens/shoot.sh "$dir/$name.png" "$settle" -x -R "0,$bar,$((x + w)),$((y + h - bar))"
    else
      bash tests/screens/shoot.sh "$dir/$name.png" "$settle" -x
    fi
  else
    bash tests/screens/shoot.sh "$dir/$name.png" "$settle" -x -o -l "$id"
  fi
  sips -g pixelWidth -g pixelHeight "$dir/$name.png"; wc -c "$dir/$name.png"
  # The shots that are this one with one more key pressed.
  case "$name" in
    top-many) more=top-panel key='"j" using command down' ;;
    colors) more=colors-top key='"b" using command down' ;;
    notice) more=notice-top key='"b" using command down' ;;
    dark) more=usage-dark key='"j" using {command down, option down}' ;;
    *) more= ;;
  esac
  if [ -n "$more" ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e "tell application \"System Events\" to keystroke $key" || echo "could not press the key for $more"
    settle=4
    bash tests/screens/shoot.sh "$dir/$more.png" "$settle" -x -o -l "$id"
  fi
  if [ "$name" = ended ]; then
    osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
    settle=4
    bash tests/screens/shoot.sh "$dir/ended-dark.png" "$settle" -x -o -l "$id"
    osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'
    # The tabs say so, as VoiceOver reads them, until they are looked at.
    texts() {
      osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e 'set found to ""' \
        -e 'repeat with part in (get entire contents of window 1)' \
        -e 'try' -e 'if role of part is "AXStaticText" then set found to found & (value of part) & linefeed' -e 'end try' \
        -e 'end repeat' -e 'return found' -e 'end tell'
    }
    before="$(texts)"
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "1" using command down' -e 'delay 1' \
      -e 'tell application "System Events" to keystroke "2" using command down' -e 'delay 1'
    after="$(texts)"
    for line in 'gradle 成功 · ' 'zig 失敗 (1) · '; do
      case "$before" in *"$line"*) ;; *) printf 'no tab says "%s":\n%s\n' "$line" "$before"; exit 1 ;; esac
      case "$after" in *"$line"*) printf 'a tab looked at still says "%s":\n%s\n' "$line" "$after"; exit 1 ;; esac
    done
    # And so does upaa wait, whether they were looked at or not.
    ask() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" build/upaa.app/Contents/Resources/bin/upaa "$@"; }
    results="$(for pane in $(ask list | cut -f 1 | head -2); do ask wait --pane "$pane" --result --timeout 10; done)"
    [ "$results" = "$(printf 'succeeded\nfailed 1')" ] || { printf 'upaa wait --result says:\n%s\n' "$results"; exit 1; }
  fi
  if [ "$name" = ja ]; then
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
      -e 'tell application "System Events" to keystroke "," using command down' || echo "could not press Cmd-,"
    sleep 2
    id="$(swift tests/screens/window.swift "$pid")"
    [ -z "$id" ] || screencapture -x -o -l "$id" "$dir/settings-ja.png"
  fi
  kill "$pid"
  wait "$pid" || true
done
