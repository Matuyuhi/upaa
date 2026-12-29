#!/bin/bash
# Temporary, not to be merged: what happens to a window in the Dock when the upaa command, or its question, wants it.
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
minimized() { events "get value of attribute \"AXMinimized\" of window 1 of $process"; }
is_minimized() { [ "$(minimized)" = "$1" ]; }
hide() { events "set value of attribute \"AXMinimized\" of window 1 of $process to true" > /dev/null; reached is_minimized true || echo 'probe: the window did not go into the Dock'; }

start -ApplePersistenceIgnoreState YES
id="$(upaa list | cut -f 1)"
hide
upaa focus --pane "$id"
if reached is_minimized false; then echo 'probe: focus brings the window out of the Dock'; else echo "probe: WRONG focus leaves the window in the Dock ($(minimized))"; fi
events "set value of attribute \"AXMinimized\" of window 1 of $process to false" > /dev/null
reached is_minimized false
hide
upaa read --pane "$id" > "$work/read" 2>&1 &
reading=$!
if reached has_sheet; then echo "probe: the question shows, in the Dock: $(minimized)"; else echo "probe: WRONG no question, in the Dock: $(minimized), read: $(cat "$work/read")"; fi
if reached is_minimized false; then echo 'probe: the question brings the window out of the Dock'; else echo 'probe: WRONG the question stays in the Dock'; fi
screencapture -x "$1/probe.png"
kill "$reading" 2>/dev/null
echo 'probe: end'
