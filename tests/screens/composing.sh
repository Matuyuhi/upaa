#!/bin/bash
# Japanese composed with macOS's own input method at an input drawn like Claude Code's, which hides the cursor (#626).
# Fails if the candidates do not show over the window, or if the text does not reach the program. Takes the picture of a
# text that goes on in the next row while its first clause is converted. Then composes the text again with the input method
# stopped while it converts, and fails if a Return or a Space meant for the input method reaches the program (#653). Last,
# stops it when a text was just entered, and fails if a Return does not reach the program (#660).
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
input() { limited input "$work/input" "$@"; }
clean() {
  input_method CONT || true
  [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  input com.apple.keylayout.US || true
  defaults delete "$domain" 2>/dev/null || true
  rm -rf "$work"
}
trap clean EXIT
stop() { echo "$1"; exit 1; }
# For the next time that the text is lost (#687). "Inserting text" means that the input method gave it to upaa. The times with
# a log had an exception in the input method instead, at the second Space, and no text that was entered had one. Its reason
# and its first calls (macOS cuts a message at 1,024 bytes) tell what raised it, and whether upaa's answer did.
lines_shown=500
# Those that the awk condition picks by their first line, with all their lines.
messages() { awk "/^20[0-9][0-9]-/ { picked = $1 } picked"; }
what_the_input_method_did() {
  local log="$work/input-method.log" last
  ps -axo etime,pid,comm | grep -E 'JapaneseIM|imklaunchagent'
  sudo log show --last "$SECONDS" --style compact --predicate 'process BEGINSWITH "JapaneseIM"' > "$log"
  messages '/\(InputMethodKit\)/ && !/\) Get /' < "$log"
  last="$(grep -n 'Setting marked text' "$log" | tail -n 1 | cut -d : -f 1)"
  # Its dictionaries are assets that it locks again and again, in hundreds of lines a second.
  echo "all that it logged from line ${last:-1} on, without its dictionaries:"
  tail -n "+${last:-1}" "$log" | messages '!/MobileAsset|UnifiedAsset|DataDelivery/' | head -n "$lines_shown"
}
# Without this, macOS puts <private> in place of an exception's reason. It takes effect when logd starts again.
log_private_text() {
  sudo mkdir -p /Library/Preferences/Logging
  sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Private-Data -bool true
  sudo pkill -KILL -x logd
}
# Sends the process of macOS's Japanese input a signal.
input_method() { pkill "-$1" JapaneseIM; }
# macOS waits 3 seconds for its answer to a key, so two Spaces and a Return get none.
no_answer_seconds=10

mkdir "$work/upaa"
printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
# The cursor goes after the third row's text.
cat > "$work/claude" <<SH
touch "$work/started"
# What is typed until the input method is ready.
read -r _
clear
line="\$(printf '─%.0s' \$(seq "\$(tput cols)"))"
printf '%s\n' '● 保存の処理を直しました。' "\$line" '❯ ログイン画面で、保存したあとに一覧へ' "\$line" '  ? for shortcuts'
printf '\033[3;39H\033[?25l'
touch "$work/drawn"
read -r text
printf '%s' "\$text" > "$work/entered"
# Without the Returns that came too many, or with a text that comes late.
while read -r -t 1 text; do echo "\$text"; done > "$work/more"
touch "$work/again"
IFS= read -r text
printf '%s' "\$text" > "$work/entered-late"
while read -r -t 1 _; do :; done
touch "$work/last"
# The character that is entered, with the rest of its bytes.
read -r -n 1 _
while read -r -t 1 -n 1 _; do :; done
touch "$work/entered-last"
read -r _
touch "$work/returned"
SH
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
frames() { limited frames "$work/frames" "$pid" "$@"; }
# The input method's own windows, which are over upaa's: the candidates, and the dictionary beside them. Not the bubble that
# names the input source, 77 points high: on a Mac that never used Japanese input it is still there after the keys (#676).
candidates() { frames above | awk '$4 > 100'; }
over_window() {
  { frames; candidates; } | awk '
    NR == 1 { left = $1; top = $2; right = left + $3; bottom = top + $4 }
    NR == 2 { over = $1 > left && $1 < right && $2 > top && $2 < bottom }
    END { exit !over }'
}
in_japanese() { [[ "$(input)" = *Kotoeri* ]]; }
# Whether the input method shows candidates. If not, takes back what is there, and types "a" and Space twice.
converts() { [ -n "$(candidates)" ] || { press 'key code 53' 'key code 53' 'key code 0' 'key code 49' 'key code 49'; return 1; }; }
# Presses Return until the program has a line. When that is an empty one, it never succeeds.
entered() { events 'key code 36' && [ -s "$work/$1" ]; }
# "modoranaifuguaiwonaoshite" and Space twice, for the list of candidates.
compose() {
  local key keys=()
  for key in 46 31 2 31 15 0 45 0 34 3 32 5 32 0 34 13 31 45 0 31 1 4 34 17 14 49 49; do keys+=("key code $key"); done
  press "${keys[@]}"
  reached over_window || stop "the candidates are not over the window: $(frames), $(candidates)"
}

defaults delete "$domain" 2>/dev/null || true
log_private_text
# Puts Japanese input among the ones to choose from.
input com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
input com.apple.keylayout.US
# Without a window that macOS kept from an earlier step, whose size the picture would have (#594).
start -ApplePersistenceIgnoreState YES
type_line "sh $work/claude"
reached test -e "$work/started" || stop 'the stand-in did not start'
# The key a Japanese keyboard has for it. Chosen from outside, macOS can say that it is on without the pane having it.
press 'key code 104'
reached in_japanese || stop 'Japanese input did not come on'
# macOS can lose a text whose first Space comes while its input method still gets ready, in any app (#687). So this waits
# until it has converted something, in a line that does not count.
reached converts || stop 'Japanese input showed no candidates'
press 'key code 53' 'key code 53' 'key code 36'
reached test -e "$work/drawn" || stop 'the stand-in did not go on after the line that does not count'
compose
# The clause in hiragana (Control-J). The input method remembers what was chosen, which changes the candidates' order (#652).
press 'key code 38 using {control down}'
# Of the window alone, without the candidates.
shoot "$pictures/composing.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"
reached entered entered || { what_the_input_method_did || true; stop "the text did not reach the program$([ ! -e "$work/entered" ] || [ -s "$work/entered" ] || echo ", but an empty line did, and then: $(cat "$work/more" "$work/entered-late" 2>/dev/null | tr '\n' '|')")"; }
echo "ok: composed $(cat "$work/entered")"

reached test -e "$work/again" || stop 'the stand-in did not ask again'
compose
input_method STOP
{ sleep "$no_answer_seconds"; input_method CONT; } &
press 'key code 49' 'key code 49'
reached entered entered-late || stop 'a Return reached the program before the text'
late="$(cat "$work/entered-late")"
[[ "$late" != *' '* ]] || stop "a Space reached the program with the text: $late"
echo "ok: composed $late while the input method did not answer"

reached test -e "$work/last" || stop 'the stand-in did not ask a last time'
# "yu" and the Return that enters it.
press 'key code 16' 'key code 32' 'key code 36'
reached test -e "$work/entered-last" || stop 'the last text did not reach the program'
input_method STOP
events 'key code 36'
reached test -e "$work/returned" || stop 'a Return did not reach the program, with nothing composed'
echo 'ok: a Return after the text while the input method did not answer'
