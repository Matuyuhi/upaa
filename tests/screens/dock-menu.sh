#!/bin/bash
# The menu of upaa's icon in the Dock, while another app is in front (#808): a tab where Claude Code waits comes to the front
# from a minimized window with what it waits for in its item, and New Window opens one in front. Claude Code is a stand-in
# that says it waits. Also takes the menu's picture.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# picture, before the steps that launch copies of upaa, whose icons the Dock keeps.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(cd "$(mktemp -d)" && pwd -P)"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/config/upaa" "$work/claude"
printf '%s\n' 'mascot = false' 'notifications = false' 'remote-control = true' > "$work/config/upaa/config"
cat > "$work/waiting" <<'SH'
clear
printf '\033]0;Fix the login\a\033]7501;state=blocked:kind=permission:app=claude-code:msg=UnVuIHppZyBidWlsZCB0ZXN0Pw==\a'
exec sleep 600
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude"

icon='UI element "upaa" of list 1 of process "Dock"'
waiting='Fix the login · Waiting for permission'
stop() { echo "wrong: $1"; screencapture -x "$pictures/dock-menu-failed.png"; exit 1; }
minimized() { [ "$(events "value of attribute \"AXMinimized\" of window 1 of $process" 2>/dev/null)" = "$1" ]; }
has_two_windows() { [ "$(events "count windows of $process" 2>/dev/null)" = 2 ]; }
finder_in_front() { [ "$(events 'frontmost of process "Finder"' 2>/dev/null)" = true ]; }
has_item() { [ "$(events "exists menu item \"$1\" of menu 1 of $icon" 2>/dev/null)" = true ]; }
# Opens the menu from Finder, until it has the item ($1).
open_menu() {
  osascript -e 'tell application "Finder" to activate'
  reached finder_in_front || stop 'Finder did not come to the front'
  events "perform action \"AXShowMenu\" of $icon" > /dev/null
  reached has_item "$1" || stop "the menu has no $1, but: $(events "name of menu items of menu 1 of $icon")"
}
pick() { events "click menu item \"$1\" of menu 1 of $icon" > /dev/null; }

defaults delete "$domain" 2>/dev/null || true
start -ApplePersistenceIgnoreState YES
type_line "sh $work/waiting"
reached upaa focus --waiting || stop 'no tab waits'
press 'keystroke "m" using command down'
reached minimized true || stop 'the window was not minimized'

open_menu "$waiting"
IFS=', ' read -r x y width height <<< "$(events "get {position, size} of menu 1 of $icon")"
shoot "$pictures/dock-menu.png" 1 -x -R "$x,$y,$width,$height"
pick "$waiting"
reached in_front || stop 'upaa did not come to the front with the waiting tab'
reached minimized false || stop 'the window of the waiting tab stays in the Dock'

open_menu 'New Window'
pick 'New Window'
reached has_two_windows || stop 'New Window opened no window'
reached in_front || stop 'upaa did not come to the front with the new window'
echo 'ok: the waiting tab and a new window came to the front from the Dock'
