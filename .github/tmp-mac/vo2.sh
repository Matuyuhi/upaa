#!/bin/bash
# What VoiceOver says as the cursor moves: in TextEdit, in Terminal.app, and in a pane that tells it in one way or another.
. tests/screens/keys.sh
T="$PWD/.github/tmp-mac"; W="$(mktemp -d)"; built="$PWD/build/upaa.app"
say() { echo "== $*"; }
stop() { echo "STOPPED $1"; }
mkdir -p "$W/config/upaa" "$W/zsh"; printf '%s\n' 'mascot = false' 'notifications = false' > "$W/config/upaa/config"
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$W/zsh/.zshrc"; echo "PS1='%% '" >> "$W/zsh/.zshrc"
sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config" ZDOTDIR="$W/zsh"
. "$T/setup-vo.sh"
key() { say "$1"; press "$2" || echo "could not"; heard "${3:-4}"; under; }
moves() {
  key "type e" 'keystroke "e"'; key "type c" 'keystroke "c"'; key "space" 'keystroke " "'; key "type h" 'keystroke "h"'
  key Left 'key code 123'; key "Left again" 'key code 123'; key "Option-Left" 'key code 123 using option down'
}
printf 'first line\nsecond line\n' > "$W/words.txt"
say "######## TextEdit"; open -a TextEdit "$W/words.txt"; sleep 4; process='process "TextEdit"'; heard; under
key "to the end" 'key code 125 using command down'; moves; key Up 'key code 126'; key "Command-A" 'keystroke "a" using command down'; pkill -x TextEdit
say "######## Terminal.app"; open -a Terminal; sleep 5; process='process "Terminal"'; heard; under
moves; key "Control-U" 'keystroke "u" using control down'; key Up 'key code 126'; key "Command-A" 'keystroke "a" using command down'
say "output"; press 'keystroke "u" using control down'; type_line "clear; echo alpha beta; sleep 2; echo later on"; heard 16; under; pkill -x Terminal
for trial in selection value none; do
  export UPAA_AX_POST=$trial; app="$built"; say "######## upaa, $trial"; defaults delete com.matuyuhi.upaa 2>/dev/null; start -ApplePersistenceIgnoreState YES; sleep 1; heard; under
  moves; key "Control-U" 'keystroke "u" using control down'; key Up 'key code 126'; key "Command-A" 'keystroke "a" using command down'
  say "output"; press 'keystroke "u" using control down'; type_line "clear; echo alpha beta; sleep 2; echo later on"; heard 16; under
  key "Command-F" 'keystroke "f" using command down'; key Escape 'key code 53'
  say "a password"; type_line "read -rs p"; key "a key of it" 'keystroke "k"'; events 'key code 36' > /dev/null
  kill "$pid"; wait "$pid" 2>/dev/null
done
exit 0
