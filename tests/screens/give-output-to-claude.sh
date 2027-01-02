#!/bin/bash
# The button on the last command's output puts it into the input of the Claude Code in the pane above, and the keyboard with
# it (#702); a long output shows in a box first, from Shift-Cmd-E, where Return gives it, and from Claude Code's pane Escape
# goes back there. What a command that still runs has printed so far goes too. Of two shells, which one's goes is picked in a
# menu with a small map of the panes. In zsh, which reports its commands.
# Claude Code is a stand-in that keeps what is typed into it, and zig one that prints an error. The long one is then read with
# upaa read --last (#728), once the sheet allows it. Also takes the pictures of the button, the boxes, the sheet and the menu.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
# In the picture, so the same on every run.
work=/private/tmp/upaa-output
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
pid=
dark_mode='tell appearance preferences to set dark mode to'
clean() {
  [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  sudo dscl . -create "/Users/$USER" UserShell "$login"
  defaults delete "$domain" 2>/dev/null || true
  events "$dark_mode false" || true
  rm -rf "$work"
}
trap clean EXIT

events "$dark_mode true"
mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions" "$work/zsh" "$work/app"
printf '%s\n' 'mascot = false' 'notifications = false' 'remote-control = true' > "$work/config/upaa/config"
printf '%s\n' 'precmd() { eval "$PROMPT_COMMAND"; }' "PS1='%1~ %% '" "PATH=$work/bin:\$PATH" "cd $work/app" > "$work/zsh/.zshrc"
# The stand-in asks for pastes to be marked, reads the keys as they come and shows them, as Claude Code does.
cat > "$work/bin/claude" <<SH
#!/bin/sh
clear
echo '{"status":"idle","cwd":"$work/app"}' > "$work/claude/sessions/\$\$.json"
printf '\\033[?2004h> '
stty -icanon -echo
exec tee "$work/typed"
SH
cat > "$work/output" <<'TEXT'
src/Session.zig:412:24: error: expected 'u16'
    const rows = self.count();
                 ^~~~~~~~~~~~
src/Session.zig:98:20: note: 'usize' is here
    fn count(self: *Self) usize {
                          ^~~~~
Build Summary: 3/5 steps succeeded; 1 failed
test: error: 1 compilation error
TEXT
# With an argument, that many lines instead.
printf '%s\n' '#!/bin/sh' "if [ \$# = 2 ]; then seq -f 'line %g' 1 \$2; else cat $work/output; fi" 'exit 1' > "$work/bin/zig"
chmod +x "$work/bin/claude" "$work/bin/zig"

button() { at="$(place AXButton description 'Ask Claude About Last Output')"; }
no_button() { absent button; }
give() { place AXButton name Give > /dev/null; }
# $at is the place found last.
pointer() { swift "$here/pointer.swift" $at "$@"; }
# Whether what was typed into the stand-in ends with this.
typed() { [[ "$(cat "$work/typed" 2>/dev/null; echo .)" = *"$1." ]]; }
# With a second argument, that many seconds are given to what still moves.
picture() { shoot "$pictures/$1.png" "${2:-1}" -x -o -l "$(swift tests/screens/window.swift "$pid")"; }
stop() { echo "wrong: $1"; cat -v "$work/typed" | tail -n 5 || true; screencapture -x "$pictures/output-failed.png"; exit 1; }

sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
defaults delete "$domain" 2>/dev/null || true
follow_shells
UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" ZDOTDIR="$work/zsh" \
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
reached prompted 1 || stop 'the shell showed no prompt'
type_line claude
reached test -e "$work/typed" || stop 'the stand-in did not start'
press 'keystroke "d" using {command down, shift down}'
reached prompted 2 || stop 'the shell below showed no prompt'
type_line 'zig build'
reached prompted 3 || stop 'zig did not end'

# In the lower half of the window, on the output's first lines, to the right of the tab list.
IFS=, read -r x y width height <<< "$(swift tests/screens/bounds.swift "$pid")"
at="$((x + width * 2 / 3)) $((y + height / 2 + 90))"
pointer
reached button || stop 'no button on the output under the pointer'
pointer
picture output-button
pointer click
output="$(cat "$work/output")"
heading=$'\e[200~`zig build` (exit 1): \e[201~'
reached typed "$heading"$'\e[200~'"$output"$'\n\e[201~' || stop 'the output did not come as it should'
events 'keystroke "why"'
reached typed $'\e[201~why' || stop 'the keyboard is not in Claude Code'
picture output-given

# From the shell again, with an output longer than the pane.
press 'key code 125 using {command down, option down}'
type_line 'zig build 1840'
reached prompted 4 || stop 'zig did not end again'
events 'keystroke "e" using {command down, shift down}'
reached give || stop 'no box for a long output'
picture output-box
events 'key code 36'
reached typed $'line 1839\nline 1840\n\e[201~' || stop 'the long output did not come'
[ "$(grep -c '^line' "$work/typed")" = 199 ] || stop "not the last 200 lines came"
reached absent give || stop 'the box stayed'
# From Claude Code, which has the keyboard now.
events 'keystroke "e" using {command down, shift down}'
reached give || stop "no box from Claude Code's pane"
picture output-asked
events 'key code 53'
reached absent give || stop 'the box stayed after Escape'
events 'keystroke "again"'
reached typed $'\e[201~again' || stop 'the keyboard is not back in Claude Code'
echo 'ok: the output went into Claude Code'

# The pane whose shell runs nothing.
upaa read --last --pane "$(upaa list | awk -F '\t' '$6 == "-" { print $1 }')" > "$work/last" &
reading=$!
reached has_sheet || stop 'upaa read --last did not ask'
texts="$(reached events "get value of static texts of sheet 1 of window 1 of $process")"
[[ "$texts" = *'`zig build 1840` (exit 1)'*'(lines: 200)'* ]] || stop "the question does not say what goes: $texts"
picture output-read 2
events "click button \"Allow\" of sheet 1 of window 1 of $process"
wait "$reading" || stop 'upaa read --last failed'
[ "$(cat "$work/last")" = "$(echo '`zig build 1840` (exit 1), last 200 of 1840 lines:'; seq -f 'line %g' 1641 1840)" ] || stop "upaa read --last gave $(head -n 3 "$work/last")"
echo 'ok: upaa read --last gave the end of the output'

# While a command still runs (#809): what it had printed when the box opened, and not what came since.
press 'key code 125 using {command down, option down}'
type_line "zig build 1840; touch ran; $(gate on); zig build 3"
reached test -e "$work/app/ran" || stop 'zig did not print while its line goes on'
events 'keystroke "e" using {command down, shift down}'
reached give || stop 'no box while the command runs'
picture output-running
go on
reached prompted 5 || stop 'the line did not end'
events 'key code 36'
reached typed $'line 1839\nline 1840\n\e[201~' || stop 'not what was printed so far came'
grep -q '(still running): ' "$work/typed" || stop 'the heading does not say that it runs'
reached absent give || stop 'the box stayed after the command'
echo 'ok: what a running command had printed went into Claude Code'

# A second shell beside the first, with the same command.
press 'key code 125 using {command down, option down}' 'keystroke "d" using command down'
reached prompted 6 || stop 'the second shell showed no prompt'
type_line 'zig build 1840'
reached prompted 7 || stop 'zig did not end in the second shell'
press 'key code 126 using {command down, option down}' 'keystroke "e" using {command down, shift down}'
# System Events does not say when a menu is open. It is a window of its own, so the picture is of the screen.
shoot "$pictures/output-menu.png" 2 -x -R "$(swift tests/screens/bounds.swift "$pid")"
events 'key code 125'
events 'key code 36'
reached give || stop 'the menu gave no output'
echo 'ok: the output was picked in the menu'
# Temporary: the picture in the log.
sips -Z 1100 -s format jpeg "$pictures/output-running.png" --out /tmp/running.jpg > /dev/null
echo PICTURE-BEGIN; base64 -b 200 -i /tmp/running.jpg; echo PICTURE-END
