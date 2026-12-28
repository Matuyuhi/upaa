#!/bin/bash
# Temporary, for #735: what Safari gives for a link, a selection and an image that are dragged, and what a pane gets.
set -uo pipefail
. "$(dirname "$0")/keys.sh"
here="$PWD/$(dirname "$0")"
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
stop() { echo "$1"; exit 1; }
big='position:fixed;inset:0;font:60px sans-serif;overflow:hidden'
words="$(for _ in $(seq 60); do printf 'word '; done)"
cp tests/snapshots/styles.png "$work/picture.png"
echo "<title>t</title><a style='$big;display:block' href='https://example.com/a?b=1&amp;c=2'>$words</a>" > "$work/link.html"
echo "<title>t</title><div style='$big'>$words</div>" > "$work/text.html"
echo "<title>t</title><div style='$big'>go to <a href='https://example.com/x'>$words</a></div>" > "$work/mixed.html"
echo "<title>t</title><img style='position:fixed;inset:0;width:100%;height:100%' src='picture.png' alt='alt'>" > "$work/image.html"
cat > "$work/show.swift" <<'S'
import AppKit
let board = NSPasteboard(name: .drag)
print("change", board.changeCount, "items", board.pasteboardItems?.count ?? 0)
for item in board.pasteboardItems ?? [] { print("types", item.types.map(\.rawValue)) }
print("URL:", (board.string(forType: .URL) ?? "nil").prefix(200))
print("string:", (board.string(forType: .string) ?? "nil").prefix(200))
S
start -ApplePersistenceIgnoreState YES
type_line "stty raw -echo; cat > $work/got"
reached test -e "$work/got"
events "set position of window 1 of $process to {40, 40}" > /dev/null
events "set size of window 1 of $process to {460, 400}" > /dev/null
open -a Safari "$work/text.html"; sleep 20
(cd "$work" && python3 -m http.server 8123 > /dev/null 2>&1) &
echo "<title>t</title><img style='position:fixed;inset:0;width:100%;height:100%' src='http://127.0.0.1:8123/picture.png'>" > "$work/web.html"
echo "<title>t</title><img style='position:fixed;inset:0;width:100%;height:100%' src='data:image/png;base64,$(base64 -i "$work/picture.png" | tr -d '\n')'>" > "$work/data.html"
for page in text link mixed image web data; do
  open -a Safari "$work/$page.html"
  sleep 4
  osascript -e 'tell application "System Events" to tell process "Safari"' -e 'set position of window 1 to {520, 40}' -e 'set size of window 1 to {500, 600}' -e 'end tell' || true
  sleep 1
  case "$page" in text | mixed) process='process "Safari"' press 'keystroke "a" using command down'; sleep 1 ;; esac
  : > "$work/got"
  swift "$here/pointer.swift" 740 400 drag 420 260
  sleep 2
  echo "== $page"
  swift "$work/show.swift"
  echo "the pane got: $(cat -v "$work/got" | head -c 300) in all $(wc -c < "$work/got")"
  screencapture -x "$work/$page.png"; sips -Z 700 -s format jpeg "$work/$page.png" --out "$work/$page.jpg" > /dev/null
  echo "BEGIN $page"; base64 -i "$work/$page.jpg" | fold -w 1000; echo; echo "END $page"
done
kill "$pid"; pkill -f http.server
exit 0
