#!/bin/bash
# What TextEdit, Terminal.app and a pane tell others as the cursor moves, and what VoiceOver makes of it.
. tests/screens/keys.sh
T="$PWD/.github/tmp-mac"; W="$(mktemp -d)"; built="$PWD/build/upaa.app"
say() { echo "== $*"; }
stop() { echo "STOPPED $1"; }
mkdir -p "$W/config/upaa" "$W/zsh"; printf '%s\n' 'mascot = false' 'notifications = false' > "$W/config/upaa/config"
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$W/zsh/.zshrc"; echo "PS1='%% '" >> "$W/zsh/.zshrc"; cp "$W/zsh/.zshrc" "$HOME/.zshrc"
sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config" ZDOTDIR="$W/zsh"
# One frame's build before and after, both built here, in turns, with VoiceOver off.
head -c 3000000 /dev/urandom | base64 -b 100 > "$W/bench.txt"
frame() { "$1/Contents/MacOS/upaa" --bench-headless "$W/bench.txt" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p'; }
for _ in $(seq 40); do echo "old $(frame "$BASE_APP")"; echo "new $(frame "$built")"; echo "new $(frame "$built")"; echo "old $(frame "$BASE_APP")"; done > "$W/frames"
for a in old new; do echo "frame build, $a: $(grep "^$a" "$W/frames" | cut -d' ' -f2 | sort -n | awk '{v[NR]=$1} END {print "least " v[1] ", quarter " v[int(NR/4)] ", median " v[int(NR/2)] ", of " NR}')"; done
swiftc -O -o "$W/told" "$T/told.swift"
unset ZDOTDIR; . "$T/setup-vo.sh"
key() {
  say "$1"; one 'output "mark"' > /dev/null; local n; n="$(wc -l < "$W/tells")"
  press "$2" || echo "could not"; heard "${3:-5}" | grep -v "said: mark"; tail -n "+$((n + 1))" "$W/tells"; under
}
moves() {
  "$W/told" "$1" > "$W/tells" 2>&1 & local told=$!; sleep 1; cat "$W/tells"
  key "type e" 'keystroke "e"'; key "type c" 'keystroke "c"'; key "space" 'keystroke " "'; key "type h" 'keystroke "h"'; key "type o" 'keystroke "o"'
  key Left 'key code 123'; key "Left again" 'key code 123'; key "Left again" 'key code 123'; key Right 'key code 124'
  key "Option-Left" 'key code 123 using option down'; key "Control-A" 'keystroke "a" using control down'; key "Control-E" 'keystroke "e" using control down'
  key Delete 'key code 51'; key "Command-A" 'keystroke "a" using command down' 8
  kill "$told"; wait "$told" 2>/dev/null
}
printf 'one two\nthree four\n' > "$W/words.txt"
say "######## TextEdit"; open -a TextEdit "$W/words.txt"; sleep 4; process='process "TextEdit"'; press 'key code 125 using command down'; moves "$(pgrep -x TextEdit)"; pkill -x TextEdit; sleep 1
say "######## Terminal.app"; open -a Terminal; sleep 5; process='process "Terminal"'; moves "$(pgrep -x Terminal)"; pkill -x Terminal; sleep 1
export ZDOTDIR="$W/zsh"
for trial in plain unknown move rows; do
  export UPAA_AX_TELL=$trial; app="$built"; say "######## upaa, $trial"; defaults delete com.matuyuhi.upaa 2>/dev/null; start -ApplePersistenceIgnoreState YES; sleep 2
  moves "$pid"; kill "$pid"; wait "$pid" 2>/dev/null
done
exit 0
