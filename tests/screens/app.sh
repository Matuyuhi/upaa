# Launching the built app, for the scripts here that set app to the .app and define stop, which ends them with a reason.
# Read with ".".

. "$(dirname "$0")/keys.sh"

# Its process ID goes in pid.
start() {
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
}
ended() { ! kill -0 "$pid" 2>/dev/null; }

# The upaa command, which the app answers with remote-control = true.
upaa() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" "$app/Contents/Resources/bin/upaa" "$@"; }
