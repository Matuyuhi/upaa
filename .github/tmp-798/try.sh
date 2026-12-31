#!/bin/bash
# Temporary (#798): whether the kill in reopen-tabs.sh can come while upaa puts the files of the screens in their places.
set -uo pipefail
here=.github/tmp-798
python3 -I "$here/variants.py"
summary() { grep -E 'RESULT|wrong:|ok: kill|stopped|kill: it|not so after|screens at the kill' || true; }
echo "=== The files renamed after the kill, as if it had come before upaa did"
VARIANT=as-written bash tests/screens/try-old.sh build/screenshots kill 2>&1 | summary
echo "=== How long the files are there without their names, in upaas that are launched together"
work="$(cd "$(mktemp -d)" && pwd -P)"
mkdir -p "$work/config/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
. tests/screens/keys.sh
stop() { echo "stopped: $1"; }
upaa_as() { UPAA_SOCKET="${TMPDIR%/}/upaa-$1.sock" build/upaa.app/Contents/Resources/bin/upaa "${@:2}"; }
answers() { upaa_as "$1" list > /dev/null 2>&1; }
for one in 1 2 3 4 5 6; do
  ditto build/upaa.app "$work/$one.app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.matuyuhi.upaa.try$one" "$work/$one.app/Contents/Info.plist"
  sign_again "$work/$one.app" 2> /dev/null
done
for round in $(seq "${ROUNDS:-8}"); do
  pids= watchers=
  for one in 1 2 3 4 5 6; do
    folder="$HOME/Library/Caches/com.matuyuhi.upaa.try$one/closed-tabs"
    rm -rf "$folder"; defaults delete "com.matuyuhi.upaa.try$one" 2> /dev/null
    UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" "$work/$one.app/Contents/MacOS/upaa" -AppleLanguages '(en)' &
    pid=$!; pids="$pids $pid"
    perl "$here/watch.pl" "round $round upaa $one" "$folder" 45 & watchers="$watchers $!"
    reached answers "$pid"
    for _ in 1 2 3; do upaa_as "$pid" new-tab > /dev/null; done
  done
  wait $watchers
  kill -9 $pids; wait $pids 2> /dev/null
done
for variant in old new; do
  echo "=== reopen-tabs.sh, looking without a pause, with the $variant screens_kept"
  for run in $(seq "${RUNS:-6}"); do
    echo "run $run"
    VARIANT=tight bash "tests/screens/try-$variant.sh" build/screenshots kill 2>&1 | summary
  done
done
rm -f tests/screens/try-old.sh tests/screens/try-new.sh
