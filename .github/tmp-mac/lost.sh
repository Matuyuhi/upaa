#!/bin/bash
# TEMPORARY: "modoranai", two Spaces, Control-J and Return with a Japanese input that was only just put among the inputs and
# started, in upaa or TextEdit (#687): what became of the text. Then か and Return in the same app. $1 app, $2 seconds, $3 how
# many programs keep the Mac busy.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
swiftc -o "$work/forget" .github/tmp-mac/forget.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
kotoeri=com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
KIND="$1"
n=0
text() {
  if [ "$KIND" = textedit ]; then events "get value of text area 1 of scroll area 1 of window 1 of $process" 2>&1 | tr '\n' '|'
  else tr '\r\n' '|J' < "$work/bytes-$n"; fi
}
round() {
  local log="$work/log" first second above on=on
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  "$work/forget"; pkill -KILL JapaneseIM; pkill -KILL TextInputMenuAgent
  "$work/input" "$kotoeri" > /dev/null; "$work/input" com.apple.keylayout.US > /dev/null
  if [ "$KIND" = textedit ]; then
    open -a TextEdit; reached pgrep -x TextEdit > /dev/null; pid="$(pgrep -x TextEdit)"; process="(first process whose unix id is $pid)"
    reached has_window 2> /dev/null; [ "$(events "exists text area 1 of scroll area 1 of window 1 of $process")" = true ] || { press 'keystroke "n" using command down'; sleep 1; }
  else
    printf '%s\n' 'stty raw -echo' "exec cat > '$work/bytes-$n'" > "$work/program"
    start -ApplePersistenceIgnoreState YES 2> "$log"
    type_line "sh $work/program"; reached test -e "$work/bytes-$n"; sleep 0.3
  fi
  press 'key code 104'; reached in_japanese 2> /dev/null || on=off
  press 'key code 46' 'key code 31' 'key code 2' 'key code 31' 'key code 15' 'key code 0' 'key code 45' 'key code 0' 'key code 34' 'key code 49' 'key code 49'
  sleep 2; above="$("$work/frames" "$pid" above | tr '\n' ';')"
  events 'key code 38 using {control down}'; sleep 1; first="$(text)"
  events 'key code 36'; sleep 0.5; events 'key code 36'; sleep 0.5; second="$(text)"
  press 'key code 40' 'key code 0'; sleep 0.8; events 'key code 36'; sleep 0.5
  echo "LOST $KIND $n $(date +%T) ($on): before Return [$first] after two [$second] with か [$(text)] windows $above"
  if [ "$KIND" = upaa ] && [ "$second" != 'もどらない|' ]; then
    grep -E '^EV|IMKCF' "$log" | cut -c1-190 | awk '/key 36 /{p = 1} p' | sed 's/Composition(mayCompose: \([a-z]*\).*/may=\1/' | sed "s/^/LOG $n /"
  fi
  kill -KILL "$pid"; wait "$pid" 2> /dev/null; sleep 0.3
}
busy=()
for _ in $(seq "${3:-0}"); do yes > /dev/null & busy+=($!); done
echo "LOST cores $(sysctl -n hw.ncpu), busy ${#busy[@]}"
while [ "$SECONDS" -lt "$2" ]; do round; done
[ "${#busy[@]}" = 0 ] || kill "${busy[@]}"
echo "LOST end"
