# What the scripts here share: waiting for something, launching the app $app, finding things and pressing keys in the one
# launched as $process (a System Events reference to it), and the upaa command of the app $app, which runs with the ID $pid.
# Read with ".".

# Waits up to 15 seconds for the command to succeed.
reached() { for _ in $(seq 75); do "$@" && return; sleep 0.2; done; return 1; }
events() { osascript -e "tell application \"System Events\" to $1"; }
# Launches the app in English, with its first window and what else it is given. A script with this has a function stop,
# which ends it with a reason.
start() {
  "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' "$@" &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
}
ended() { ! kill -0 "$pid" 2>/dev/null; }
has_window() { [ "$(events "exists window 1 of $process" 2>/dev/null)" = true ]; }
has_sheet() { [ "$(events "exists sheet 1 of window 1 of $process" 2>/dev/null)" = true ]; }
press() { events "set frontmost of $process to true" && events "$1"; }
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
