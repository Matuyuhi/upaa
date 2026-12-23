# Launching the built app and using it, for the scripts in this folder, which source it. They set app to the .app, and
# define stop, which ends them with a reason.

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }

# Launches the app: its process ID in pid, and in process what System Events calls it.
start() {
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
}
ended() { ! kill -0 "$pid" 2>/dev/null; }

events() { osascript -e "tell application \"System Events\" to $1"; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
press() { events "set frontmost of $process to true" && events "$1"; }
type_line() { press "keystroke \"$1\"" && events 'key code 36'; }

# The upaa command, which the app answers with remote-control = true.
upaa() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" "$app/Contents/Resources/bin/upaa" "$@"; }
