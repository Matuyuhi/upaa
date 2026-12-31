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
  FIELD_KIND="$target" FIELD_TEXT="$work/entered" build/field.app/Contents/MacOS/field &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'the field showed no window'
  reached in_front || stop 'the field is not in front'
  # As in upaa, so that as much time passes and as much is read from the disk before the Japanese input comes on.
  type_line "sh $work/claude"; sleep "${WAIT:-1}"
  entered() { events 'key code 36' > /dev/null && grep -qE 'も|戻|不|ふ|フ' "$work/entered"; }
fi
press 'key code 104'
reached in_japanese || stop 'Japanese input did not come on'
# compose, with the clause in hiragana (Control-J) at once instead of once the candidates are seen: that takes from 0.4 to 5
# seconds. $2: "new" for a command of its own, which comes 0.3 seconds or so later and puts the app in front again, or the
# seconds that the same command waits.
# $2: the seconds between the letters and the first Space, "human" for keys as far apart as someone types, or "noj" for no
# Control-J. Control-J is a command of its own, which comes 0.3 seconds or so later.
keys=()
letters='3 32 5 32 0 34'
for key in $letters; do keys+=("key code $key"); [ "$2" != human ] || keys+=('delay 0.12'); done
case "$2" in
  0 | noj) keys+=('key code 49' 'key code 49') ;;
  human) keys+=('key code 49' 'delay 0.3' 'key code 49' 'delay 0.3') ;;
  *) keys+=("delay $2" 'key code 49' 'key code 49') ;;
esac
press "${keys[@]}"
[ "$2" = noj ] || press 'key code 38 using {control down}'
sleep 1
echo "EV - the candidates: $(candidates | tr '\n' ';')"
got=; for _ in 1 2 3 4 5 6 7 8; do entered && { got=1; break; }; sleep 0.2; done; [ -n "$got" ] || stop LOST
echo "ok: $(tr '\n' '/' < "$work/entered")"
