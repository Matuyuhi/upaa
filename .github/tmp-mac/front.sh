#!/bin/bash
# TEMPORARY: launches upaa again and again as launch-screenshots.sh does, and looks at which app is in front.
. tests/screens/keys.sh
set -u
stop() { echo "STOP $1"; }
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
app="$PWD/build/upaa.app"
dir="$PWD/build/screenshots"
mkdir -p "$dir"
bash tests/screens/prepare.sh build/screenshots
swiftc -o /tmp/front .github/tmp-mac/front.swift
swiftc -o /tmp/window tests/screens/window.swift
/tmp/front > /tmp/front.log &
now() { perl -MTime::HiRes=time -MPOSIX=strftime -e '$t=time; printf "%s.%03d", strftime("%H:%M:%S", localtime $t), ($t-int $t)*1000'; }
# press, but it looks 12 more times at once after upaa is in front, and names the app that is there instead.
probe() {
  osascript -e 'tell application "System Events"' -e "set frontmost of $process to true" -e 'set n to 0' \
    -e 'repeat 50 times' -e "if frontmost of $process then exit repeat" -e 'set n to n + 1' -e 'delay 0.1' -e 'end repeat' \
    -e 'set seen to ""' -e 'repeat 12 times' \
    -e "if not frontmost of $process then set seen to seen & \" \" & (name of (first process whose frontmost is true))" \
    -e 'end repeat' -e 'return (n as text) & " LOST:" & seen' -e 'end tell' 2>&1
}
n=0 lost=0
end=$((SECONDS + 660))
while [ $SECONDS -lt $end ]; do
  n=$((n + 1))
  [ $n = 80 ] && osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
  defaults delete com.matuyuhi.upaa 2>/dev/null
  rm -rf "$HOME/Library/Caches/com.matuyuhi.upaa/closed-tabs"
  sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
  follow_shells
  start="$(now)"
  env SHELL=/bin/zsh ZDOTDIR="$dir/zsh" XDG_CONFIG_HOME="$dir/default" "$app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
  pid=$!
  process="(first process whose unix id is $pid)"
  # As in the script, which takes longer, and as soon as the window shows.
  if [ $((n % 2)) = 0 ]; then swift tests/screens/window.swift "$pid" wait > /dev/null; else /tmp/window "$pid" wait > /dev/null; fi
  shown="$(now)"
  reached prompted 1
  sudo dscl . -create "/Users/$USER" UserShell "$login"
  line=
  for _ in 1 2 3 4; do
    from="$(now)"
    out="$(probe)"
    line="$line [$from $out]"
    case "$out" in *"LOST:") ;; *) lost=$((lost + 1)) ;; esac
  done
  echo "RUN $n pid $pid start $start window $shown$line"
  kill "$pid"
  wait "$pid"
done 2>/dev/null
echo "TOTAL $n launches, $lost of $((n * 4)) lost the front"
echo "=== the apps in front"
sed 's/([0-9]*)//' /tmp/front.log | cut -d ' ' -f 2- | sort | uniq -c | sort -rn | head -40
echo "=== the log"
cat /tmp/front.log
