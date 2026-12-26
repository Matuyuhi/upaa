#!/bin/bash
# What VoiceOver says of a pane that tells it of every change, of its cursor only after a key, or of output only once it rests.
. tests/screens/keys.sh
T="$PWD/.github/tmp-mac"; W="$(mktemp -d)"; built="$PWD/build/upaa.app"
say() { echo "== $*"; }
stop() { echo "STOPPED $1"; }
mkdir -p "$W/config/upaa" "$W/zsh"; printf '%s\n' 'mascot = false' 'notifications = false' > "$W/config/upaa/config"
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$W/zsh/.zshrc"; echo "PS1='%% '" >> "$W/zsh/.zshrc"
sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config" ZDOTDIR="$W/zsh"
# One frame's build before and after, in turns, with VoiceOver off.
gh release download v1.22.0 -R "$GITHUB_REPOSITORY" -p '*.zip' -D "$W/zip"; ditto -x -k "$W"/zip/*.zip "$W/released"
head -c 3000000 /dev/urandom | base64 -b 100 > "$W/bench.txt"
frame() { "$1/Contents/MacOS/upaa" --bench-headless "$W/bench.txt" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p'; }
for _ in $(seq 30); do echo "old $(frame "$W/released/upaa.app")"; echo "new $(frame "$built")"; echo "new $(frame "$built")"; echo "old $(frame "$W/released/upaa.app")"; done > "$W/frames"
for a in old new; do echo "frame build, $a: $(grep "^$a" "$W/frames" | cut -d' ' -f2 | sort -n | awk '{v[NR]=$1} END {print "least " v[1] ", quarter " v[int(NR/4)] ", median " v[int(NR/2)] ", of " NR}')"; done
cat > "$W/asks.swift" <<'S'
import AppKit
let n = 100_000, t = DispatchTime.now().uptimeNanoseconds; var on = 0
for _ in 0..<n where NSWorkspace.shared.isVoiceOverEnabled { on += 1 }
print("isVoiceOverEnabled: \(Double(DispatchTime.now().uptimeNanoseconds - t) / Double(n)) ns each, on \(on) of \(n)")
S
swiftc -O -o "$W/asks" "$W/asks.swift"; "$W/asks"
. "$T/setup-vo.sh"; "$W/asks"
key() { say "$1"; press "$2" || echo "could not"; heard "${3:-4}"; under; }
cat > "$W/list" <<'S'
clear; for i in one two three four five six; do echo "item $i"; sleep 0.4; done; echo the end
S
# As Claude Code while it works: the cursor hidden, a line drawn again and again above an input.
cat > "$W/spin" <<'S'
clear; printf '\033[?25l'; echo working; echo; printf '> '; i=0
while [ $i -lt 60 ]; do printf '\r\033[2A\033[2Kworking %s seconds\033[2B\r\033[2C' $i; i=$((i + 1)); sleep 0.1; done
printf '\033[?25h\n'; echo finished
S
for trial in all key late; do
  export UPAA_AX_TELL=$trial; app="$built"; say "######## upaa, $trial"; defaults delete com.matuyuhi.upaa 2>/dev/null; start -ApplePersistenceIgnoreState YES; sleep 1; heard; under
  key "type e" 'keystroke "e"'; key "type c" 'keystroke "c"'; key "space" 'keystroke " "'; key "type h" 'keystroke "h"'
  key Left 'key code 123'; key "Left again" 'key code 123'; key "Option-Left" 'key code 123 using option down'
  key "Control-U" 'keystroke "u" using control down'; key Up 'key code 126'; key "Command-A" 'keystroke "a" using command down'
  say "a list, over 3 seconds"; press 'keystroke "u" using control down'; type_line "sh $W/list"; heard 12; under
  say "a line drawn again and again"; type_line "sh $W/spin"; heard 14; under
  say "a password"; type_line "read -rs p"; key "a key of it" 'keystroke "k"'; events 'key code 36' > /dev/null
  key "Command-F" 'keystroke "f" using command down'; key Escape 'key code 53'
  say "another pane beside it prints"; type_line "clear; sleep 3; sh $W/list"; press 'keystroke "d" using command down'; sleep 1; heard 14; under
  key "type e there" 'keystroke "e"'
  ps -o time= -p "$pid"; kill "$pid"; wait "$pid" 2>/dev/null
done
exit 0
