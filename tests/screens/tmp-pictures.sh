#!/bin/bash
# Temporary: prints the pictures of #702 into the log.
. "$(dirname "$0")/keys.sh"
export UPAA_NO_UPDATE_CHECK=1
dir="$1"
send() { sips -Z 1400 -s format jpeg -s formatOptions 70 "$dir/$1.png" --out "$dir/$1.jpg" > /dev/null && echo "PICTURE $1 $(base64 -i "$dir/$1.jpg" | tr -d '\n')"; }
for name in output-button output-given output-box; do send "$name"; done

# In Japanese and light mode.
mkdir -p "$dir/ja"
sed -e "s/'(en)'/'(ja)'/" -e 's/dark_mode true/dark_mode false/' \
  -e "s/Ask Claude About Last Output/直前の出力を Claude に渡す/" -e 's/name Give >/name 渡す >/' \
  tests/screens/give-output-to-claude.sh > tests/screens/tmp-ja.sh
grep -c '直前の\|渡す' tests/screens/tmp-ja.sh
bash tests/screens/tmp-ja.sh "$dir/ja" || echo 'the Japanese one failed'
for file in "$dir"/ja/*.png; do name="ja-$(basename "$file" .png)"; mv "$file" "$dir/$name.png"; send "$name"; done

# Settings, at the switch.
for language in en ja; do
  XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages "($language)" &
  pid=$!
  process="(first process whose unix id is $pid)"
  swift tests/screens/window.swift "$pid" wait > /dev/null
  press 'keystroke "," using command down'
  sleep 3
  osascript -e "tell application \"System Events\" to tell $process" -e 'set size of window 1 to {760, 900}' \
    -e 'repeat with candidate in (get entire contents of window 1)' -e 'if role of candidate is "AXStaticText" then' \
    -e 'if (value of candidate as text) starts with "Edit > Ask" or (value of candidate as text) contains "It puts the output" or (value of candidate as text) contains "横の" then' \
    -e 'perform action "AXScrollToVisible" of candidate' -e 'return value of candidate' -e 'end if' -e 'end if' -e 'end repeat' -e 'end tell' || true
  sleep 1
  screencapture -x -o -l "$(swift tests/screens/window.swift "$pid")" "$dir/settings-switch-$language.png"
  send "settings-switch-$language"
  kill "$pid"
  wait "$pid" || true
done
