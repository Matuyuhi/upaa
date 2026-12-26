#!/bin/bash
# Whether VoiceOver hears of what is typed in an app that it saw start: one that ran before, and one that never did.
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
trial() {
  local name="$1"; app="$2"; say "######## $name"; defaults delete com.matuyuhi.upaa 2>/dev/null
  local from; from="$(perl -MTime::HiRes=time -e 'print time')"; start -ApplePersistenceIgnoreState YES
  perl -MTime::HiRes=time -e "printf \"      started in %.1f s\n\", time - $from"; sleep 2
}
typed() { say "$1"; one 'output "mark"' > /dev/null; press "$2"; heard 6 | grep -v "said: mark"; under; }
end() { kill "$pid"; wait "$pid" 2>/dev/null; sleep 1; }
fresh() { ditto "$built" "$W/copy-$1.app"; printf '%s' "$1" > "$W/copy-$1.app/Contents/Resources/copy"; codesign -f -s - "$W/copy-$1.app" 2>&1 | tail -1; }
. "$T/setup-vo.sh"; export ZDOTDIR="$W/zsh"
refocus() { osascript -e 'tell application "Finder" to activate'; sleep 1; osascript -e "tell application \"System Events\" to set frontmost of $process to true"; sleep 1; }
trial "never ran, the first app since VoiceOver began" "$built"; typed "type e" 'keystroke "e"'; typed "type c" 'keystroke "c"'
refocus; typed "after another app was in front, type x" 'keystroke "x"'; typed "type y" 'keystroke "y"'; end
trial "the second" "$built"; typed "type e" 'keystroke "e"'; press 'keystroke "u" using control down'
say "a list, over 3 seconds"; type_line "sh $W/list"; heard 14; under
say "a line drawn again and again"; type_line "sh $W/spin"; heard 26; under; sleep 2
say "a password"; type_line "read -rs p"; typed "a key of it" 'keystroke "k"'; events 'key code 36' > /dev/null
typed "Command-F" 'keystroke "f" using command down'; typed Escape 'key code 53'
say "another pane beside it prints"; type_line "clear; sleep 3; sh $W/list"; press 'keystroke "d" using command down'; sleep 1; heard 14; under
typed "type e there" 'keystroke "e"'; end
exit 0
