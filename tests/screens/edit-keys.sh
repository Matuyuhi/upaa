#!/bin/bash
# In a text field, the find bar's, Cmd-X cuts the text, Cmd-Z brings it back and Shift-Cmd-Z cuts it again (#629). In a pane
# they do nothing: what is typed there stays, and so does the text of the find bar left before. Edit > Paste is off in a pane
# while the clipboard has nothing to paste (#648), and Edit > Copy while nothing is selected (#654). A key without Cmd bound to
# one of them goes to the program then (#650), so Ctrl-C can copy a selection and interrupt without one,
# also right after it copied (#673).
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
failed=
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' 'keybind = ctrl+v=paste_from_clipboard' \
  'keybind = ctrl+c=copy_to_clipboard' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"

stop() { echo "$1"; exit 1; }
# The text of the field that has the keyboard. One that cannot be read is not an empty one.
text() { events "get value of (value of attribute \"AXFocusedUIElement\" of $process)" 2>/dev/null || echo unreadable; }
has_text() { [ "$(text)" = "$1" ]; }
expect() {
  if reached has_text "$2"; then echo "ok: $1"; return; fi
  echo "wrong: after $1 the find bar has '$(text)', not '$2'"
  failed=1
}
wrote() { [ "$(cat "$work/written" 2>/dev/null)" = "$1" ]; }

start
press 'keystroke "f" using command down'
events 'keystroke "words"'
reached has_text words || stop 'could not type into the find bar'
press 'keystroke "a" using command down' 'keystroke "x" using command down'
expect Cmd-X ''
press 'keystroke "z" using command down'
expect Cmd-Z words
press 'keystroke "z" using {command down, shift down}'
expect Shift-Cmd-Z ''
press 'keystroke "z" using command down'
expect 'Cmd-Z again' words

# Escape gives the keyboard back to the pane.
press 'key code 53' 'keystroke "echo typ"' 'keystroke "x" using command down' 'keystroke "z" using command down' \
  'keystroke "z" using {command down, shift down}'
type_line "ed > $work/written"
if reached wrote typed; then echo 'ok: the pane keeps what is typed'; else echo "wrong: the pane wrote '$(cat "$work/written")'"; failed=1; fi
press 'keystroke "f" using command down'
expect 'the keys in the pane' words

item_is() { [ "$(events "get enabled of menu item \"$1\" of menu 1 of menu bar item \"Edit\" of menu bar 1 of $process")" = "$2" ]; }
typed_keys() { [ "$(cat -v "$work/keys")" = "$1" ]; }
press 'key code 53'
# A program that writes down the keys it gets.
type_line "stty raw -echo; cat > $work/keys"
reached test -e "$work/keys" || stop 'the program for the keys did not start'
osascript -e 'use framework "AppKit"' -e "current application's NSPasteboard's generalPasteboard()'s clearContents()" > /dev/null
if reached item_is Paste false; then echo 'ok: Paste is off with nothing to paste'; else echo 'wrong: Paste is on with nothing to paste'; failed=1; fi
press 'keystroke "v" using control down'
if reached typed_keys ^V; then echo 'ok: its key goes to the program'; else echo "wrong: the program got '$(cat -v "$work/keys")'"; failed=1; fi
printf words | pbcopy
if reached item_is Paste true; then echo 'ok: Paste is on with a text'; else echo 'wrong: Paste is off with a text'; failed=1; fi
press 'keystroke "v" using control down'
if reached typed_keys ^Vwords; then echo 'ok: its key pastes the text'; else echo "wrong: the key gave '$(cat -v "$work/keys")'"; failed=1; fi
if reached item_is Copy false; then echo 'ok: Copy is off with nothing selected'; else echo 'wrong: Copy is on with nothing selected'; failed=1; fi
press 'keystroke "c" using control down'
if reached typed_keys ^Vwords^C; then echo 'ok: its key goes to the program'; else echo "wrong: the program got '$(cat -v "$work/keys")'"; failed=1; fi
press 'keystroke "a" using command down'
if reached item_is Copy true; then echo 'ok: Copy is on with a selection'; else echo 'wrong: Copy is off with a selection'; failed=1; fi
copied() { pbpaste | grep -qF 'stty raw -echo'; }
press 'keystroke "c" using control down' 'keystroke "x"'
if reached copied; then echo 'ok: its key copies the selection'; else echo "wrong: the clipboard has '$(pbpaste)'"; failed=1; fi
if reached typed_keys ^Vwords^Cx; then echo 'ok: and does not reach the program'; else echo "wrong: the program got '$(cat -v "$work/keys")'"; failed=1; fi
press 'keystroke "c" using control down'
if reached typed_keys ^Vwords^Cx^C; then echo 'ok: and does right after that'; else echo "wrong: the program got '$(cat -v "$work/keys")'"; failed=1; fi
# TEMPORARY (#673): whether the Mac beeps for Cmd-C with nothing selected.
cat > "$work/lldb" <<EOF
breakpoint set -n NSBeep -G true -C "script open('$work/beeps','a').write('b')"
process continue
EOF
: > "$work/beeps"
sleep 600 | lldb -p "$pid" -s "$work/lldb" > "$work/lldb.log" 2>&1 &
sleep 20
copy_is() { events "get enabled of menu item \"Copy\" of menu 1 of menu bar item \"Edit\" of menu bar 1 of $process"; }
beeps() { sleep 3; echo "beeps after $1: $(wc -c < "$work/beeps"), Copy on: $(copy_is)"; }
beeps nothing
press 'keystroke "c" using command down'; beeps 'Cmd-C with nothing selected'
press 'keystroke "a" using command down' 'keystroke "c" using command down'; beeps 'Cmd-C with a selection'
press 'keystroke "c" using control down'; beeps 'Ctrl-C with a selection'
press 'keystroke "c" using command down'; beeps 'Cmd-C with nothing selected again'
echo "keys: $(cat -v "$work/keys")"; echo "failed: '$failed'"
exit 1
