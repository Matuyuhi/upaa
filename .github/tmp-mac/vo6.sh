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
cat > "$W/list" <<'S'
clear; for i in one two three four five six; do echo "item $i"; sleep 0.4; done; echo the end
S
# As Claude Code while it works: the cursor hidden, a line drawn again and again above an input.
cat > "$W/spin" <<'S'
clear; printf '\033[?25l'; echo working; echo; printf '> '; i=0
while [ $i -lt 60 ]; do printf '\r\033[2A\033[2Kworking %s seconds\033[2B\r\033[2C' $i; i=$((i + 1)); sleep 0.1; done
printf '\033[?25h\n'; echo finished
S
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
unused() {
  press 'keystroke "u" using control down'
  say "a list, over 3 seconds"; type_line "sh $W/list"; heard 14; under
  say "a line drawn again and again"; type_line "sh $W/spin"; heard 26; under; sleep 2
}
touch "$W/tells"
export ZDOTDIR="$W/zsh"
for trial in ranges ranges-set set ranges-set-both; do
  export UPAA_AX_TELL=$trial; app="$built"; say "######## upaa, $trial"; defaults delete com.matuyuhi.upaa 2>/dev/null; start -ApplePersistenceIgnoreState YES; sleep 2
  xcrun swift "$T/read.swift" "$pid" | grep "Selected"
  moves "$pid"
  kill "$pid"; wait "$pid" 2>/dev/null
done
exit 0
