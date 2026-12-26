#!/bin/bash
# What another app gets of the pane with the keyboard from macOS's accessibility, as VoiceOver does (#700): that it is a
# text area, with its title, the text on the screen and what is selected. A password typed there is not in the text.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
failed=
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
cat > "$work/ask" <<'SH'
clear
printf '\033]0;notes\a'
echo '読む words'
stty -echo
printf 'Password: '
read -r password
stty echo
printf '\n%s letters. ' "${#password}"
read -r rest
SH

stop() { echo "$1"; exit 1; }
# Something of what has the keyboard: its role, description or value, or an attribute that System Events has no name for.
focused() { events "get $1 of (value of attribute \"AXFocusedUIElement\" of $process)" 2>/dev/null; }
has() { [ "$(focused "$1")" = "$2" ]; }
expect() {
  if reached has "$2" "$3"; then echo "ok: $1"; return; fi
  echo "wrong: $1 is '$(focused "$2")', not '$3'"
  failed=1
}
selected='value of attribute "AXSelectedText"'

start
type_line "sh $work/ask"
expect 'the text on the screen' value $'読む words\nPassword: '
expect 'its role' role AXTextArea
expect 'its name' description notes
press 'keystroke "secret"' 'key code 36'
expect 'the text after a password' value $'読む words\nPassword:\n6 letters. '
expect 'nothing selected' "$selected" ''
press 'keystroke "a" using command down'
expect 'the selected text' "$selected" $'読む words\nPassword:\n6 letters.'
[ -z "$failed" ]
