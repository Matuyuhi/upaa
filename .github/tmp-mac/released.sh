#!/bin/bash
# TEMPORARY: the released 1.26.0 updates itself to the released 1.27.0, which has the hardened runtime, opens again and
# runs a shell; and what codesign says of the released app.
set -euo pipefail
. tests/screens/keys.sh
old=v1.26.0 new=v1.27.0
work="$(mktemp -d)"
app="$HOME/Applications/upaa.app"
executable="$app/Contents/MacOS/upaa"
stop() { echo "REL stopped: $1"; events "get entire contents of every window of $process" 2>&1 | cut -c1-900 || true; screencapture -x "$work/stop.png" || true; exit 1; }
trap 'pkill -f "Applications/upaa.app/Contents/MacOS/upaa" || true' EXIT
signature() { codesign -dv "$1" 2>&1 | grep -E 'flags|Runtime' | sed "s/^/REL $2: /"; }

csrutil status | sed 's/^/REL /'
mkdir -p "$HOME/.config/upaa"; echo 'remote-control = true' > "$HOME/.config/upaa/config"  # for upaa list
UPAA_VERSION=$old sh install.sh | tail -2
echo "REL installed $("$executable" --version)"; signature "$app" 1.26.0
start -ApplePersistenceIgnoreState YES -updateCheck.latestTag $new
type_line "echo before > $work/before"; reached test -e "$work/before" || stop 'the shell of 1.26.0 did not run'
events "click menu item \"Update and Restart…\" of menu 1 of menu bar item 2 of menu bar 1 of $process" > /dev/null 2>&1 &
reached eval '[ "$(events "exists button \"Update and Restart\" of window 1 of $process" 2>/dev/null)" = true ]' || stop 'the menu did not ask'
events "click button \"Update and Restart\" of window 1 of $process" > /dev/null 2>&1 || true
first=$pid
reached ended || reached ended || reached ended || stop 'upaa did not quit'
again() { pid="$(pgrep -f 'Applications/upaa.app/Contents/MacOS/upaa' | grep -vx "$first" | head -1)"; [ -n "$pid" ]; }
reached again || stop 'upaa did not open again'
process="(first process whose unix id is $pid)"
reached has_window || stop 'the new upaa shows no window'
echo "REL after Update and Restart: $("$executable" --version), and it runs as $(ps -o command= -p "$pid")"
sleep 1; reached eval 'upaa list > "$work/list"' || stop 'upaa list does not answer'
sed 's/^/REL list: /' "$work/list" | head -3
type_line "echo after > $work/after"; reached test -e "$work/after" || stop 'the shell of the new upaa did not run'
echo 'REL its shell ran a command'
signature "$app" 1.27.0
codesign --verify --strict --verbose=2 "$app" 2>&1 | sed 's/^/REL verify: /'
codesign -d --entitlements - --xml "$app" 2> /dev/null | grep -o '<key>[^<]*</key><true/>' | sed 's/^/REL entitlement: /'
codesign -dv "$pid" 2>&1 | grep -E 'flags|Status' | sed 's/^/REL running: /' || true
printf '%s\n' '#include <stdio.h>' '__attribute__((constructor)) static void loaded(void) { puts("loaded"); }' > "$work/library.c"
cc -dynamiclib -o "$work/library.dylib" "$work/library.c"
echo "REL with a library from outside: $(DYLD_INSERT_LIBRARIES="$work/library.dylib" "$executable" --version 2>&1 | tr '\n' ' ')"
UPAA_APP_DIR="$work/latest" UPAA_BIN_DIR="$work/bin" sh install.sh > /dev/null
echo "REL install.sh without a version: $("$work/latest/upaa.app/Contents/MacOS/upaa" --version)"
printf '\n\033[38;2;255;159;10m⚠ ed25519\033[0m\n' > "$work/mark"
"$executable" --snapshot "$work/mark.png" --command "cat '$work/mark'" || true
swift .github/tmp-mac/mark.swift "$work/mark.png" || true
echo 'REL end'
