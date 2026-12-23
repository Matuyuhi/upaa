# What the scripts here share: waiting for something, launching the app $app, pressing keys in the one launched as $process
# (a System Events reference to it), and the upaa command of the app $app, which runs with the ID $pid. Read with ".".

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }
events() { osascript -e "tell application \"System Events\" to $1"; }
# Launches the app in English, with its first window. A script with this has a function stop, which ends it with a reason.
start() {
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
}
ended() { ! kill -0 "$pid" 2>/dev/null; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
has_sheet() { [ "$(events "exists sheet 1 of window 1 of $process" 2>/dev/null)" = true ]; }
press() { events "set frontmost of $process to true" && events "$1"; }
type_line() { press "keystroke \"$1\"" && events 'key code 36'; }
upaa() { UPAA_SOCKET="${TMPDIR%/}/upaa-$pid.sock" "$app/Contents/Resources/bin/upaa" "$@"; }
