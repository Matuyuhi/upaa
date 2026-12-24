#!/bin/bash
# TEMPORARY: composes the text of composing.sh again and again in one app, and takes its picture each time: as now, and with
# a key that says how the first clause is written.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "$1"; exit 1; }
mkdir "$work/upaa" "$work/shots"
printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
cat > "$work/claude" <<SH
line="\$(printf '─%.0s' \$(seq "\$(tput cols)"))"
n=0
while :; do
  clear
  printf '%s\n' '● 保存の処理を直しました。' "\$line" '❯ ログイン画面で、保存したあとに一覧へ' "\$line" '  ? for shortcuts'
  printf '\033[3;39H\033[?25l'
  n=\$((n + 1)); touch "$work/drawn-\$n"
  read -r text
  printf '%s' "\$text" > "$work/entered-\$n"
  while read -r -t 1 _; do :; done
done
SH
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
swiftc -o "$work/window" tests/screens/window.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
candidates() { "$work/frames" "$pid" above; }
shown() { [ -n "$(candidates)" ]; }
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
entered() { events 'key code 36' && [ -s "$work/$1" ]; }
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
"$work/input" com.apple.keylayout.US
start -ApplePersistenceIgnoreState YES 2> "$work/log"
type_line "sh $work/claude"
reached test -e "$work/drawn-1" || stop 'the stand-in did not start'
press 'key code 104'
reached in_japanese || stop 'Japanese input did not come on'
round=0
one() {
  local name="$1" from picture; shift
  round=$((round + 1))
  reached test -e "$work/drawn-$round" || stop 'the stand-in did not ask again'
  sleep 0.3; from="$(wc -l < "$work/log")"
  local key keys=()
  for key in 46 31 2 31 15 0 45 0 34 3 32 5 32 0 34 13 31 45 0 31 1 4 34 17 14 49 49; do keys+=("key code $key"); done
  press "${keys[@]}"
  reached shown || echo "SHOT $name $round no candidates"
  sleep 0.3; [ $# -eq 0 ] || events "$1"
  bash tests/screens/shoot.sh "$work/shots/$round.png" 1 -x -o -l "$("$work/window" "$pid")" > "$work/shoot"
  picture="$(md5 -q "$work/shots/$round.png")"
  echo "SHOT $name $round $picture before the key: $(tail -n "+$((from + 1))" "$work/log" | grep '^EV marked' | grep -E '不具合' | cut -d' ' -f3- | uniq | tr '\n' '|') candidates after it: $(candidates | wc -l | tr -d ' ')"
  if [ ! -e "$work/seen-$picture" ]; then
    touch "$work/seen-$picture"
    sips -s format jpeg -s formatOptions 60 --resampleWidth 700 "$work/shots/$round.png" --out "$work/shot.jpg" > /dev/null
    echo "JPEG-$name-$round $(base64 < "$work/shot.jpg" | tr -d '\n')"
  fi
  reached entered "entered-$round" || stop 'the text did not reach the program'
  echo "SHOT $name $round entered $(cat "$work/entered-$round")"
}
for _ in 1 2 3 4 5 6; do one now; done
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do one hiragana 'key code 38 using {control down}'; done
one katakana 'key code 40 using {control down}'
one f6 'key code 97'
one f7 'key code 98'
for _ in 1 2 3; do one now; done
for _ in 1 2 3 4 5 6 7 8; do one hiragana 'key code 38 using {control down}'; done
"$work/input" com.apple.keylayout.US
kill "$pid"
echo "SHOT end"
