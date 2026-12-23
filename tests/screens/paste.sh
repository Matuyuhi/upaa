#!/bin/bash
# Cmd-V with a text that may run commands asks first, with the text's lines in a box (#506), and Return in that question
# pastes it. Fails if the question does not show, if something ran before the answer, or if the text did not run after it.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has shoot.sh, from the step Launch screenshots). The account's shell is the runner's bash, which
# takes a paste as if it were typed: upaa does not ask in a shell that takes it as one text.
set -euo pipefail

pictures="$PWD/$1"
work="$(mktemp -d)"
# In the picture, so the same on every run.
ran=/tmp/upaa-pasted
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete com.matuyuhi.upaa 2>/dev/null || true; rm -rf "$work" "$ran"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
rm -f "$ran"

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }
events() { osascript -e "tell application \"System Events\" to $1"; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
in_front() { [ "$(events "get frontmost of $process" 2>/dev/null)" = true ]; }
asks() { [ "$(events "exists $question" 2>/dev/null)" = true ]; }

UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
process="(first process whose unix id is $pid)"
question="(first window of $process whose subrole is \"AXDialog\")"
reached has_window || { echo 'upaa showed no window'; exit 1; }

# More rows than the box shows, with a line that wraps, characters that show nothing (U+200B and ESC) and no line break
# at the end.
text="$(printf '%s\n' "touch $ran" 'export NODE_ENV=production' \
  ': curl -fsSL https://example.com/releases/v2.4.0/tool-macos-arm64.tar.gz -o /tmp/tool.tar.gz' \
  'echo git\0342\0200\0213 status' 'echo "\0033[31mNG\0033[0m"' 'cd /tmp' 'ls -d .' 'echo 8' 'echo 9' 'echo 10' 'echo 11')"
printf '%b' "$text" | LC_CTYPE=UTF-8 pbcopy
events "set frontmost of $process to true"
reached in_front || { echo 'upaa did not come to the front'; exit 1; }
events 'keystroke "v" using command down'
reached asks || { echo 'upaa did not ask before the paste'; exit 1; }
frame="$(events "get {position, size} of $question")"
bash "$pictures/shoot.sh" "$pictures/paste.png" 2 -x -R "${frame// /}"
[ ! -e "$ran" ] || { echo 'the text ran before the answer'; exit 1; }
in_front || { echo 'upaa is no longer in front'; exit 1; }
events 'key code 36'
reached test -e "$ran" || { echo 'Return did not paste the text'; exit 1; }
echo 'ok: upaa asked, and Return pasted the text'
