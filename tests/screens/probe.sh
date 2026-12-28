#!/bin/bash
# TEMPORARY (#751): whether a link's menu in the links panel outlives its window, and what upaa does then.
set -euo pipefail
. "$(dirname "$0")/keys.sh"
here="$PWD/$(dirname "$0")"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(cd "$(mktemp -d)" && pwd -P)"
pid=
trap 'events "key up control" || true; [ -z "$pid" ] || kill -9 "$pid" 2>/dev/null || true; chmod -R u+w "$work"; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' 'link-trusted-domain = example.com' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
stop() { echo "probe: wrong: $1"; picture stop; exit 1; }
picture() {
  screencapture -x -t jpg "$work/$1.jpg"; sips -Z 1000 -s formatOptions 50 "$work/$1.jpg" > /dev/null
  echo "PICTURE-BEGIN $1"; base64 -b 200 -i "$work/$1.jpg"; echo "PICTURE-END $1"
}
count() { [ "$(events "count windows of $process" 2>/dev/null)" = "$1" ]; }
start -ApplePersistenceIgnoreState YES
# A link that cannot be taken out of the config file brings up the alert.
chmod 500 "$work/upaa"
press 'keystroke "n" using command down'
reached count 2 || stop 'no second window'
reached prompted 2 || stop 'no second prompt'
type_line "echo https://example.com/probe ; until test -e $work/go; do sleep 0.1; done; exit"
press 'keystroke "j" using {command down, shift down}'
at=
found() { at="$(place AXStaticText value "$title")" && [ -n "$at" ]; }
title=/probe
reached found || stop "no link $title"
picture panel
read -r x y <<< "$at"
events 'key down control'
swift "$here/pointer.swift" "$x" "$y" click
events 'key up control'
sleep 1
picture menu
touch "$work/go"
sleep 4
echo "probe: panes after the shell ended: $( (upaa list || true) | wc -l)"
picture menu-after
events 'key code 126' ; sleep 0.5; events 'key code 36'
sleep 3
picture chosen
echo "probe: windows: $(events "get {name, subrole} of every window of $process" || true)"
echo "probe: texts: $(events "get value of every static text of window 1 of $process" || true)"
upaa list > "$work/list" 2>&1 &
if reached test -s "$work/list"; then echo 'probe: upaa answers'; else echo 'probe: upaa stands still'; fi
