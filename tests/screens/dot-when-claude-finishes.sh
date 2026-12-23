#!/bin/bash
# A tab where Claude Code finishes gets no dot while the user looks at it, and gets one in a window behind another, where
# Show Next Waiting Tab goes to it and the dot goes (#514). Claude Code is a stand-in that says the states it is given.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail

here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
work="$(cd "$(mktemp -d)" && pwd -P)"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
. "$here/keys.sh"

mkdir -p "$work/config/upaa" "$work/claude"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
mkfifo "$work/states"
# Open both ways, so that neither end waits for the other.
exec 3<> "$work/states"
cat > "$work/stand-in" <<SH
while read -r state; do printf '\\033]7501;state=%s:app=claude-code\\a' "\$state"; done < "$work/states"
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude"

# Says true or false: whether a window has an element with the role ($1) whose value or description ($2) starts with $3.
has() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with shown in windows' -e 'repeat with candidate in (get entire contents of shown)' \
    -e "if role of candidate is \"$1\" and $2 of candidate starts with \"$3\" then return true" \
    -e 'end repeat' -e 'end repeat' -e 'return false' -e 'end tell' 2>/dev/null
}
row_says() { [ "$(has AXStaticText value "$1")" = true ]; }
dot() { [ "$(has AXImage description 'Claude finished')" = "$1" ]; }
has_two_windows() { [ "$(events "count windows of $process")" = 2 ]; }
stop() {
  echo "wrong: $1. The windows:"
  events "get entire contents of every window of $process" || true
  exit 1
}
# Claude Code works and ends its turn, with upaa in front all the while.
turn() {
  echo working >&3
  reached row_says 'Claude is working' || stop 'the tab does not say that Claude Code works'
  echo idle >&3
  reached row_says 'Claude · ' || stop 'the tab does not say that Claude Code finished'
  [ "$(events "frontmost of $process")" = true ] || stop 'another app came to the front'
}

defaults delete "$domain" 2>/dev/null || true
"$PWD/build/upaa.app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
type_line "sh $work/stand-in"
turn
reached dot false || stop 'the tab looked at has the dot'

press 'keystroke "n" using command down'
reached has_two_windows || stop 'no second window'
turn
reached dot true || stop 'the tab in the window behind has no dot'
press 'keystroke "a" using {command down, shift down}'
reached dot false || stop 'the dot stays after Show Next Waiting Tab'
echo 'ok: only a tab that was not looked at has the dot'
