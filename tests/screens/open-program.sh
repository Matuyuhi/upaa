#!/bin/bash
# A program opened with upaa, as Finder's Open With and `open -a` do it, runs in a new tab in its folder once the user agrees
# (#252). While upaa asks, nothing runs and the panes and the upaa command go on (#748). Which button runs it is in
# RunQuestionTests.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(cd "$(mktemp -d)" && pwd -P)"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
printf '%s\n' '#!/bin/sh' "pwd > '$work/ran'" > "$work/hello.command"
chmod +x "$work/hello.command"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"

stop() { echo "wrong: $1"; exit 1; }
asks() { [ "$(events "exists $question" 2>/dev/null)" = true ]; }

start -ApplePersistenceIgnoreState YES
question="(first window of $process whose subrole is \"AXDialog\")"
open -a "$app" "$work/hello.command"
reached asks || stop 'upaa did not ask before it runs a program'
upaa list > "$work/list" &
reached test -s "$work/list" || stop 'upaa stands still while it asks'
[ ! -e "$work/ran" ] || stop 'the program ran before the answer'
events "click button \"Run\" of $question" > /dev/null
reached test -s "$work/ran" || stop 'the program did not run'
[ "$(cat "$work/ran")" = "$work" ] || stop "the program ran in $(cat "$work/ran")"
echo 'ok: upaa asked, went on meanwhile, and ran the program in its folder'

# TEMPORARY (#751): what upaa does when the last pane's shell ends under the question and the answer is Cancel.
rm "$work/ran"
type_line 'exit'
sleep 1
open -a "$app" "$work/hello.command"
reached asks || stop 'upaa did not ask the second time'
echo "probe: shells $(pgrep -P "$pid" | tr '\n' ' ')"
pkill -HUP -P "$pid" || true
sleep 3
echo "probe: windows under the question: $(events "get {name, subrole} of every window of $process")"
events "click button \"Cancel\" of $question" > /dev/null
sleep 5
if kill -0 "$pid" 2> /dev/null; then echo "probe: upaa stays, windows: $(events "get name of every window of $process")"; else echo 'probe: upaa quit'; fi
