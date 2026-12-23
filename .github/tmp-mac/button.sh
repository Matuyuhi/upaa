#!/bin/bash
# What takes the update notice's button away, in the released apps with a stand-in installer. Only prints what it sees.
set -uo pipefail
domain=com.matuyuhi.upaa
W="$(cd "$(mktemp -d)" && pwd -P)"
executable="${W##*/}/.*upaa.app/Contents/MacOS/upaa"
mkdir -p "$W/config/upaa"; echo 'mascot = false' > "$W/config/upaa/config"
ev() { osascript -e "tell application \"System Events\" to $1"; }
reached() { for _ in $(seq 40); do "$@" && return; sleep 0.2; done; return 1; }
has() { [ "$(ev "exists $1 of $process" 2>/dev/null)" = true ]; }
no() { ! has "$1"; }
ended() { ! kill -0 "$pid" 2>/dev/null; }
# Does $3 with the button in $1 that says $2.
button() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of '"$1"')' -e 'try' \
    -e 'set texts to {name of candidate, description of candidate, help of candidate}' \
    -e 'if role of candidate is "AXButton" and texts contains "'"$2"'" then return '"$3" \
    -e 'end try' -e 'end repeat' -e 'error "no button"' -e 'end tell' 2> /dev/null
}
# The window with the notice is the one that has a toolbar; an alert has none.
state() {
  ended && { echo "   $1: upaa has ended"; return; }
  local windows notice= bar= item
  windows="$(ev "count windows of $process" 2>/dev/null)"
  for n in $(seq "${windows:-0}"); do
    has "sheet 1 of window $n" && notice="$notice open"
    has "toolbar 1 of window $n" && { button "toolbar 1 of window $n" "$available" 'role of candidate' > /dev/null && bar="$bar yes" || bar="$bar NO"; }
  done
  item="$(ev "get enabled of menu item \"$menu\" of menu 1 of menu bar item 2 of menu bar 1 of $process" 2>/dev/null || echo none)"
  echo "   $1: notice:${notice:- closed}, toolbar button:${bar:- ?}, menu item enabled: $item"
}
start() {
  rm -f "$W/asked" "$W/go"
  defaults delete "$domain" 2>/dev/null
  defaults write "$domain" updateCheck.latestTag v99.0.0
  XDG_CONFIG_HOME="$W/config" "$app/Contents/MacOS/upaa" -AppleLanguages "($lang)" -ApplePersistenceIgnoreState YES > /dev/null 2>&1 &
  pid=$!; process="(first process whose unix id is $pid)"
  reached has 'window 1' || echo '   no window'
  ev "set frontmost of $process to true"
  reached button 'toolbar 1 of window 1' "$available" 'click candidate' > /dev/null || echo '   no button at launch'
  reached has 'sheet 1 of window 1' || echo '   no notice'
  sleep 1
}
finish() { pkill -f "$executable"; wait "$pid" 2>/dev/null; sleep 1; }
confirm() { reached button 'sheet 1 of window 1' "$update" 'click candidate' > /dev/null & sleep 2; }
away() { osascript -e 'tell application "Finder" to activate'; sleep 2; }
back() { ev "set frontmost of $process to true"; sleep 1; }
words() {
  if [ "$1" = ja ]; then available='アップデートがあります' update='アップデートして再起動' menu='アップデートして再起動…' cancel='キャンセル' quit='終了'
  else available='Update Available' update='Update and Restart' menu='Update and Restart…' cancel='Cancel' quit='Quit'; fi
}
for version in v1.13.1 v1.14.0; do
  gh release download "$version" -R Matuyuhi/upaa -p '*.zip' -D "$W/zip-$version"
  mkdir -p "$W/$version"; ditto -x -k "$W/zip-$version"/*.zip "$W/$version"
  app="$(find "$W/$version" -maxdepth 2 -name upaa.app)"
  printf '%s\n' '#!/bin/sh' "echo \"\$@\" > '$W/asked'" "until [ -e '$W/go' ] || [ ! -d '$W' ]; do sleep 0.1; done" "[ \"\$(cat '$W/go')\" != fail ]" > "$app/Contents/Resources/bin/upaa"
  codesign --force --sign - "$app" 2>/dev/null
  for lang in en ja; do
    words "$lang"
    echo "##### $version $lang"
    echo '1 the notice open, another app in front, and back'
    start; state 'at first'; away; state 'behind Finder'; back; state 'back'
    echo '2 another window of upaa in front'
    ev 'keystroke "n" using command down'; sleep 2; state 'two windows'
    finish
    echo '3 the question, another app in front, back, then Cancel'
    start; confirm; state 'the question'; away; state 'behind Finder'; back; button 'window 1' "$cancel" 'click candidate' > /dev/null; sleep 1; state 'after Cancel'
    echo '4 the question, then Escape, and Escape again'
    confirm; state 'the question'; ev 'key code 53'; sleep 1; state 'after Escape'; ev 'key code 53'; sleep 1; state 'after Escape again'
    finish
    [ "$lang" = en ] || continue
    echo '5 narrower and narrower'
    start; ev 'key code 53'; sleep 1; finish; start
    for width in 1200 900 760 640 520 400 300; do ev "set size of window 1 of $process to {$width, 500}" 2>/dev/null; sleep 1; state "$width wide, really $(ev "get size of window 1 of $process" 2>/dev/null)"; done
    finish
    echo '6 the update fails'
    start; confirm; button 'window 1' "$update" 'click candidate' > /dev/null; sleep 1; echo fail > "$W/go"; sleep 2; state 'the alert'; ev 'key code 36'; sleep 1; state 'after it'
    finish
    echo '7 installed, with nothing else running'
    start; confirm; button 'window 1' "$update" 'click candidate' > /dev/null; sleep 1; echo ok > "$W/go"; sleep 4; state 'installed'
    finish
    echo '8 a program started during the update, then the quit is kept back'
    start; confirm; button 'window 1' "$update" 'click candidate' > /dev/null; sleep 1
    ev 'keystroke "n" using command down'; sleep 2; ev 'keystroke "sleep 600"'; ev 'key code 36'; sleep 2; state 'during the update'
    echo ok > "$W/go"; sleep 3; state 'installed'; echo "   the front window's buttons: $(ev "get name of buttons of window 1 of $process" 2>/dev/null)"
    button 'window 1' "$cancel" 'click candidate' > /dev/null; sleep 1; state 'after Cancel'
    finish
  done
done
defaults delete "$domain" 2>/dev/null; rm -rf "$W"; exit 0
