#!/bin/bash
# TEMPORARY (#684).
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
folder="$HOME/upaa check"
pid=
stop() { echo "stopped: $1"; exit 1; }
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$folder"' EXIT
mkdir -p "$work/upaa" "$folder"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
echo one > "$folder/two words.txt"
echo two > "$folder/日本語.txt"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
start -ApplePersistenceIgnoreState YES
cp .github/tmp-mac/read.py "$work/read.py"
type_line "python3 $work/read.py $work"
reached test -e "$work/ready" || stop 'the reader did not start'

clear_clipboard() { osascript -e 'use framework "AppKit"' -e "current application's NSPasteboard's generalPasteboard()'s clearContents()" > /dev/null; }
has_kinds() { ! osascript .github/tmp-mac/kinds.applescript | grep -q '^kinds: $'; }
finder_in_front() { [ "$(events 'frontmost of process "Finder"')" = true ]; }
# Copies in Finder: the file $1, or all in the folder without one.
finder_copy() {
  clear_clipboard
  if [ $# -gt 0 ]; then open -R "$1"; else open "$folder"; fi
  reached finder_in_front || return 1
  sleep 2
  [ $# -gt 0 ] || events 'keystroke "a" using command down'
  events 'keystroke "c" using command down'
  reached has_kinds
}
show() {
  echo "== $1"
  osascript .github/tmp-mac/kinds.applescript
  rm -f "$work/osc52" "$work/paste"
  events "set frontmost of $process to true"; reached in_front
  touch "$work/ask"
  if reached has_sheet; then
    echo "question: $(events "get value of static texts of sheet 1 of window 1 of $process")"
    events "click button \"Let It Read\" of sheet 1 of window 1 of $process" > /dev/null
  else
    echo 'question: none'
  fi
  reached test -e "$work/osc52" && cat "$work/osc52" && echo
  press 'keystroke "v" using command down'
  reached test -e "$work/paste" && cat "$work/paste" && echo
}
finder_copy "$folder/two words.txt" && show 'one file from Finder'
finder_copy "$folder/日本語.txt" && show 'one Japanese file from Finder'
finder_copy && show 'both files from Finder'
osascript -e "set the clipboard to POSIX file \"$folder/two words.txt\""; show 'a file from osascript'
printf words | pbcopy; show 'a text'
exit 0
