#!/bin/bash
# TEMPORARY: か typed a second after Japanese input is chosen in three ways (its key, the menu bar's input menu, another
# program), in an app that was just started (#679). $1 is upaa or textedit, $2 how many seconds long.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
echo 'mascot = false' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
kotoeri=com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
in_letters() { ! in_japanese; }
cat > "$work/hear" <<SH
IFS= read -r word
printf %s "\$word" > "$work/word-\$1"
SH
# As su: asks, hides what is typed, and then hears a word. The question is what upaa looks at the pane for.
cat > "$work/ask" <<SH
until test -e "$work/go-\$1"; do sleep 0.1; done
stty -echo; printf 'Password:'; IFS= read -r _; stty echo; echo
. "$work/hear"
SH
"$work/input" "$kotoeri" > /dev/null; "$work/input" com.apple.keylayout.US > /dev/null
defaults write com.apple.TextInputMenu visible -bool true
killall TextInputMenuAgent 2> /dev/null; sleep 2
# Where the input menu is, and what it has.
menu_owner=
for name in TextInputMenuAgent ControlCenter "Control Center" SystemUIServer; do
  for bar in 1 2; do
    items="$(osascript -e "tell application \"System Events\" to tell process \"$name\" to get description of every menu bar item of menu bar $bar" 2> /dev/null)" || continue
    echo "MENU $name bar $bar: $items"
    [ "$name" = TextInputMenuAgent ] && [ -n "$items" ] && menu_owner="$name" menu_bar=$bar
  done
done
extra="menu bar item 1 of menu bar $menu_bar"
in_menu() { osascript -e "tell application \"System Events\" to tell process \"$menu_owner\" to $1" 2>&1 < /dev/null; }
# Opens the menu, and presses its item for Japanese: the one whose name, description or identifier says so, or else the
# item after the layout that is on. The menu stays open while its item is looked for.
from_menu() {
  in_menu "click $extra" > /dev/null &
  local names i=0 name opening=$!
  for _ in $(seq 20); do names="$(in_menu "get name of every menu item of menu 1 of $extra")"; [[ "$names" = *,* ]] && break; sleep 0.1; done
  [ "$n" -gt 6 ] || { echo "names: $names"; echo "titles: $(in_menu "get title of every menu item of menu 1 of $extra")"; echo "descriptions: $(in_menu "get description of every menu item of menu 1 of $extra")"; echo "values: $(in_menu "get value of attribute \"AXIdentifier\" of every menu item of menu 1 of $extra")"; }
  while IFS= read -r name; do
    i=$((i + 1))
    case "$name" in *Hiragana*|*ひらがな*|*Romaji*|*ローマ字*) in_menu "click menu item $i of menu 1 of $extra" > /dev/null; echo "clicked $i $name"; wait "$opening"; return ;; esac
  done < <(echo "$names" | awk -F', ' '{ for (i = 1; i <= NF; i++) print $i }')
  echo "nothing to click"; events 'key code 53'; wait "$opening"
}
choose() {
  case "$1" in
    key) press 'key code 104' ;;
    menu) from_menu > "$work/menu"; [ "$n" -gt 6 ] || sed "s/^/MENU $n /" "$work/menu" ;;
    outside) "$work/input" "$kotoeri" > /dev/null ;;
  esac
}
has_word() { [ -e "$work/word-$n" ]; }
n=0
round() {
  local way="$1" asks="$2" log="$work/log" word on=on
  n=$((n + 1))
  "$work/input" com.apple.keylayout.US > /dev/null
  if [ "$KIND" = textedit ]; then
    open -a TextEdit; reached pgrep -x TextEdit > /dev/null; pid="$(pgrep -x TextEdit)"; process="(first process whose unix id is $pid)"
    reached has_window 2> /dev/null; [ "$(events "exists text area 1 of scroll area 1 of window 1 of $process")" = true ] || { press 'keystroke "n" using command down'; sleep 1; }
    press 'delay 0.1'; choose "$way"; reached in_japanese 2> /dev/null || on=off; sleep 1
    for key in 40 0 36; do events "key code $key"; done; sleep 0.7
    word="$(events "get value of text area 1 of scroll area 1 of window 1 of $process" 2>&1 | tr '\n' '|')"
    kill -KILL "$pid"; sleep 0.4
  else
    rm -f "$log"; start -ApplePersistenceIgnoreState YES 2>> "$log"
    if [ "$asks" = asks ]; then type_line "sh $work/ask $n"; else type_line "sh $work/hear $n"; fi
    sleep 0.3; choose "$way"; reached in_japanese 2> /dev/null || on=off
    if [ "$asks" = asks ]; then
      touch "$work/go-$n"; reached in_letters 2> /dev/null || on="$on, letters never came"
      events 'key code 36'; reached in_japanese 2> /dev/null || on="$on, Japanese did not come back"
    fi
    sleep 1; echo "EV ## か" >> "$log"
    for key in 40 0 36 36; do events "key code $key"; done
    for _ in $(seq 15); do has_word && break; sleep 0.2; done; has_word || { events 'key code 36'; sleep 1; }
    word="$(cat "$work/word-$n" 2> /dev/null || echo none)"
    kill "$pid"; wait "$pid" 2> /dev/null
  fi
  echo "WAYS $KIND $asks $way ($on): $word"
  if [ "$KIND" = upaa ] && { [ "$word" != か ] || [ "$n" -le 6 ]; }; then
    grep -E '^EV|IMKCF' "$log" | cut -c1-120 | awk '/IMKCF/ || p; /EV ## か/ {p = 1}' | sed "s/^/LOG $n $way $asks /"
  fi
}
KIND="$1"
while [ "$SECONDS" -lt "$2" ]; do
  for way in menu outside menu key; do
    round "$way" plain
    [ "$KIND" = textedit ] || round "$way" asks
  done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "WAYS end"
