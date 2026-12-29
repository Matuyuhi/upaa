#!/bin/bash
# A text dragged from another app goes into the pane it is dropped on, without a Return (#735). When it could run a command,
# upaa comes to the front and asks first, as for a paste, and goes on meanwhile: Cancel types nothing, and Paste types it.
# What else can be dropped, such as links and files, is in TerminalViewDropTests.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

here="$PWD/$(dirname "$0")"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid= source=
trap 'for id in $pid $source; do kill "$id" 2>/dev/null || true; done
  defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"

stop() { echo "wrong: $1"; exit 1; }
got() { [ "$(cat -v "$work/got")" = "$1" ]; }
asks() { [ "$(events "exists (first window of $process whose subrole is \"AXDialog\")" 2>/dev/null)" = true ]; }
answers() { events "click button \"$1\" of (first window of $process whose subrole is \"AXDialog\")" > /dev/null; }
# The pane is on the left of the other app's window, and the drag goes from the middle of that into the pane.
beside() {
  events "set position of window 1 of $process to {40, 40}" > /dev/null &&
    events "set size of window 1 of $process to {560, 400}" > /dev/null
}
drop() { printf "$1" > "$work/text"; swift "$here/pointer.swift" 720 160 drag 440 240; }

start -ApplePersistenceIgnoreState YES
# A program that writes down what it gets, and does not ask for pastes to be marked.
type_line "stty raw -echo; cat > $work/got"
reached test -e "$work/got" || stop 'the program in the pane did not start'
reached beside || stop 'the window did not move'
# By its path, without the limit of swift in keys.sh, as it stays until it is killed.
/usr/bin/swift "$here/drag-source.swift" 660 100 "$work/text" > "$work/source" &
source=$!
reached grep -q ready "$work/source" || reached grep -q ready "$work/source" || stop 'the other app did not start'

drop 'two words'
reached got 'two words' || stop "the pane got '$(cat -v "$work/got")'"
drop 'one\ntwo\n'
reached asks || stop 'upaa did not ask before a text with line breaks'
reached in_front || stop 'upaa did not come to the front to ask'
upaa list > "$work/list" &
reached test -s "$work/list" || stop 'upaa stands still while it asks'
got 'two words' || stop "before the answer the pane got '$(cat -v "$work/got")'"
answers Cancel
reached absent asks || stop 'the question did not close'
drop 'one\ntwo\n'
reached asks || stop 'upaa did not ask again'
answers Paste
reached got 'two wordsone^Mtwo^M' || stop "after Cancel and then Paste the pane got '$(cat -v "$work/got")'"
echo 'ok: the text dropped went into the pane, and upaa asked before the one with line breaks'
