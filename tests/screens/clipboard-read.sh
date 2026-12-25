#!/bin/bash
# A program that asks for the clipboard (OSC 52) gets a copied file as its path, as Cmd-V pastes it, whether it was copied in
# Finder, which gives its name as the text, or by AppleScript, which gives no text (#684). upaa asks each time, showing what
# the program would get.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
# Finder and the shell name a file here the same way, unlike one in the temporary folder, which is behind a link.
folder="$HOME/upaa copies"
failed=
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$folder"' EXIT

mkdir -p "$work/upaa" "$folder"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
touch "$folder/two words.txt" "$folder/other.txt"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
stop() { echo "$1"; exit 1; }

# A program that asks for the clipboard once for each file ask-1, ask-2 and ask-3, and writes down what it gets.
printf '%s\n' 'stty raw -echo' \
  "(for n in 1 2 3; do until test -e '$work/ask-'\$n; do sleep 0.1; done; printf '\\033]52;c;?\\007'; done) &" \
  "echo > '$work/ready'" "exec cat > '$work/got'" > "$work/reader"
# The text of the last answer: ESC ] 52 ; c ; base64, and BEL or ESC \.
answer() { tr '\033' '\n' < "$work/got" | grep '^]52;c;' | tail -n 1 | cut -d ';' -f 3 | tr -d '\007' | base64 -d; }
answers() { tr '\033' '\n' < "$work/got" | grep -c '^]52;c;'; }
answered() { [ "$(answers)" = "$1" ]; }
no_sheet() { ! has_sheet; }
# Lets the program read the clipboard for the $1st time, which holds $2. It should get $3, or $4.
ask() {
  events "set frontmost of $process to true"
  reached in_front || stop 'upaa did not come to the front'
  touch "$work/ask-$1"
  if reached has_sheet; then
    local question
    question="$(events "get value of static texts of sheet 1 of window 1 of $process")"
    [[ "$question" = *"$3"* || "$question" = *"$4"* ]] || { echo "wrong: with $2 the question shows '$question'"; failed=1; }
    events "click button \"Let It Read\" of sheet 1 of window 1 of $process" > /dev/null
  else
    echo "wrong: with $2 upaa did not ask"
    failed=1
  fi
  reached answered "$1" || stop "with $2 the program got no answer"
  if [ "$(answer)" = "$3" ] || [ "$(answer)" = "$4" ]; then echo "ok: $2"; else echo "wrong: with $2 the program got '$(answer)'"; failed=1; fi
  reached no_sheet || stop 'the question stayed'
}
finder() { process='process "Finder"' press "$@"; }
# Each try copies again: Finder shows the folder and selects the file a moment after it comes to the front.
copied_one() { finder 'keystroke "c" using command down'; [ "$(pbpaste)" = 'two words.txt' ]; }
copied_both() {
  finder 'keystroke "a" using command down' 'keystroke "c" using command down'
  [[ "$(pbpaste)" = *'two words.txt'* && "$(pbpaste)" = *other.txt* ]]
}
# As in typed-text.sh, osascript may leave the clipboard empty without a word (#656).
copied_by_script() {
  osascript -e "set the clipboard to POSIX file \"$folder/two words.txt\""
  [ -z "$(pbpaste)" ] && [ "$(osascript -e 'POSIX path of (the clipboard as «class furl»)' 2>/dev/null)" = "$folder/two words.txt" ]
}

start -ApplePersistenceIgnoreState YES
type_line "sh $work/reader"
reached test -e "$work/ready" || stop 'the program that asks did not start'

one="$HOME/upaa\\ copies/two\\ words.txt"
other="$HOME/upaa\\ copies/other.txt"
: | pbcopy
open -R "$folder/two words.txt"
reached copied_one || stop 'Finder did not copy the file'
ask 1 'a file copied in Finder' "$one" "$one"
reached copied_both || stop 'Finder did not copy both files'
ask 2 'two files copied in Finder' "$one $other" "$other $one"
finder 'keystroke "w" using command down'
reached copied_by_script || stop 'osascript did not put the file on the clipboard'
ask 3 'a file copied by AppleScript' "$one" "$one"
[ -z "$failed" ]
