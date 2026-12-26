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
for n in 1 2 3; do fresh $n; done
export ZDOTDIR="$W/zsh"
trial "before VoiceOver" "$built"; end
. "$T/setup-vo.sh"
trial "ran before, the first app since VoiceOver began" "$built"; typed "type ec" 'keystroke "e"'; typed "type c" 'keystroke "c"'; end
for n in 1 2 3; do
  trial "never ran, $n" "$W/copy-$n.app"; typed "type e" 'keystroke "e"'; typed "type c" 'keystroke "c"'
  osascript -e 'tell application "Finder" to activate'; sleep 1; osascript -e "tell application \"System Events\" to set frontmost of $process to true"; sleep 1
  typed "after another app was in front, type x" 'keystroke "x"'; typed "type y" 'keystroke "y"'; end
  trial "ran once, $n" "$W/copy-$n.app"; typed "type e" 'keystroke "e"'; typed "type c" 'keystroke "c"'; end
done
trial "text selected by VoiceOver" "$built"; type_line "clear; echo alpha beta"; sleep 1
for _ in 1 2 3; do vo "tell vo cursor to move left" > /dev/null; done; under
vo "tell vo cursor to select" ; xcrun swift "$T/read.swift" "$pid" | grep "Selected"; end
exit 0
