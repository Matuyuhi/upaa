#!/bin/bash
# Open the real window and photograph it, without and with a config file. The file has two lines upaa cannot read,
# for the footer and Settings to show. Only a launch failure, a crash, a missing window, a key or a menu that could not be
# pressed, an upaa command that does not return (#387) or a tab, or upaa wait, that does not say how a command ended (#496)
# fails here; screenshots-comment compares the pictures with main's.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"
trap 'echo "stopped at the shot $name: $BASH_COMMAND"' ERR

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
# (none if empty), how many hours ago it was used, and what Claude said in it.
past() {
  file="$sessions/$1.jsonl"
  title='{"type":"ai-title","aiTitle":"%s","sessionId":"%s"}\n'
  printf '{"type":"user","cwd":"%s","sessionId":"%s","message":{"role":"user","content":"%s"}}\n' "$repo" "$1" "$2" > "$file"
  printf "$title" "$3" "$1" >> "$file"
  if [ -n "$4" ]; then
    printf '{"type":"custom-title","customTitle":"%s","sessionId":"%s"}\n' "$4" "$1" >> "$file"
    printf "$title" "$3" "$1" >> "$file"
  fi
  hours="$5"
  shift 5
  for reply; do
    printf '{"message":{"role":"assistant","content":[{"type":"text","text":"%s"}]},"type":"assistant"}\n' "$reply" >> "$file"
  done
  touch -t "$(date -v-"$hours"H +%Y%m%d%H%M)" "$file"
}
past 11111111-1111-4111-8111-111111111111 'Fix the build' 'Fix the release build' 'Release checklist' 1
past 22222222-2222-4222-8222-222222222222 'Tidy the docs' 'Tidy the docs' '' 2 \
  'Two pages had the same list of keys, so I kept the one in the README.' 'The list is sorted now.'
mkdir -p "$sessions/22222222-2222-4222-8222-222222222222"
echo '{"customTitle":"Docs for 1.0"}' > "$sessions/22222222-2222-4222-8222-222222222222/custom-title.json"
past 33333333-3333-4333-8333-333333333333 'Look at the tab list' 'Tab list spacing' '' 3
# For the past-open shot: a stand-in Claude Code with the second of them.
mkdir -p "$claude/sessions"
cat > "$dir/open.sh" <<SH
clear
printf '\033]0;Docs in a tab\a'
echo '{"status":"idle","sessionId":"22222222-2222-4222-8222-222222222222","cwd":"$repo"}' > "$claude/sessions/\$\$.json"
exec sleep 600
SH
# For the waiting shot: a stand-in Claude Code with a long title that waits for a permission, as Claude Code marks
# it in its status file per process and says it (OSC 7501, with its line "Run zig build test?" in base64), and
# then stays in the foreground.
cat > "$dir/waiting.sh" <<SH
clear
printf '\033]0;Fix the redirect after login that happens twice, and add a test for it\a'
printf '\033]7501;state=blocked:kind=permission:app=claude-code:msg=UnVuIHppZyBidWlsZCB0ZXN0Pw==\a'
echo '{"status":"waiting","waitingFor":"permission prompt"}' > "$claude/sessions/\$\$.json"
exec sleep 600
SH
# For the colors shots: this tab with a blue background, then four more after it: one with a red name, one green
# in both, one with no color and one orange, and this tab shown again. Its pane has emoji of several characters, each with
# the next text right after it (#698).
cat > "$dir/colors.sh" <<SH
u="$PWD/build/upaa.app/Contents/Resources/bin/upaa"
clear
echo '👨‍👩‍👧 family, 👍🏽 thumb, 🇯🇵 flag, ⚠️ sign, ❤️ heart, ✅ ❌ 🟢 🔴'
"\$u" color --background blue
a=\$("\$u" new-tab) && "\$u" color --pane "\$a" --text red
b=\$("\$u" new-tab --pane "\$a") && "\$u" color --pane "\$b" --text green --background green
c=\$("\$u" new-tab --pane "\$b")
d=\$("\$u" new-tab --pane "\$c") && "\$u" color --pane "\$d" --background orange
"\$u" focus
SH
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
  # past: no config file, with File > Open Past Claude Session showing the sessions above. Then past-words, with a word
  # typed that two of the names have and what was said in the third (#701). Then past-open, with the third open in the
  # first window and chosen from a second, where Return goes to it (#734).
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
  # Each launch starts at the config's size, not where the last one left its window or with the two of the past shot, and
  # with no closed tabs.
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
  follow_shells
  env $check SHELL="$shell" ZDOTDIR="$PWD/$dir/zsh" XDG_CONFIG_HOME="$PWD/$dir/$conf" "$app/Contents/MacOS/upaa" -AppleLanguages "($lang)" \
    -ApplePersistenceIgnoreState YES &
  pid=$!
  process="(first process whose unix id is $pid)"
  swift tests/screens/window.swift "$pid" wait > /dev/null
  reached prompted 1
  # ended's other tabs open in zsh too, before this.
  [ "$name" = ended ] || sudo dscl . -create "/Users/$USER" UserShell "$login"
  kill -0 "$pid" || { echo "upaa exited during launch ($name)"; exit 1; }
  # How many seconds the screen may still change from here, for shoot.sh to wait out. upaa reads the shells' folders and
  # programs, for the tab list, every 3 seconds (TabbedWindow.readInterval). What the panels and Claude Code show takes
  # longer, as it is read in the background.
  settle=3
  case "$name" in
    top)
      type_line "($(gate hidden); printf \\\\\\\\a; echo done) &"
      reached prompted 2
      press 'keystroke "b" using command down'
      press 'keystroke "t" using command down'
      reached prompted 3
      go hidden ;;
    top-many)
      press 'keystroke "b" using command down'
      # A tab left before its shell has started gets the dot for new output.
      for tabs in $(seq 2 12); do
        press 'keystroke "t" using command down'
        reached prompted "$tabs"
      done ;;
    tabs)
      type_line "($(gate hidden); echo done) &"
      reached prompted 2
      press 'keystroke "t" using command down'
      reached prompted 3
      type_line 'less /etc/shells'
      reached pgrep -x less > /dev/null
      go hidden ;;
    split)
      press 'keystroke "t" using command down'
      reached prompted 2
      press 'keystroke "d" using command down'
      reached prompted 3 ;;
    reopen)
      press 'keystroke "t" using command down'
      reached prompted 2
      type_line 'cd /usr && ls -G'
      reached prompted 3
      press 'keystroke "w" using command down'
      press 'keystroke "t" using {command down, shift down}'
      reached prompted 4 ;;
    recent)
      reached events "set position of window 1 of $process to {$WINDOW_PLACE}"
      press 'keystroke "t" using command down'
      reached prompted 2
      type_line 'cd /usr'
      reached prompted 3
      press 'keystroke "w" using command down'
      press 'keystroke "t" using command down'
      reached prompted 4
      type_line 'cd /tmp'
      reached prompted 5
      press 'keystroke "w" using command down'
      # Once in some 600 runs System Events did not find the menu bar right after the tab closed, so it is asked again. It
      # does not say when a menu is open.
      file="menu bar item \"File\" of menu bar 1 of $process"
      reached events "click $file"
      sleep 1
      reached events "click menu item \"Recent Tabs\" of menu 1 of $file" ;;
    past)
      past_sessions="click menu item \"Open Past Claude Session…\" of menu 1 of menu bar item \"File\" of menu bar 1 of $process"
      press "$past_sessions" ;;
    find)
      type_line 'echo upaa finds upaa'
      reached prompted 2
      press 'keystroke "f" using command down' 'keystroke "upaa"' ;;
    changes)
      type_line "cd $repo && clear"
      reached prompted 2
      press 'keystroke "j" using command down'
      settle=4 ;;
    links)
      type_line "sh $PWD/tests/screens/links.sh"
      reached prompted 2
      press 'keystroke "j" using {command down, shift down}'
      settle=5 ;;
    usage*)
      if [ "$name" = usage-top ]; then
        press 'keystroke "b" using command down'
        # The button in the toolbar, which the popover opens from, moves meanwhile.
        sleep 1
      fi
      press 'keystroke "j" using {command down, option down}'
      settle=4 ;;
    colors*)
      type_line "sh $PWD/$dir/colors.sh"
      # One of each new tab, and the next one here.
      reached prompted 6 || { echo "the colors script did not end, so an upaa command in it did not return"; exit 1; } ;;
    copied)
      # The mouth moves for about a second after the copy, and the bubble stays for 8 (bubble_ms in
      # core/src/render/Mascot.zig), so shoot.sh is done in between.
      type_line 'printf \\\\033]52\\;c\\;dXBhYQ==\\\\a' ;;
    notice-here) type_line 'printf \\\\033]9\\;Tests\\ passed\\\\a' ;;
    notice)
      type_line "$(gate hidden); "'printf \\\\033]9\\;Tests\\ passed\\\\a\\\\033]9\\;4\\;1\\;62\\\\a; sleep 60'
      press 'keystroke "t" using command down'
      reached prompted 2
      type_line 'printf \\\\033[6\\ q'
      reached prompted 3
      go hidden ;;
    ended)
      printf '#!/bin/sh\nsleep 12\n' > "$dir/ended/gradle"
      printf '#!/bin/sh\nsleep 11; exit 1\n' > "$dir/ended/zig"
      chmod +x "$dir/ended/gradle" "$dir/ended/zig"
      type_line "$PWD/$dir/ended/gradle"
      press 'keystroke "t" using command down'
      reached prompted 2
      type_line "$PWD/$dir/ended/zig"
      press 'keystroke "t" using command down'
      reached prompted 3
      sudo dscl . -create "/Users/$USER" UserShell "$login"
      # Both commands are over.
      reached prompted 5 ;;
    waiting)
      type_line "cd $repo && sh $PWD/$dir/waiting.sh"
      reached grep -qrs waiting "$claude/sessions"
      press 'keystroke "t" using command down'
      reached prompted 2
      press 'keystroke "a" using {command down, shift down}'
      settle=5 ;;
    close*)
      pkill -fx 'sleep 600' || true
      type_line 'sleep 600 &'
      reached pgrep -fx 'sleep 600' > /dev/null
      press 'keystroke "w" using command down'
      # Now and then a run had no sheet two seconds after Cmd-W, with the window still open; why is not known
      # (#323). Without the sheet there is no picture, rather than one of another screen, and a line for the cause.
      if ! reached has_sheet; then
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
    bar="$(events "get item 2 of (get size of menu bar 1 of $process)")" || bar=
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
    press "keystroke $key"
    settle=4
    bash tests/screens/shoot.sh "$dir/$more.png" "$settle" -x -o -l "$id"
  fi
  if [ "$name" = past ]; then
    press 'keystroke "list"'
    bash tests/screens/shoot.sh "$dir/past-words.png" "$settle" -x -R "$(swift tests/screens/bounds.swift "$pid")"
    press 'key code 53'
    reached absent has_sheet
    type_line "sh $PWD/$dir/open.sh"
    reached grep -qrs idle "$claude/sessions"
    press 'keystroke "n" using command down'
    reached prompted 2
    press "$past_sessions"
    reached has_sheet
    press 'keystroke "list"'
    # Down stops at the last row, which comes a moment after the names.
    chooses_the_open_one() {
      press 'key code 125'
      [ "$(events "exists button \"Go to Tab\" of sheet 1 of window 1 of $process")" = true ]
    }
    reached chooses_the_open_one
    bash tests/screens/shoot.sh "$dir/past-open.png" "$settle" -x -R "$(swift tests/screens/bounds.swift "$pid")"
    press 'key code 36'
    in_its_tab() { [ "$(events "name of (value of attribute \"AXFocusedWindow\" of $process)")" = 'Docs in a tab' ]; }
    reached in_its_tab
    # Nor does the window with the list take the keyboard back once its sheet is gone, which nothing tells the end of.
    sleep 1
    in_its_tab || { echo 'the window with the list has the keyboard again'; exit 1; }
    ! prompted 3 || { echo 'a session open in a tab opened in one more'; exit 1; }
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
    says() { case "$shown" in *"$1"*) ;; *) return 1 ;; esac; }
    # Texts that could not be read are no sign that the words are gone.
    says_how() { shown="$(texts)" || return 0; says 'gradle 成功 · ' || says 'zig 失敗 (1) · '; }
    shown="$(reached texts)"
    says 'gradle 成功 · ' && says 'zig 失敗 (1) · ' || { printf 'a tab does not say how its command ended:\n%s\n' "$shown"; exit 1; }
    press 'keystroke "1" using command down'
    press 'keystroke "2" using command down'
    reached absent says_how || { printf 'a tab looked at still says how its command ended:\n%s\n' "$shown"; exit 1; }
    # And so does upaa wait, whether they were looked at or not.
    results="$(for pane in $(upaa list | cut -f 1 | head -2); do upaa wait --pane "$pane" --result --timeout 10; done)"
    [ "$results" = "$(printf 'succeeded\nfailed 1')" ] || { printf 'upaa wait --result says:\n%s\n' "$results"; exit 1; }
  fi
  if [ "$name" = ja ]; then
    press 'keystroke "," using command down'
    # Settings is in front once another window is.
    opened() { settings="$(swift tests/screens/window.swift "$pid")" && [ "$settings" != "$id" ]; }
    reached opened
    bash tests/screens/shoot.sh "$dir/settings-ja.png" 0 -x -o -l "$settings"
  fi
  kill "$pid"
  wait "$pid" || true
done
