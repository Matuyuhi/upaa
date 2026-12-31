#!/bin/bash
# TEMPORARY: a short text converted at once in the app $1, with the keys of $2, and every line that a program gets (#687).
set -uo pipefail
. tests/screens/keys.sh
app="/tmp/apps/$1.app" work="$(mktemp -d)" pid= domain=com.matuyuhi.upaa
input() { limited input /tmp/bin/input "$@"; }
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null; input com.apple.keylayout.US > /dev/null; defaults delete "$domain" 2>/dev/null; rm -rf "$work"' EXIT
stop() { echo "OTHER $1"; exit 1; }
in_japanese() { [[ "$(input)" = *Kotoeri* ]]; }
input com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null; input com.apple.keylayout.US > /dev/null
mkdir "$work/upaa"; printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
printf '%s\n' "touch '$work/started'" "while IFS= read -r line; do printf '[%s]' \"\$line\" >> '$work/lines'; done" > "$work/program"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
start -ApplePersistenceIgnoreState YES
type_line "sh $work/program"; reached test -e "$work/started" || stop 'the program did not start'
press 'key code 104'; reached in_japanese || stop 'Japanese input did not come on'
spaces=('key code 49' 'key code 49'); [ "$2" != three ] || spaces+=('key code 49')
press 'key code 3' 'key code 32' 'key code 5' 'key code 32' 'key code 0' 'key code 34' "${spaces[@]}"
case "$2" in control | escape | enter) press 'key code 38 using {control down}' ;; esac
sleep 1
[ "$2" != escape ] || { events 'key code 53' > /dev/null; sleep 0.4; events 'key code 53' > /dev/null; sleep 0.4; }
[ "$2" != enter ] || { events 'key code 76' > /dev/null; sleep 0.5; }
for _ in 1 2 3 4 5; do events 'key code 36' > /dev/null; sleep 0.5; done
waited=0; while [ ! -s "$work/lines" ] && [ "$2" != escape ] && [ "$waited" -lt 40 ]; do sleep 0.5; waited=$((waited + 1)); done
echo "LINES $(tr -d '\033' < "$work/lines" 2>/dev/null)"
