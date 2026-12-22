# Launches an app and presses its keys with System Events, for the scripts that measure one (window.sh, retina.sh), which
# source this. They set out (a folder for their files, with window built from WindowID.swift), results and app.

now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
calc() { awk "BEGIN { printf \"%.$1f\", $2 }"; }
# Adds a line to the results: whose number it is, its name and the number.
record() {
  case "$2" in '' | *[!0-9.]* | *.*.*) echo "no number for $1: $2" >&2; exit 1 ;; esac
  printf '%s\t%s\t%s\n' "$which" "$1" "$2" >> "$results"
  echo "$which $1: $2"
}

pid=
# Each launch starts at the default size, so upaa's saved windows are deleted, and put back at the end, for a Mac in use.
# The defaults of the bundle ID before com.matuyuhi.upaa too, since the first launch copies them and marks them copied
# (OldIdentifier.swift).
domains="com.matuyuhi.upaa local.upaa"
for domain in $domains; do
  defaults export "$domain" "$out/$domain.plist" 2> /dev/null || rm -f "$out/$domain.plist"
done
# Also on a failure on the way, which leaves no app running.
finish() {
  [ -z "$pid" ] || kill "$pid" 2> /dev/null || true
  for domain in $domains; do
    if [ -f "$out/$domain.plist" ]; then defaults import "$domain" "$out/$domain.plist"; else defaults delete "$domain" 2> /dev/null || true; fi
  done
}
trap finish EXIT
bin="$app/Contents/MacOS/upaa"
launch() {
  # Each launch starts with no config file, and without the daily update check.
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$bin" -AppleLanguages '(en)' > /dev/null &
  pid=$!
}
quit() {
  kill "$pid"
  wait "$pid" || true
  pid=
}
# Waits for the window to be on screen.
wait_window() {
  deadline=$(( $(date +%s) + 30 ))
  until [ -n "$("$out/window" "$pid")" ]; do
    kill -0 "$pid" || { echo "the app exited during launch" >&2; exit 1; }
    [ "$(date +%s)" -lt "$deadline" ] || { echo "the app opened no window in 30 seconds" >&2; exit 1; }
    sleep 0.02
  done
}
keys() {
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"
}
# Types the line into the window and presses Return.
type_line() {
  keys -e "tell application \"System Events\" to keystroke \"$1\"" -e 'tell application "System Events" to key code 36'
}
# Presses the key with Cmd, and gives the window a second to follow.
command_key() { keys -e "tell application \"System Events\" to keystroke \"$1\" using command down" -e 'delay 1'; }
# CPU seconds the app has used so far (ps prints [hours:]minutes:seconds).
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
# Percent of one core the app used over the given seconds.
cpu_over() {
  before=$(cpu)
  sleep "$1"
  calc 2 "($(cpu) - $before) / $1 * 100"
}
# The app's physical footprint in MiB, as Activity Monitor's Memory column (Metal buffers included).
footprint() {
  vmmap --summary "$pid" 2>/dev/null | awk '/^Physical footprint:/ {
    v = $3; u = substr(v, length(v)); v = substr(v, 1, length(v) - 1)
    if (u == "K") v /= 1024; else if (u == "G") v *= 1024
    printf "%.1f", v }'
}
# Types the command into the window and waits for it to write its time (/usr/bin/time -p) into the given file.
# Prints the seconds it took, and records the app's CPU seconds meanwhile under the given name.
timed() {
  file="$out/$1.time"
  before=$(cpu)
  rm -f "$file"
  type_line "/usr/bin/time -p $2 2> $file; clear"
  deadline=$(( $(date +%s) + 180 ))
  until grep -q '^real' "$file" 2>/dev/null; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "$2 did not finish in 180 seconds" >&2; exit 1; }
    sleep 0.1
  done
  record "$1_s" "$(awk '/^real/ { print $2 }' "$file")"
  record "$1_app_cpu_s" "$(calc 2 "$(cpu) - $before")"
}
