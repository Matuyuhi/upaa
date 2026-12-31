#!/bin/bash
# TEMPORARY: composing.sh's first text once, in upaa or in the app with only a text view ($1), with the same steps (#687).
set -uo pipefail
. tests/screens/keys.sh
target="$1" work="$(mktemp -d)" pid= domain=com.matuyuhi.upaa
input() { limited input /tmp/bin/input "$@"; }
clean() { [ -z "$pid" ] || kill "$pid" 2>/dev/null; input com.apple.keylayout.US; defaults delete "$domain" 2>/dev/null; rm -rf "$work"; }
trap clean EXIT
stop() { echo "$1"; exit 1; }
frames() { limited frames /tmp/bin/frames "$pid" "$@"; }
eval "$(sed -n '/^candidates() {/,/^in_japanese/p; /^compose() {/,/^}/p' tests/screens/composing.sh)"
input com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
input com.apple.keylayout.US
if [ "$target" = upaa ]; then
  app="$PWD/build/upaa.app"
  mkdir "$work/upaa"; printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
  export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
  sed -n "/^cat > \"\$work\/claude\" <<SH/,/^SH\$/p" tests/screens/composing.sh > "$work/make"; . "$work/make"
  start -ApplePersistenceIgnoreState YES
  type_line "sh $work/claude"
  reached test -e "$work/drawn" || stop 'the stand-in did not start'
  entered() { events 'key code 36' > /dev/null && [ -s "$work/entered" ]; }
else
  : > "$work/entered"
  FIELD_TEXT="$work/entered" build/field.app/Contents/MacOS/field &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'the field showed no window'
  reached in_front || stop 'the field is not in front'
  entered() { events 'key code 36' > /dev/null && grep -qE 'も|戻|不' "$work/entered"; }
fi
press 'key code 104'
reached in_japanese || stop 'Japanese input did not come on'
compose
echo "EV $(perl -MTime::HiRes=time -MPOSIX -e '$t = time; printf "%s.%03d", strftime("%H:%M:%S", localtime $t), ($t - int $t) * 1000') TEST the candidates show"
case "${PRESS:-press}" in
  press) press 'key code 38 using {control down}' ;;
  events) events 'key code 38 using {control down}' > /dev/null ;;
esac
sleep 1
reached entered || stop LOST
echo "ok: $(tr '\n' '/' < "$work/entered")"
