# What upaa-command.sh types into a pane: the upaa command ($1) tried there, with what was found written to a file ($2).
u="$1"
exec 3> "$2"
me=$PPID
# Waits up to 5 seconds until the command given prints what it should.
check() {
  name="$1" expected="$2"
  shift 2
  for _ in $(seq 25); do
    got="$("$@")"
    if [ "$got" = "$expected" ]; then echo "ok: $name" >&3; return; fi
    sleep 0.2
  done
  echo "wrong: $name ('$got', expected '$expected')" >&3
}
# A column of a pane's line in upaa list, and what upaa exits with.
column() { "$u" list | awk -F '\t' -v id="$1" -v column="$2" '$1 == id { print $column }'; }
code() { "$u" "$@" > /dev/null 2>&1; echo $?; }
# What Claude Code says.
say() { printf '\033]7501;state=%s:app=claude-code\a' "$1"; }
check "list without Claude Code" - column "$me" 9
say blocked
check "list while Claude Code asks" asking column "$me" 9
other="$("$u" new-tab)"
check "a new tab has the keyboard" '*' column "$other" 4
check "focus --waiting" 0 code focus --waiting
check "focus --waiting goes to Claude Code" '*' column "$me" 4
check "focus --waiting takes no pane" 2 code focus --waiting --pane "$me"
say working
check "list while Claude Code works" working column "$me" 9
check "focus --waiting with none waiting" 1 code focus --waiting
say idle
check "list once its turn is over" idle column "$me" 9
rm -f "$2.typed" "$2.notified" "$2.ran" "$2.claude" "$2.slept" "$2.closed" "$2.over"
check "send --enter, once the sheet allows it" 0 code send --pane "$other" --enter "echo typed > '$2.typed'"
check "the shell runs what send --enter types" typed cat "$2.typed"
check "type notify into the other tab" 0 code send --pane "$other" --enter "'$u' notify \"\$(printf 'Build\\ndone')\"; echo \$? > '$2.notified'"
check "notify" 0 cat "$2.notified"
check "notify takes no pane" 2 code notify --pane "$other" "Build done"
pane="$("$u" split --in /usr --run "pwd > '$2.ran'; cat")"
check "split --run runs in the folder of --in, once the sheet allows it" /usr cat "$2.ran"
check "and goes on in the pane whose ID it printed" cat column "$pane" 6
check "--in with no such folder" 1 code new-tab --in /nowhere
check "--run and --claude together" 2 code new-tab --run ls --claude
"$u" new-tab --in /usr --claude > /dev/null
check "new-tab --claude starts Claude Code in the folder of --in" /usr cat "$2.claude"
# Its shell has not even started when wait begins.
slow="$("$u" split --run "sleep 2; touch '$2.slept'")"
ended="$("$u" wait --pane "$slow" --timeout 30)"
[ -e "$2.slept" ] || ended="$ended, too early"
check "wait until the command of --run ends" done echo "$ended"
check "wait gives up after --timeout" 1 code wait --pane "$pane" --timeout 1
"$u" wait --pane "$pane" > "$2.closed" &
check "close" 0 code close --pane "$pane"
check "wait ends with the pane" closed cat "$2.closed"
say working
(sleep 2; touch "$2.over"; say idle) &
ended="$("$u" wait --pane "$me" --timeout 30)"
[ -e "$2.over" ] || ended="$ended, too early"
check "wait for the end of Claude Code's turn" idle echo "$ended"
echo end >&3
