#!/bin/bash
# Before a text is typed into a pane, upaa asks and shows the text's lines in a box. Cmd-V with a text that may run
# commands asks (#506), where End shows the last line (#526) and Return pastes it. So does upaa send (#525), where Return
# denies it. What Cmd-V sends without asking comes last: a copied file's path, and an empty paste for an image (#627).
# Fails if a question does not show, if End does not scroll the box, if something ran before the answer or
# without a yes, if the paste did not run after it, or if a program gets something else for the file or the image.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures. The account's shell is the runner's bash, which takes a paste as if it were typed: upaa does not ask in a
# shell that takes it as one text.
set -euo pipefail

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
# In the picture, so the same on every run.
ran=/tmp/upaa-pasted
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete com.matuyuhi.upaa 2>/dev/null || true; rm -rf "$work" "$ran"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
rm -f "$ran"

. "$(dirname "$0")/keys.sh"
in_front() { [ "$(events "get frontmost of $process" 2>/dev/null)" = true ]; }
asks() { [ "$(events "exists $question" 2>/dev/null)" = true ]; }
# 0.0 at the first line, 1.0 at the last one.
at_the_end() { [ "$(events "get value of scroll bar 1 of $question" 2>/dev/null)" = 1.0 ]; }

# Without a window that macOS kept from an earlier step, whose size send.png would have (#594).
UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work" "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' \
  -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
question="(first window of $process whose subrole is \"AXDialog\")"
reached has_window || { echo 'upaa showed no window'; exit 1; }

# More rows than the box shows, with a line that wraps, characters that show nothing (U+200B and ESC) and no line break
# at the end.
text="$(printf '%s\n' "touch $ran" 'export NODE_ENV=production' \
  ': curl -fsSL https://example.com/releases/v2.4.0/tool-macos-arm64.tar.gz -o /tmp/tool.tar.gz' \
  'echo git\0342\0200\0213 status' 'echo "\0033[31mNG\0033[0m"' 'cd /tmp' 'ls -d .' 'echo 8' 'echo 9' 'echo 10' 'echo 11')"
printf '%b' "$text" | LC_CTYPE=UTF-8 pbcopy
events "set frontmost of $process to true"
reached in_front || { echo 'upaa did not come to the front'; exit 1; }
events 'keystroke "v" using command down'
reached asks || { echo 'upaa did not ask before the paste'; exit 1; }
frame="$(events "get {position, size} of $question")"
bash tests/screens/shoot.sh "$pictures/paste.png" 2 -x -R "${frame// /}"
[ ! -e "$ran" ] || { echo 'the text ran before the answer'; exit 1; }
in_front || { echo 'upaa is no longer in front'; exit 1; }
events 'key code 119'
reached at_the_end || { echo 'End did not scroll the box'; exit 1; }
events 'key code 36'
reached test -e "$ran" || { echo 'Return did not paste the text'; exit 1; }
echo 'ok: upaa asked, and Return pasted the text'

# 34 lines more than the question shows, so the line below the box says that --enter presses Return after them (#561).
rm -f "$ran"
text="$(printf 'cd /tmp\ntouch %s' "$ran"; printf '\necho %s' $(seq 3 234))"
upaa send --pane "$(upaa list | cut -f 1)" --enter "$text" 2> "$work/answer" &
sending=$!
reached has_sheet || { echo 'upaa send did not ask'; exit 1; }
texts="$(events "get value of static texts of sheet 1 of window 1 of $process")"
[[ "$texts" = *$'\t1\tcd /tmp'*'^J'*$'\t2\ttouch '"$ran"*'^J'* && "$texts" = *'Lines not shown: 34. Then presses Return.'* ]] ||
  { echo "the question of upaa send does not show the lines: $texts"; exit 1; }
bash tests/screens/shoot.sh "$pictures/send.png" 2 -x -o -l "$(swift tests/screens/window.swift "$pid")"
in_front || { echo 'upaa is no longer in front'; exit 1; }
events 'key code 36'
if wait "$sending" || [ -e "$ran" ]; then echo 'Return did not deny upaa send'; exit 1; fi
echo "ok: upaa send showed the lines, and Return denied it: $(cat "$work/answer")"

# A program in bracketed paste mode, as Claude Code is, that writes down what it gets.
printf '%s\n' 'stty raw -echo' "printf '\\033[?2004h'" "echo > '$work/ready'" "exec cat > '$work/pasted'" > "$work/reader"
image="$PWD/tests/snapshots/styles.png"
copied="$work/two words.png"
cp "$image" "$copied"
got() { [ "$(cat "$work/pasted")" = "$1" ]; }
# After the last line of the first paste, which still waits for its Return.
type_line "; sh $work/reader"
reached test -e "$work/ready" || { echo 'the program for the pastes did not start'; exit 1; }
# A file copied by osascript is sometimes not on the clipboard, which stays empty, though osascript says nothing (#ISSUE).
copy_file() {
  osascript -e "set the clipboard to POSIX file \"$copied\""
  [[ "$(osascript -e 'POSIX path of (the clipboard as «class furl»)' 2>/dev/null)" = *"/${copied##*/}" ]]
}
reached copy_file || { echo 'osascript did not put the file on the clipboard, so Cmd-V was not tried'; exit 1; }
press 'keystroke "v" using command down'
file=$'\e[200~'"$work/two\\ words.png"$'\e[201~'
reached got "$file" || { echo "Cmd-V with a file gave $(cat -v "$work/pasted")"; exit 1; }
osascript -e "set the clipboard to (read POSIX file \"$image\" as «class PNGf»)"
press 'keystroke "v" using command down'
reached got "$file"$'\e[200~\e[201~' || { echo "Cmd-V with an image gave $(cat -v "$work/pasted")"; exit 1; }
echo 'ok: Cmd-V gave the path of a file, and an empty paste for an image'
