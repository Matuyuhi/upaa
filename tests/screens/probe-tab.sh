#!/bin/bash
# Temporary, not to be merged: ssh-question.sh with Tab pressed in the field, which has a text of its own then.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

sed -e "s/^events 'keystroke \"wrong\"' && events 'key code 36'\$/tab/" \
  -e "s/^no_box() /tab() { for text in one two three; do events \"keystroke \\\\\"\$text\\\\\"\"; events 'key code 48'; sleep 1; echo \"probe: after \$text and Tab: \$(cat -v \"\$work\/typed\")\"; done; exit 0; }\n&/" \
  tests/screens/ssh-question.sh > tests/screens/probe-ssh.sh
grep -n '^tab' tests/screens/probe-ssh.sh
for mode in 0 2; do
  defaults write -g AppleKeyboardUIMode -int "$mode"
  echo "probe: Keyboard navigation $mode"
  bash tests/screens/probe-ssh.sh "$1" || echo 'probe: it stopped'
done
defaults delete -g AppleKeyboardUIMode
