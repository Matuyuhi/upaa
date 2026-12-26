#!/bin/bash
# Two upaas that run at the same time, as an installed one and one built in a checkout, keep their tabs in the same place
# (#589). One quits while the other goes on, which is then killed. Fails unless File > Reopen Tabs from Last Time of the
# next launch opens the tabs of both, each in a window of its own.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
closed="$HOME/Library/Caches/$domain/closed-tabs"
work="$(mktemp -d)"
started=
pid=
trap 'for one in $started $pid; do kill "$one" 2>/dev/null || true; done; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$closed"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"

stop() { echo "$1"; exit 1; }
# Without the windows that macOS kept from an earlier step, which would come back beside its own.
launch() { start -ApplePersistenceIgnoreState YES; }
# The folders of the panes, a line for each window.
folders() { upaa list | awk -F '\t' '{ windows[$2] = windows[$2] $5 " " } END { for (window in windows) print windows[window] }' | sort; }
folders_are() { [ "$(folders)" = "$1" ]; }
is_kept() { defaults export "$domain" - | grep -qF "<string>$1</string>"; }
# Goes to the folder in the only pane of $process, and waits until it is kept for the next launch.
go_to() {
  events "set frontmost of $process to true" > /dev/null
  reached in_front || stop "upaa did not come to the front for $1"
  type_line "cd $1"
  reached folders_are "$1 " || stop "could not go to $1: $(folders)"
  reached is_kept "$1" || stop "$1 was not kept"
}

defaults delete "$domain" 2>/dev/null || true
rm -rf "$closed"
defaults write "$domain" NSQuitAlwaysKeepsWindows -bool false
launch
quits="$pid"
started="$quits"
go_to /usr/bin
launch
goes_on="$pid"
started="$quits $goes_on"
go_to /usr/lib

pid="$quits"
events "click menu item \"Quit upaa\" of menu 1 of menu bar item 2 of menu bar 1 of (first process whose unix id is $pid)" > /dev/null
reached ended || stop 'the first upaa did not quit'
# The other keeps its panes again after that.
pid="$goes_on"
process="(first process whose unix id is $pid)"
go_to /usr/share
kill -9 "$pid"
wait "$pid" || true

started=
launch
press "click (first menu item of menu 1 of menu bar item \"File\" of menu bar 1 of $process whose name contains \"from Last Time\")" > /dev/null
reached folders_are "$(printf '%s \n' /usr/bin /usr/share)" || stop "the tabs of both did not come back: $(folders)"
echo 'ok: the tabs of both came back'
