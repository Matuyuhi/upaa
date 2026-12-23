#!/bin/bash
# Quit with Cmd-Q and launch again, with the system set both ways: to bring back the windows open at the quit, and
# to close them, when upaa opens one window where the front one was. Two windows are open, the front one moved and
# resized. Fails if a window comes back elsewhere or at another size.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
failed=
for keep in false true; do
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  defaults write com.matuyuhi.upaa NSQuitAlwaysKeepsWindows -bool "$keep"
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  swift tests/screens/window.swift "$pid" wait > /dev/null
  sleep 1
  app="first process whose unix id is $pid"
  osascript -e "tell application \"System Events\" to set frontmost of ($app) to true" \
    -e 'tell application "System Events" to keystroke "n" using command down' -e 'delay 1' \
    -e "tell application \"System Events\" to set position of window 1 of ($app) to {120, 90}" \
    -e "tell application \"System Events\" to set size of window 1 of ($app) to {900, 560}" || echo "could not open or move a window"
  sleep 1
  before="$(swift tests/screens/window-frames.swift "$pid")"
  [ "$keep" = true ] || before="$(echo "$before" | head -n 1)"
  osascript -e "tell application \"System Events\" to set frontmost of ($app) to true" \
    -e 'tell application "System Events" to keystroke "q" using command down'
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  kill -0 "$pid" 2>/dev/null && { echo "upaa did not quit on Cmd-Q"; kill "$pid"; exit 1; }
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  # Restored windows can come one after another, so this keeps a fixed wait rather than going on at the first.
  sleep 5
  after="$(swift tests/screens/window-frames.swift "$pid")"
  kill "$pid"
  wait "$pid" || true
  printf 'keep windows %s\nbefore the quit:\n%s\nafter the launch:\n%s\n' "$keep" "$before" "$after"
  [ "$(echo "$before" | sort)" = "$(echo "$after" | sort)" ] || { echo "the windows did not come back as they were"; failed=1; }
done
defaults delete com.matuyuhi.upaa 2>/dev/null || true
[ -z "$failed" ]
