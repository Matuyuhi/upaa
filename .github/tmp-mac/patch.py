# TEMPORARY: makes tests/screens/composing-tmp.sh, which says what it saw when it fails, and can stop the input method.
import sys
t = open("tests/screens/composing.sh", encoding="utf8").read()
def sub(old, new):
    global t
    assert t.count(old) == 1, old
    t = t.replace(old, new)
sub('stop() { echo "$1"; exit 1; }', r'''stop() {
  echo "$1"
  echo "SEEN front: $(events 'name of first process whose frontmost is true') upaa=$pid front=$(events "frontmost of $process")"
  echo "SEEN source: $("$work/input")"
  ls -l "$work" | sed 's/^/SEEN /'
  od -c "$work/entered" 2>&1 | head -5 | sed 's/^/SEEN /'
  /tmp/on-screen | sed 's/^/SEEN /'
  ime | sed 's/^/SEEN ime /'
  ps -t "$(ps -axo ppid,tty | awk -v p="$pid" '$1 == p { print $2; exit }')" -o pid,stat,command | sed 's/^/SEEN /'
  upaa read 2>&1 | head -12 | sed 's/^/SEEN screen: /'
  screencapture -x "$pictures/failed.png"
  exit 1
}
ime() { pgrep -f '/Input Methods/.*(Japanese|Kotoeri)'; }
fault() {
  local place="$1" what="${FAULT%%:*}" seconds="${FAULT##*:}" ids
  ids="$(ime)"
  case "$what" in
    "kill-$place") echo "EV - killing" $ids; kill -9 $ids ;;
    "stop-$place") echo "EV - stopping" $ids "for $seconds"; kill -STOP $ids; { sleep "$seconds"; kill -CONT $ids; echo "EV - going on"; } & ;;
  esac
}''')
if sys.argv[1] == "old":
    sub("reached over_window ||", 'shown() { [ -n "$(candidates)" ]; }\nreached shown ||')
sub('press "${keys[@]}"\n', 'fault keys\npress "${keys[@]}"\n')
sub("reached entered ||", "fault return\nreached entered ||")
sub('echo "ok: composed $(cat "$work/entered")"', 'echo "ok: composed $(cat "$work/entered")"; sleep 1')
open("tests/screens/composing-tmp.sh", "w", encoding="utf8").write(t)
