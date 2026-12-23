#!/bin/bash
# Quit with Cmd-Q and launch again, with the system set both ways: to bring back the windows open at the quit, and
# to close them, when upaa opens one window where the front one was. Two windows are open, the front one moved and
# resized. Fails if a window comes back elsewhere or at another size.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

failed=
frames() { swift tests/screens/window-frames.swift "$pid"; }
two_windows() { [ "$(events "count windows of $process")" = 2 ]; }
# Where the windows are, front to back, once that no longer changes.
steady() { before="$(frames)" && [ "$before" = "$(frames)" ]; }
back() { after="$(frames)" && [ "$(echo "$before" | sort)" = "$(echo "$after" | sort)" ]; }
for keep in false true; do
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  defaults write com.matuyuhi.upaa NSQuitAlwaysKeepsWindows -bool "$keep"
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  swift tests/screens/window.swift "$pid" wait > /dev/null
  press 'keystroke "n" using command down'
  reached two_windows
  # Once in some 700 runs System Events did not find the new window for a moment, so it is asked again.
  reached events "set position of window 1 of $process to {120, 90}"
  reached events "set size of window 1 of $process to {900, 560}"
  reached steady
  [ "$keep" = true ] || before="$(echo "$before" | head -n 1)"
  press 'keystroke "q" using command down'
  reached ended || { echo "upaa did not quit on Cmd-Q"; kill "$pid"; exit 1; }
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  # Restored windows can come one after another, so a fixed wait then shows whether there is one too many.
  same=
  if reached back && sleep 3 && back; then same=1; fi
  kill "$pid"
  wait "$pid" || true
  printf 'keep windows %s\nbefore the quit:\n%s\nafter the launch:\n%s\n' "$keep" "$before" "$after"
  [ -n "$same" ] || { echo "the windows did not come back as they were"; failed=1; }
done
defaults delete com.matuyuhi.upaa 2>/dev/null || true
[ -z "$failed" ]
