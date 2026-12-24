#!/bin/bash
# TEMPORARY: か typed a moment after Japanese input comes on, in an app that was just started: $1 is upaa or textedit, $2 how
# many seconds long. Says what came of it, and what macOS told upaa when it is not か.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
cat > "$work/hear" <<SH
IFS= read -r word
printf %s "\$word" > "$work/word-\$1"
SH
has_word() { [ -e "$work/word-$n" ]; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
n=0
round() {
  local wait="$1" log="$work/log" word
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  if [ "$KIND" = textedit ]; then
    open -a TextEdit; reached pgrep -x TextEdit > /dev/null; pid="$(pgrep -x TextEdit)"; process="(first process whose unix id is $pid)"
    reached has_window 2> /dev/null; [ "$(events "exists text area 1 of scroll area 1 of window 1 of $process")" = true ] || { press 'keystroke "n" using command down'; sleep 1; }
    press 'key code 104' "delay $wait" 'key code 40' 'key code 0' 'key code 36'
    sleep 1.5
    word="$(events "get value of text area 1 of scroll area 1 of window 1 of $process" 2>&1 | tr -d '\n')"
    kill -KILL "$pid"; wait "$pid" 2> /dev/null; sleep 0.3
  else
    start -ApplePersistenceIgnoreState YES 2> "$log"
    type_line "sh $work/hear $n"; sleep 0.3
    press 'key code 104' "delay $wait" 'key code 40' 'key code 0' 'key code 36' 'key code 36'
    reached has_word 2> /dev/null || { events 'key code 36'; sleep 1; }
    word="$(cat "$work/word-$n" 2> /dev/null || echo none)"
    kill "$pid"; wait "$pid" 2> /dev/null
  fi
  echo "QUICK $KIND $wait $n: $word"
  if [ "$KIND" = upaa ] && { [ "$word" != か ] || [ "$n" -le 6 ]; }; then
    grep -E '^EV|IMKCF' "$log" | cut -c1-110 | tail -13 | sed "s/^/LOG $n /"
  fi
}
KIND="$1"
defaults write com.apple.TextEdit NSShowAppCentricOpenPanelInsteadOfUntitledFile -bool false
while [ "$SECONDS" -lt "$2" ]; do for wait in 0 0.02 0.05 0.1 0.2 0.4; do round "$wait"; done; done
"$work/input" com.apple.keylayout.US > /dev/null
echo "QUICK end"
