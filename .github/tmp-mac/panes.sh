#!/bin/bash
# What a pane gives through accessibility, what VoiceOver says, and how Terminal.app does.
. tests/screens/keys.sh
T="$PWD/.github/tmp-mac"; W="$(mktemp -d)"; built="$PWD/build/upaa.app"
swiftc -O -o "$W/read" "$T/read.swift" || exit 1
ev() { events "$1" > /dev/null || echo "could not: $1"; }
say() { echo "== $*"; }
stop() { echo "STOPPED $1"; }
mkdir -p "$W/config/upaa" "$W/zsh"; printf '%s\n' 'mascot = false' 'notifications = false' > "$W/config/upaa/config"
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$W/zsh/.zshrc"; echo "PS1='%% '" >> "$W/zsh/.zshrc"
sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config" ZDOTDIR="$W/zsh"
begin() { defaults delete com.matuyuhi.upaa 2>/dev/null; start -ApplePersistenceIgnoreState YES; ev "set frontmost of $process to true"; sleep 1; }
finish() { kill "$pid"; wait "$pid" 2>/dev/null; }
printf '%s\n' '#!/bin/sh' 'clear; i=0; while [ $i -lt 300 ]; do echo "line $i of the scrollback"; i=$((i+1)); done; echo "alpha beta"; printf "last> "; read x' > "$W/fill.command"; chmod +x "$W/fill.command"

say "Terminal.app"; open -a Terminal "$W/fill.command"; sleep 5
term="$(pgrep -x Terminal)"; "$W/read" "$term"; "$W/read" time "$term" 200
for trial in nested hoisted; do
  say "upaa, $trial"; app="$built" UPAA_AX=$trial; export UPAA_AX; begin
  type_line "$W/fill.command"; sleep 3; "$W/read" "$pid"
  press 'keystroke "f" using command down'; sleep 1; say "with the find bar"; "$W/read" "$pid" | grep -E "AXRole |AXDescription|children|in AX"; press 'key code 53'
  finish
done
# footprint cannot look into an app with the hardened runtime.
ditto "$built" "$W/plain/upaa.app"; codesign --force --sign - "$W/plain/upaa.app"
say "time at the largest size"; UPAA_AX=nested; app="$W/plain/upaa.app"; begin
ev "set position of window 1 of $process to {0, 30}"; ev "set size of window 1 of $process to {4000, 4000}"; sleep 1
printf '%s\n' 'tput cols; tput lines; n=$(tput lines); clear; for i in $(seq $n); do printf "%.0s0123456789" $(seq $(($(tput cols) / 10))); [ $i = $n ] || echo; done; sleep 30' > "$W/full.sh"
type_line "bash $W/full.sh"; sleep 3; "$W/read" "$pid" | grep -E "AXNumber|AXVisible"
"$W/read" time "$pid" 20 > /dev/null; footprint "$pid" | grep -iE "footprint:|phys_footprint" | head -2
"$W/read" time "$pid" 1000; footprint "$pid" | grep -iE "footprint:|phys_footprint" | head -2; ps -o time= -p "$pid"; finish

. "$T/setup-vo.sh"
key() { say "$1"; press "$2"; heard "${3:-6}"; }
for trial in released nested nested-quiet hoisted; do
  export UPAA_AX="${trial%-quiet}" UPAA_AX_CURSOR=; case $trial in *quiet) UPAA_AX_CURSOR=off ;; esac
  app="$built"; [ $trial != released ] || app="$W/released/upaa.app"
  if [ $trial = released ]; then gh release download v1.21.0 -R "$GITHUB_REPOSITORY" -p '*.zip' -D "$W/zip"; ditto -x -k "$W"/zip/*.zip "$W/released"; fi
  say "######## VoiceOver, $trial"; begin; heard; under
  say "output"; type_line "clear; echo alpha beta; echo gamma delta"; heard 8
  key "type e" 'keystroke "e"'; key "type c" 'keystroke "c"'; key "type h" 'keystroke "h"'; key "space" 'keystroke " "'
  key Left 'key code 123'; key "Left again" 'key code 123'; key "Option-Left" 'key code 123 using option down'; key "Control-U" 'keystroke "u" using control down'
  key "Up, the last command" 'key code 126'; key "Control-U" 'keystroke "u" using control down'
  key "Command-A" 'keystroke "a" using command down'
  say "output by itself"; type_line "sleep 3; echo later on; sleep 2; echo and more"; sleep 2; heard 30
  say "into the text and on"; vo 'tell vo cursor to move into item' > /dev/null; under; walk 4; vo 'tell vo cursor to move out of item' > /dev/null; under
  say "to the next items"; walk 5
  key "Command-F" 'keystroke "f" using command down'; under; walk 4; key Escape 'key code 53'; under
  say "a password"; type_line "read -rs p"; sleep 1; key "a key of it" 'keystroke "k"'; ev 'key code 36'
  finish
done
