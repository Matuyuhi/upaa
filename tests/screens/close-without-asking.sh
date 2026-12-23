#!/bin/bash
# Cmd-W on the last pane closes the window without asking when it would end nothing: in zsh with only a job it
# disowned, as themes start their daemons (powerlevel10k's gitstatusd), and in an idle bash. Fails if the window
# stays, and keeps a picture of it, or if zsh did not start the job.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1

dir="$1"
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
failed=
for shell in zsh bash; do
  typed=
  [ "$shell" = bash ] || typed='sleep 600 &!'
  pkill -x sleep || true
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  sudo dscl . -create "/Users/$USER" UserShell "/bin/$shell"
  SHELL="/bin/$shell" ZDOTDIR="$PWD/$dir/zsh" XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  swift tests/screens/window.swift "$pid" wait > /dev/null
  sleep 1
  sudo dscl . -create "/Users/$USER" UserShell "$login"
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" \
    -e "tell application \"System Events\" to keystroke \"$typed\"" \
    -e 'tell application "System Events" to key code 36' \
    -e 'delay 1' \
    -e 'tell application "System Events" to keystroke "w" using command down' || echo "could not press Cmd-W"
  sleep 2
  id="$(swift tests/screens/window.swift "$pid")"
  if [ -n "$id" ]; then
    echo "the window stayed open after Cmd-W ($shell)"
    screencapture -x -o -l "$id" "$dir/close-$shell.png"
    failed=1
  else
    echo "the window closed without asking ($shell)"
  fi
  # The disowned job outlives the window.
  if [ -n "$typed" ] && ! pkill -x sleep; then echo "zsh did not start the job"; failed=1; fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" || true
done
[ -z "$failed" ]
