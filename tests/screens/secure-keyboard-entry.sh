#!/bin/bash
# Secure Keyboard Entry, which keeps other apps from reading the keys, turns on by itself only while su asks for a
# password in the pane typed into (#374). Fails if upaa keeps it on with the system after that, in another app or
# tab, with the setting off or once it is killed, or if the end of a question undoes the one turned on in the menu.
# Japanese input gives way to letters for as long, so that the password is not composed on the screen (#394).
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

dir="$1"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
mkdir -p "$dir/secure/upaa"
: > "$dir/secure/upaa/config"
swiftc -o "$dir/input" tests/screens/input-source.swift
input() { limited input "$dir/input" "$@"; }
follow_shells
XDG_CONFIG_HOME="$PWD/$dir/secure" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
reached prompted 1
failed=
events() { osascript -e "tell application \"System Events\" to $1" > /dev/null || { echo "could not: $1"; failed=1; }; }
process="(first process whose unix id is $pid)"
front() { events "set frontmost of $process to true"; }
ask() { events 'keystroke "su root -c true"'; events 'key code 36'; }
menu() { events "tell $process to click menu item \"Secure Keyboard Entry\" of menu 1 of menu bar item 2 of menu bar 1"; }
# The process that has secure input on, from the login session's record; none when no one has.
holder() { ioreg -d 1 -k IOConsoleUsers -w 0 | sed -n 's/.*"kCGSSessionSecureInputPID"=\([0-9]*\).*/\1/p'; }
typing() { case "$(input)" in *Kotoeri*) echo Japanese ;; *) echo letters ;; esac; }
word() { cat "$dir/word.txt" 2>/dev/null || true; }
# What expect looks at: holder, typing or word.
looks=holder
looks_like() { [ "$($looks)" = "$1" ]; }
expect() {
  if reached looks_like "$1"; then echo "ok: $2"; return; fi
  echo "wrong: $2 ($looks: '$($looks)', expected '$1')"
  failed=1
}
no_su() { ! pgrep -x su > /dev/null; }
# Whether su has asked: it hides what is typed.
su_asks() { stty -a -f "/dev/$(ps -o tty= -p "$(pgrep -x su)" | tr -d ' ')" 2> /dev/null | grep -q -- '-echo '; }
front
# Settings shows every General switch as the defaults have it, from the top: the mascot, its chime, notifications,
# how a long command ended (off), passwords, old ssh keys, the three panels, Claude Code, keeping the Mac awake (off), the button on a
# command's output and the check for a new version.
events 'keystroke "," using command down'
default='1 1 1 0 1 1 1 1 1 1 0 1 1 '
as_default() {
  switches="$(osascript -e "tell application \"System Events\" to tell $process" -e 'set found to ""' \
    -e 'repeat with candidate in (get entire contents of window "Settings")' \
    -e 'set theRole to (role of candidate as text) & " " & (subrole of candidate as text)' -e 'set theValue to "?"' \
    -e 'try' -e 'set theValue to (value of candidate as text)' -e 'end try' -e 'log theRole & ": " & theValue' \
    -e 'if theRole contains "Switch" or theRole contains "CheckBox" or theRole contains "Toggle" then' \
    -e 'set found to found & theValue & " "' -e 'end if' \
    -e 'end repeat' -e 'return found' -e 'end tell' | sed 's/true/1/g; s/false/0/g')"
  [ "$switches" = "$default" ]
}
if reached as_default; then
  echo "ok: the switches in Settings"
else
  echo "wrong: the switches in Settings ($switches)"
  failed=1
fi
events 'keystroke "w" using {command down, shift down}'
expect "" "off at the prompt"
ask
expect "$pid" "on while su asks"
events 'set frontmost of process "Finder" to true'
expect "" "off in another app"
front
expect "$pid" "on again back in upaa"
events 'keystroke "t" using command down'
expect "" "off in another tab"
events 'keystroke "w" using command down'
expect "$pid" "on again in the tab that asks"
echo 'macos-auto-secure-input = false' > "$dir/secure/upaa/config"
expect "" "off with the setting"
echo 'macos-auto-secure-input = true' > "$dir/secure/upaa/config"
expect "$pid" "on with the setting back"
events 'key code 36'
expect "" "off after the password"
menu
expect "$pid" "on from the menu"
# The su before may still be refusing its password, and the menu's one hides when this su asks.
reached no_su
ask
reached su_asks
events 'key code 36'
reached no_su
# Nothing shows that upaa has seen the question go, which it looks for every 0.2 seconds (SecureInput.lookInterval).
sleep 1
expect "$pid" "still on from the menu after a password"
menu
expect "" "off from the menu"
# Typed before Japanese input is on, which would compose it.
events "keystroke \"$(gate composed); su root -c true; read word; echo \$word > $PWD/$dir/word.txt\""
events 'key code 36'
# Each change goes into the log with its time. Once, letters stayed after the question, and nothing told whether they had come
# back before it, or Japanese input never did after it (#723). By its path, without the limit, as it runs until it is killed.
"$dir/input" changes &
changes=$!
# Put among the ones to choose from, and chosen with the key a Japanese keyboard has for it: chosen from outside, macOS can say
# that it is on without the pane having it, and then か is not composed (#678).
input com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
input com.apple.keylayout.US
events 'key code 104'
looks=typing
expect Japanese "Japanese input before su asks"
# か, still being composed when su asks, which does not keep Return from su.
events 'key code 40'
events 'key code 0'
go composed
expect letters "letters while su asks"
events 'set frontmost of process "Finder" to true'
expect Japanese "Japanese input in another app"
front
expect letters "letters again back in upaa"
events 'key code 36'
expect Japanese "Japanese input again after the password"
# か and Return, which ends composing it, then Return for read.
for key in 40 0 36 36; do events "key code $key"; done
looks=word
expect か "Japanese typed after the password"
kill "$changes" || true
input com.apple.keylayout.US
looks=holder
ask
expect "$pid" "on before upaa is killed"
kill "$pid"
wait "$pid" || true
expect "" "off without upaa"
# With an input source for each document (in System Settings > Keyboard > Input Sources), a tab and another app
# keep theirs when the tab that asks is left (#558).
swift tests/screens/input-source-per-document.swift on
XDG_CONFIG_HOME="$PWD/$dir/secure" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
other=$!
swift tests/screens/window.swift "$other" wait > /dev/null
follow_shells
XDG_CONFIG_HOME="$PWD/$dir/secure" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
reached prompted 1
process="(first process whose unix id is $pid)"
front_other() { events "set frontmost of (first process whose unix id is $other) to true"; }
tab() { events "keystroke \"$1\" using command down"; }
looks=typing
# The keys a Japanese keyboard has for the two: 104 for Japanese, 102 for letters.
front_other
events 'key code 102'
front
tab t
events 'key code 102'
tab 1
# After su, a question that comes up and goes away while the other app is in front.
hidden="sh -c 'stty -echo; $(gate left); stty echo'"
events "keystroke \"$(gate composed); su root -c true; read word; $(gate away); echo asks > $PWD/$dir/word.txt; $hidden; echo done > $PWD/$dir/word.txt\""
events 'key code 36'
events 'key code 104'
expect Japanese "a source of its own: Japanese input before su asks"
go composed
expect letters "a source of its own: letters while su asks"
# Leaves the tab that asks for the other tab, and then for the other app.
looks=holder
tab 2
expect "" "a source of its own: off in the other tab"
tab 1
expect "$pid" "a source of its own: on again in the tab that asks"
front_other
expect "" "a source of its own: off in the other app"
front
expect "$pid" "a source of its own: on again back in upaa"
looks=typing
events 'key code 36'
expect Japanese "a source of its own: Japanese input again after the password"
tab 2
expect letters "a source of its own: letters still in the other tab"
tab 1
expect Japanese "a source of its own: Japanese input still in the tab that asked"
events 'key code 36'
front_other
expect letters "a source of its own: letters still in the other app"
go away
looks=word
expect asks "a source of its own: a question while the other app is in front"
front
looks=holder
expect "$pid" "a source of its own: on for it back in upaa"
front_other
go left
looks=word
expect done "a source of its own: the question gone while the other app is in front"
front
looks=typing
expect Japanese "a source of its own: Japanese input after it back in upaa"
swift tests/screens/input-source-per-document.swift off
input com.apple.keylayout.US
kill "$pid" "$other"
wait "$pid" "$other" || true
defaults delete com.matuyuhi.upaa 2>/dev/null || true
[ -z "$failed" ]
