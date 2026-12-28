# What the scripts here share: waiting for something, signing a changed copy of the app, launching the app $app, finding
# things and pressing keys in the one launched as $process (a System Events reference to it), and the upaa command of the
# app $app, which runs with the ID $pid.
# Read with ".", before anything else: away from CI, it stops the script that reads it.

[ -n "${GITHUB_ACTIONS:-}" ] || {
  echo "stopped: this is only for a CI Mac, since it changes upaa's settings and closed tabs, the login shell, the host name and ~/.local/bin/gh" >&2
  exit 1
}

# Waits up to 15 seconds for the command to succeed, and says so when it does not. The caller may go on or wait again.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; echo "not so after 15 seconds: $*" >&2; return 1; }
# Runs a command that asks macOS for something on the screen, with a limit in seconds (#730): the name of its process, then
# the command. An upaa that does not answer keeps osascript for 2 seconds or so, and AppleScript gives any app 2 minutes. But
# WindowServer, without which nothing is shown or found on the screen, can stop answering for good on GitHub's Macs. Past the
# limit, the log gets where that was and what everyone waits for, and the script ends there. The log is 9, as the caller may
# throw away what the command says.
answer_limit=150
exec 9>&2
trap 'exit 1' TERM
limited() {
  local name="$1" status=0 level=0
  shift
  # macOS has no timeout command. After the limit, this leaves the command running, to be looked at.
  perl -e '$SIG{ALRM} = sub { exit 124 }; alarm shift; $id = fork; $id or exec @ARGV or die; waitpid $id, 0;
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$answer_limit" "$@" || status=$?
  [ "$status" = 124 ] || return "$status"
  {
    echo "stopped: $name did not come back in $answer_limit seconds, called at (line, function, file):"
    while caller "$level"; do level=$((level + 1)); done
    printf '%s\n' 'to run:' "$@"
    what_they_wait_for "$name" || true
  } >&9 2>&1
  pkill -KILL -x "$name" || true
  # Both the script and the part of it this runs in: in $(reached events ...), the script would wait for all of reached.
  kill -TERM $$
  exit 1
}
# What the command does, and System Events, which osascript asks, and upaa, which System Events asks, and WindowServer, which
# all of them need: a second of each. System Events may also have ended, which launchd and the crash reports know.
what_they_wait_for() {
  local name id
  for name in "$1" 'System Events' upaa WindowServer; do
    pgrep -qx "$name" || echo "$name does not run"
    for id in $(pgrep -x "$name"); do
      ps -o pid,ppid,stat,lstart,time,command -p "$id"
      sudo sample "$id" 1 -mayDie -file /dev/stdout | sed '/^Binary Images:/,$d'
    done
  done
  sudo grep -hi systemevents /var/log/com.apple.xpc.launchd/launchd.log | tail -n 40
  sudo find ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports -mmin -60 -print -name 'System Events*' \
    -exec head -n 100 {} +
}
# These have the limit in every script. swift runs a file as swift-frontend.
osascript() { limited osascript /usr/bin/osascript "$@"; }
screencapture() { limited screencapture /usr/sbin/screencapture "$@"; }
swift() { limited swift-frontend /usr/bin/swift "$@"; }
# It takes one picture after another, so it has one limit as a whole. One for each would slow it down.
shoot() { limited screencapture bash tests/screens/shoot.sh "$@"; }
# System Events gives an app about 1.5 seconds to answer. After that it says that the app has no windows, though they are
# there (#693), so what is asked of a window, and moving it, goes through reached. A click does not: it could click twice.
events() { osascript -e "tell application \"System Events\" to $1"; }
# Follows the shells of the upaa launched next, through files in a new folder. Each prompt adds a line to one: bash runs
# PROMPT_COMMAND by itself, and zsh with a startup file that does (prepare.sh). $shells is the folder, for them too.
follow_shells() {
  shells="$(mktemp -d)"
  : > "$shells/prompts"
  export shells PROMPT_COMMAND="echo >> '$shells/prompts'"
}
# Whether there have been this many prompts, so that the shell with the last one takes what is typed.
prompted() { [ "$(wc -l < "$shells/prompts")" -ge "$1" ]; }
# In a line typed into a shell, "$(gate name)" waits until this script has come to "go name".
gate() { echo "until test -e $shells/$1; do sleep 0.1; done"; }
go() { touch "$shells/$1"; }
# Signs a copy of the app again after a change to what is in it, with the hardened runtime and the entitlements that its old
# signature has (scripts/build-app.sh), so that the tests run the app as users get it.
sign_again() {
  codesign --force --preserve-metadata=entitlements,flags --sign - "$1"
  grep -q 'flags=[^ ]*runtime' <<< "$(codesign -dv "$1" 2>&1)" || { echo "$1 has no hardened runtime any more" >&2; return 1; }
}
# Launches the app in English, with its first window, a shell that takes what is typed and what else it is given. A script
# with this has a function stop, which ends it with a reason.
start() {
  follow_shells
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' "$@" &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
  reached prompted 1 || stop 'the shell showed no prompt'
}
ended() { ! kill -0 "$pid" 2>/dev/null; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
has_sheet() { [ "$(events "exists sheet 1 of window 1 of $process" 2>/dev/null)" = true ]; }
# Whether what the command looks for is not there. An upaa that does not answer in time seems to have nothing either (#695),
# so a no counts only when it answers right after, and it is still no. Wait for it with reached, as for a yes.
absent() { ! "$@" && has_window && ! "$@"; }
# Now and then System Events says no for an app that has been in front all along (#662), so one no means nothing: wait for a
# yes, with reached.
in_front() { [ "$(events "frontmost of $process" 2>/dev/null)" = true ]; }
# Runs commands of System Events, such as keystroke, one after another, once upaa is in front. Fails if it does not come.
press() {
  local line lines=()
  for line; do lines+=(-e "$line"); done
  osascript -e 'tell application "System Events"' -e "set frontmost of $process to true" \
    -e 'repeat 50 times' -e "if frontmost of $process then" "${lines[@]}" -e 'return' -e 'end if' -e 'delay 0.1' -e 'end repeat' \
    -e 'error "upaa is not in front, but " & name of (first process whose frontmost is true)' -e 'end tell'
}
# Return goes out on its own, a moment later: the runner's screen can miss the last of many frames drawn at once.
type_line() { press "keystroke \"$1\"" && events 'key code 36'; }
# The middle of the first element of the window with the role ($1) whose value or description ($2) is $3, as "x y".
place() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of window 1)' \
    -e "if role of candidate is \"$1\" and $2 of candidate is \"$3\" then" \
    -e 'set {x, y} to position of candidate' -e 'set {w, h} to size of candidate' \
    -e 'return ((x + w div 2) as text) & " " & ((y + h div 2) as text)' \
    -e 'end if' -e 'end repeat' -e 'error "none"' -e 'end tell' 2>/dev/null
}
upaa() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" "$app/Contents/Resources/bin/upaa" "$@"; }
