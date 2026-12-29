#!/bin/bash
# Temporary, not to be merged: what a paste does while a question of macOS's own kind shows.
set -uo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
trap 'kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
stop() { echo "probe: $1"; exit 1; }
got() { echo "probe: $1: the program has: $(cat -v "$work/typed")"; }
printf '%s\n' 'stty -icanon -echo' "exec tee '$work/typed'" > "$work/program"

start -ApplePersistenceIgnoreState YES
type_line "sh $work/program"
reached test -e "$work/typed" || stop 'the program did not start'
press 'keystroke "0"'
sleep 1
got 'typed 0'
upaa read --pane "$(upaa list | cut -f 1)" > /dev/null 2>&1 &
reading=$!
reached has_sheet || stop 'no question'
printf 'SHEET' | pbcopy
press 'keystroke "v" using command down'
press 'keystroke "x"'
sleep 2
got 'Cmd-V and x at a sheet'
press 'key code 53'
kill "$reading" 2>/dev/null
sleep 1
printf 'two\nlines' | pbcopy
press 'keystroke "v" using command down'
sleep 2
echo "probe: windows: $(events "get name of windows of $process")"
printf 'MODAL' | pbcopy
press 'keystroke "v" using command down'
press 'keystroke "x"'
sleep 2
got 'Cmd-V and x at an alert'
screencapture -x "$1/probe.png"
press 'key code 53'
sleep 1
got 'the end'
