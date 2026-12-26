#!/bin/bash
# A program that asks for the clipboard (OSC 52) gets a file copied in Finder as its path, as Cmd-V pastes it, and not as its
# name, which Finder gives as the text (#684). upaa asks first, showing what the program would get. The other kinds of
# copies are in NSPasteboardPastedTextTests.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
# Finder and the shell name a file here the same way, unlike one in the temporary folder, which is behind a link.
folder="$HOME/upaa copies"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$folder"' EXIT

mkdir -p "$work/upaa" "$folder"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
touch "$folder/two words.txt"
path="$HOME/upaa\\ copies/two\\ words.txt"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
stop() { echo "$1"; exit 1; }

# Each try copies again: Finder selects the file a moment after it comes to the front.
finder() { process='process "Finder"' press "$@"; }
copied() { finder 'keystroke "c" using command down'; [ "$(pbpaste)" = 'two words.txt' ]; }
: | pbcopy
open -R "$folder/two words.txt"
reached copied || stop 'Finder did not copy the file'
finder 'keystroke "w" using command down'

# A program that asks for the clipboard and writes down what it gets.
printf '%s\n' 'stty raw -echo' "printf '\\033]52;c;?\\007'" "exec cat > '$work/got'" > "$work/asker"
# The text of the answer: ESC ] 52 ; c ; base64, and BEL or ESC \.
answer() { tr '\033' '\n' < "$work/got" | grep '^]52;c;' | cut -d ';' -f 3 | tr -d '\007' | base64 -d; }
got_path() { [ "$(answer)" = "$path" ]; }
start -ApplePersistenceIgnoreState YES
type_line "sh $work/asker"
reached has_sheet || stop 'upaa did not ask'
question="$(reached events "get value of static texts of sheet 1 of window 1 of $process")"
[[ "$question" = *"$path"* ]] || stop "the question does not show the path: $question"
events "click button \"Let It Read\" of sheet 1 of window 1 of $process" > /dev/null
reached got_path || stop "the program got '$(answer)'"
echo 'ok: upaa asked, and the program got the path of the file'
