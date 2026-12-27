#!/bin/bash
# Temporary (#730): what makes osascript wait for how long. Taken out again before the review.
. "$(dirname "$0")/keys.sh"

work="$(mktemp -d)"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
trap 'kill -CONT "$pid"; kill "$pid"; pkill -CONT -x "System Events"; sudo pkill -CONT -x tccd; sudo pkill -CONT -x appleeventsd' EXIT
stop() { echo "wrong: $1"; exit 1; }
# Runs an osascript without the shared limit, for up to $2 seconds, and says how long it took and what it said.
ask() {
  local name="$1" limit="$2" from said status=0; shift 2
  from="$(date +%s)"
  said="$(perl -e 'alarm shift; exec @ARGV' "$limit" /usr/bin/osascript "$@" 2>&1)" || status=$?
  echo "RESULT $name: $(($(date +%s) - from)) s, status $status, said: $said"
}
se() { pgrep -x 'System Events' | tr '\n' ' '; }
app="$PWD/build/upaa.app"
start -ApplePersistenceIgnoreState YES
events 'get quit delay'
to_se='tell application "System Events" to'
ask 'all well' 20 -e "$to_se count windows of $process"

echo '== upaa does not answer'
kill -STOP "$pid"
ask 'upaa stopped, count windows' 140 -e "$to_se count windows of $process"
ask 'upaa stopped, entire contents' 140 -e "$to_se get entire contents of window 1 of $process"
ask 'upaa stopped, key code' 140 -e "$to_se key code 36"
ask 'upaa stopped, press' 140 -e 'tell application "System Events"' -e "set frontmost of $process to true" \
  -e 'repeat 50 times' -e "if frontmost of $process then" -e 'keystroke "a"' -e 'return' -e 'end if' -e 'delay 0.1' -e 'end repeat' \
  -e 'error "not in front"' -e 'end tell'
kill -CONT "$pid"
reached has_window

echo '== System Events ends'
for _ in 1 2 3; do
  before="$(se)"; pkill -KILL -x 'System Events'
  ask "System Events killed just before (was $before)" 30 -e "$to_se count windows of $process"
done
for _ in 1 2 3; do
  before="$(se)"; /usr/bin/osascript -e 'tell application "System Events" to quit'
  ask "System Events told to quit just before (was $before, is $(se))" 30 -e "$to_se count windows of $process"
done
for wait in 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0; do
  (sleep "$wait"; pkill -KILL -x 'System Events') &
  ask "System Events killed after $wait s in the middle of a loop" 30 -e 'tell application "System Events"' -e 'repeat 2000 times' \
    -e "get frontmost of $process" -e 'end repeat' -e 'end tell'
  wait $!
done
pkill -STOP -x 'System Events'
(sleep 3; pkill -KILL -x 'System Events') &
ask 'System Events stopped, then killed after 3 s with the question under way' 140 -e "$to_se count windows of $process"
ask 'all well again' 30 -e "$to_se count windows of $process"
pkill -STOP -x 'System Events'
ask 'System Events stopped' 140 -e "$to_se count windows of $process"
pkill -CONT -x 'System Events'

echo '== what macOS uses in between'
for daemon in tccd appleeventsd; do
  sudo pkill -STOP -x "$daemon"
  ask "$daemon stopped" 135 -e "$to_se count windows of $process"
  sudo pkill -CONT -x "$daemon"
done
ask 'all well again' 30 -e "$to_se count windows of $process"

echo '== what the shared limit writes'
cat > "$work/one.sh" <<SH
set -euo pipefail
. "$PWD/tests/screens/keys.sh"
osascript_limit=4 process='$process'
trap 'echo "cleaned up"' EXIT
reached has_window && echo "went on, wrong"
SH
pkill -STOP -x 'System Events'
from="$(date +%s)"
status=0; bash "$work/one.sh" || status=$?
echo "RESULT the shared limit: $(($(date +%s) - from)) s, status $status"
