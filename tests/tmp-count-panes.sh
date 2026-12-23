#!/bin/bash
# One-time check for #588: how many panes upaa alone opens, started as the Finder starts it, and what stops it.
set -uo pipefail
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' 'claude = false' > "$work/upaa/config"
launchctl limit maxfiles
echo "shell: $(ulimit -n), $(sysctl kern.tty.ptmx_max kern.maxfilesperproc | tr '\n' ' ')"
open -n --env XDG_CONFIG_HOME="$work" --env UPAA_NO_UPDATE_CHECK=1 "$app"
sleep 8
pid="$(pgrep -n -f "$app/Contents/MacOS/upaa")"
export UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock"
upaa="$app/Contents/Resources/bin/upaa"
files() { lsof -a -p "$pid" -d '^cwd,^txt,^mem' 2>/dev/null | tail -n +2 | wc -l | tr -d ' '; }
first="$("$upaa" list | head -1 | cut -f 1)"
echo "with 1 pane: $(files) files"
count=1
while [ "$count" -lt 120 ] && "$upaa" new-tab --pane "$first" > /dev/null 2> "$work/said"; do count=$((count + 1)); done
echo "panes: $count, files: $(files), said: $(cat "$work/said")"
"$upaa" list | sed -n '$p' | cut -f 1 | xargs -I{} ps -o pid,command -p {}
kill "$pid"
