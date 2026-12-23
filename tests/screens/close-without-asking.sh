#!/bin/bash
# Cmd-W on the last pane closes the window without asking when it would end nothing: in zsh with only a job it
# disowned, as themes start their daemons (powerlevel10k's gitstatusd), and in an idle bash. Fails if the window
# stays, and keeps a picture of it, or if zsh did not start the job.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

dir="$1"
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
failed=
closed() { left="$(swift tests/screens/window.swift "$pid")" && [ -z "$left" ]; }
for shell in zsh bash; do
  typed=
  [ "$shell" = bash ] || typed='sleep 600 &!'
  pkill -x sleep || true
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  sudo dscl . -create "/Users/$USER" UserShell "/bin/$shell"
  follow_shells
  SHELL="/bin/$shell" ZDOTDIR="$PWD/$dir/zsh" XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  swift tests/screens/window.swift "$pid" wait > /dev/null
  reached prompted 1
  sudo dscl . -create "/Users/$USER" UserShell "$login"
  type_line "$typed"
  reached prompted 2
  press 'keystroke "w" using command down'
  if reached closed; then
    echo "the window closed without asking ($shell)"
  else
    echo "the window stayed open after Cmd-W ($shell)"
    screencapture -x -o -l "$(swift tests/screens/window.swift "$pid")" "$dir/close-$shell.png"
    failed=1
  fi
  # The disowned job outlives the window.
  if [ -n "$typed" ] && ! pkill -x sleep; then echo "zsh did not start the job"; failed=1; fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" || true
done
[ -z "$failed" ]
