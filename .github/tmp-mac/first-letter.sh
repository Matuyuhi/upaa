#!/bin/bash
# TEMPORARY: か typed as soon as Japanese input is on, in an app that was just started: $1 is upaa or textedit, $2 how many
# seconds long. Counts when k comes twice, and prints what macOS told upaa then.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
in_letters() { ! in_japanese; }
has_word() { [ -e "$work/word-$n" ]; }
signal() { pkill "-$1" JapaneseIM; }
# What happens to the input method just before the letters.
trouble() {
  case "$1" in
    slow) signal STOP; { sleep 0.4; signal CONT; } & ;;
    slower) signal STOP; { sleep 1.5; signal CONT; } & ;;
    stopped) signal STOP; { sleep 4; signal CONT; } & ;;
    killed) signal KILL ;;
  esac
}
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
cat > "$work/hear" <<SH
IFS= read -r word
printf %s "\$word" > "$work/word-\$1"
SH
cat > "$work/ask" <<SH
until test -e "$work/go-\$1"; do sleep 0.1; done
stty -echo; read -r _; stty echo
. "$work/hear"
SH
n=0
round() {
  local how="$1" way="$2" log="$work/log" word
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  if [ "$way" = textedit ]; then
    open -a TextEdit; pid=; reached pgrep -x TextEdit > /dev/null; pid="$(pgrep -x TextEdit)"; process="(first process whose unix id is $pid)"
    press 'keystroke "n" using command down'; sleep 1
    trouble "$how"
    press 'key code 104' 'delay 0.3' 'key code 40' 'key code 0' 'key code 36' 2>&1 | grep -v '^$'
    sleep 5
    word="$(osascript -e 'tell application "TextEdit" to get text of document 1' | tr -d '\n')"
    kill -KILL "$pid"; sleep 0.5
  else
    start -ApplePersistenceIgnoreState YES 2> "$log"
    if [ "$way" = password ]; then
      type_line "sh $work/ask $n"
      "$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
      touch "$work/go-$n"; reached in_letters
      trouble "$how"
      events 'key code 36'; reached in_japanese
      for key in 40 0 36 36; do events "key code $key"; done
    else
      type_line "sh $work/hear $n"
      trouble "$how"
      press 'key code 104' 'delay 0.3' 'key code 40' 'key code 0' 'key code 36' 'key code 36'
    fi
    reached has_word 2> /dev/null || { events 'key code 36'; sleep 1; }
    word="$(cat "$work/word-$n" 2> /dev/null || echo none)"
    kill "$pid"; wait "$pid" 2> /dev/null
  fi
  echo "FIRST $KIND $way $how $n: $word"
  if [ "$way" != textedit ] && { [ "$word" != か ] || [ "$n" -le 6 ]; }; then
    grep -E '^EV|IMKCF' "$log" | cut -c1-110 | tail -24 | sed "s/^/LOG $n /"
  fi
  signal CONT
}
while [ "$SECONDS" -lt "$2" ]; do
  for how in plain slow plain slower plain stopped plain killed; do
    if [ "$1" = textedit ]; then round "$how" textedit; else round "$how" password; round "$how" switch; fi
    [ "$SECONDS" -lt "$2" ] || break
  done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "FIRST end"
