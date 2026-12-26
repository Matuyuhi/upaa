#!/bin/bash
# Temporary: prints the pictures of #702 into the log.
. "$(dirname "$0")/keys.sh"
export UPAA_NO_UPDATE_CHECK=1
dir="$1"
send() { sips -Z 1400 -s format jpeg -s formatOptions 70 "$dir/$1.png" --out "$dir/$1.jpg" > /dev/null && echo "PICTURE $1 $(base64 -i "$dir/$1.jpg" | tr -d '\n')"; }

# In Japanese and light mode.
mkdir -p "$dir/ja"
sed -e "s/'(en)'/'(ja)'/" -e 's/dark_mode true/dark_mode false/' \
  -e "s/Ask Claude About Last Output/直前の出力を Claude に渡す/" -e 's/name Give >/name 渡す >/' \
  tests/screens/give-output-to-claude.sh > tests/screens/tmp-ja.sh
python3 - <<'PY'
p = 'tests/screens/tmp-ja.sh'
s = open(p).read()
a = '# From the shell again'
assert s.count(a) == 1
s = s.replace(a, """rm "$work/typed"
press 'keystroke "d" using {command down}'
reached prompted 4 || stop 'no third pane'
type_line claude
reached test -e "$work/typed" || stop 'the second stand-in did not start'
sleep 6
at="$((x + width * 2 / 3)) $((y + height / 2 + 90))"
pointer
reached button || stop 'no button with two'
pointer
sleep 1
pointer click &
sleep 3
screencapture -x -R "$x,$y,$width,$height" "$pictures/menu.png"
events 'key code 53'
exit 0
""" + a)
open(p, 'w').write(s)
PY
bash tests/screens/tmp-ja.sh "$dir/ja" || echo 'the Japanese one failed'
for file in "$dir"/ja/menu.png "$dir"/ja/output-failed.png; do [ ! -e "$file" ] || { name="ja-$(basename "$file" .png)"; mv "$file" "$dir/$name.png"; send "$name"; }; done

# Settings, at the switch.
for language in en ja; do
  XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages "($language)" &
  pid=$!
  process="(first process whose unix id is $pid)"
  swift tests/screens/window.swift "$pid" wait > /dev/null
  press 'keystroke "," using command down'
  sleep 3
  osascript -e "tell application \"System Events\" to tell $process" -e 'set size of window 1 to {760, 900}' \
    -e 'set value of scroll bar 1 of scroll area 2 of splitter group 1 of window 1 to 0.8' -e 'end tell' || true
  sleep 1
  screencapture -x -o -l "$(swift tests/screens/window.swift "$pid")" "$dir/settings-switch-$language.png"
  send "settings-switch-$language"
  kill "$pid"
  wait "$pid" || true
done
