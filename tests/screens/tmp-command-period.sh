#!/bin/bash
# Temporary (#509): real presses of Escape and Command-period in upaa's questions. Prints what each did.
set -uo pipefail
work="$(mktemp -d)"
mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
. "$(dirname "$0")/keys.sh"

# check <question> <language> <escape|period>
check() {
  local name="$1-$2-$3" pid process question file="$work/$1-$2-$3.command" result="did not run" gone="still there"
  defaults delete com.matuyuhi.upaa 2>/dev/null
  UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work" build/upaa.app/Contents/MacOS/upaa -AppleLanguages "($2)" 2>/dev/null &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || echo "$name: no window"
  sleep 1
  if [ "$1" = clipboard ]; then
    question="sheet 1 of window 1 of $process"
    type_line "printf '\\\\033]52;c;?\\\\007'; read -r _"
  else
    question='(first window of '"$process"' whose subrole is "AXDialog")'
    printf '#!/bin/sh\ntouch "%s"\n' "$file.ran" > "$file"
    chmod +x "$file"
    [ "$1" = own ] || xattr -w com.apple.quarantine '00c3;00000000;Safari;' "$file"
    open -a "$PWD/build/upaa.app" "$file"
  fi
  asks() { [ "$(events "exists $question" 2>/dev/null)" = true ]; }
  if reached asks; then
    echo "$name: asked, buttons: $(events "get name of buttons of $question")"
    events "set frontmost of $process to true"
    sleep 0.5
    if [ "$3" = escape ]; then events 'key code 53'; else events 'keystroke "." using command down'; fi
    # Less than the 8 seconds after which the clipboard's question closes by itself.
    for _ in $(seq 10); do asks || { gone=closed; break; }; sleep 0.3; done
    sleep 1
    [ ! -e "$file.ran" ] || result=ran
    echo "$name: question $gone, file $result"
  else
    echo "$name: did not ask"
  fi
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
}

for key in escape period; do
  check download en "$key"
  check download ja "$key"
  check clipboard en "$key"
  check own en "$key"
done
rm -rf "$work"
