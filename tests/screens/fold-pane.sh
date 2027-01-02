#!/bin/bash
# Shift-Cmd-M beside a Claude Code folds the other pane into a chip at the bottom of the window (#815), which says that its
# command runs and then how it ended. A click on the chip opens the pane again, which had the same size all along, and pulling
# its divider to the edge folds it too. In zsh, which reports its commands. Claude Code and zig are stand-ins.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
# In the picture, so the same on every run.
work=/private/tmp/upaa-fold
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

chip() { at="$(place AXButton description "Folded pane: zig build, $1")"; }
pointer() { swift "$here/pointer.swift" $at "$@"; }
picture() { shoot "$pictures/$1.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"; }
# The size of the pane on the right, folded or not.
size() { upaa list | awk -F '\t' 'END { print $8 }'; }
stop() { echo "wrong: $1"; upaa list || true; screencapture -x "$pictures/fold-failed.png"; exit 1; }

events "$dark_mode true"
follow_shells
mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions" "$work/zsh" "$work/app"
printf '%s\n' 'mascot = false' 'notifications = false' 'remote-control = true' > "$work/config/upaa/config"
printf '%s\n' 'precmd() { eval "$PROMPT_COMMAND"; }' "PS1='%1~ %% '" "PATH=$work/bin:\$PATH" "cd $work/app" > "$work/zsh/.zshrc"
printf '%s\n' '#!/bin/sh' clear "echo '{\"status\":\"idle\",\"cwd\":\"$work/app\"}' > $work/claude/sessions/\$\$.json" \
  "printf '> '" 'exec cat' > "$work/bin/claude"
printf '%s\n' '#!/bin/sh' 'echo Compiling...' "touch $work/started" "$(gate compiled)" 'echo "main.zig:3:5: error: expected u16"' \
  'exit 1' > "$work/bin/zig"
chmod +x "$work/bin/claude" "$work/bin/zig"

sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
defaults delete "$domain" 2>/dev/null || true
UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" ZDOTDIR="$work/zsh" \
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
reached prompted 1 || stop 'the shell showed no prompt'
type_line claude
press 'keystroke "d" using command down'
reached prompted 2 || stop 'the second shell showed no prompt'
type_line 'zig build'
reached test -e "$work/started" || stop 'zig did not start'
before="$(size)"

press 'keystroke "m" using {command down, shift down}'
reached chip 'still running' || stop 'no chip for a command that runs'
picture fold-running
go compiled
reached chip 'failed (1)' || stop 'the chip does not say that the command failed'
picture fold-ended
[ "$(size)" = "$before" ] || stop "the folded pane went from $before to $(size)"

pointer click
reached absent chip 'failed (1)' || stop 'a click on the chip did not open the pane'
[ "$(size)" = "$before" ] || stop "the pane opened at $(size), not $before"
echo 'ok: a pane folded and opened again'

# The divider is in the middle of what the tab list leaves (Chrome.tabPanelWidth), and goes to the window's right edge.
IFS=, read -r x y width height <<< "$(swift tests/screens/bounds.swift "$pid")"
at="$((x + (width + 233) / 2)) $((y + height / 2))"
pointer drag $((x + width - 5)) $((y + height / 2))
reached chip 'failed (1)' || stop 'pulling the divider to the edge did not fold the pane'
echo 'ok: the divider folded a pane'
