#!/bin/bash
# Temporary (#798): whether the kill in reopen-tabs.sh can come while upaa puts the files of the screens in their places.
set -uo pipefail
here=.github/tmp-798
python3 -I "$here/variants.py"
summary() { grep -E 'RESULT|wrong:|ok: kill|stopped|kill: it|not so after' || true; }
runs() { for run in $(seq "$1"); do echo "run $run"; bash "tests/screens/try-$2.sh" build/screenshots kill 2>&1 | summary; done; }
echo '=== upaa puts the files in place 0.3 seconds late: the script of today'
export TMP_DELAY=0.3
runs 3 old
echo '=== the same with the fixed screens_kept'
runs 3 new
unset TMP_DELAY
echo '=== upaa as it is, killed as soon as the files are there'
export KILL_AT_ONCE=1
runs 3 old
unset KILL_AT_ONCE
echo '=== upaa and the script as they are'
runs 6 old
rm -f tests/screens/try-old.sh tests/screens/try-new.sh

echo '=== How late the names are, with the screens written every 6 seconds while upaa asks whether to quit'
. tests/screens/keys.sh
stop() { echo "stopped: $1"; exit 1; }
work="$(cd "$(mktemp -d)" && pwd -P)"
app="$work/try.app" domain=com.matuyuhi.upaa.try798
closed="$HOME/Library/Caches/$domain/closed-tabs"
ditto build/upaa.app "$app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $domain" "$app/Contents/Info.plist"
sign_again "$app"
mkdir -p "$work/config/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" TMP_INTERVAL=6
# Every shell prints a line each second.
follow_shells() {
  shells="$(mktemp -d)"
  : > "$shells/prompts"
  export shells PROMPT_COMMAND="echo >> '$shells/prompts'; [ -n \"\${printing:-}\" ] || { printing=1; (while date; do sleep 1; done) & }"
}
start
echo "for _ in 1 2 3; do '$app/Contents/Resources/bin/upaa' new-tab; done; sleep 1500" > "$work/open"
type_line ". $work/open"
tabs_open() { [ "$(upaa list | wc -l)" -eq 4 ]; }
reached tabs_open || stop 'the tabs did not open'
press 'keystroke "q" using command down'
# Looks as often as the script does.
(while kill -0 "$pid" 2> /dev/null; do find "$closed" -type f 2> /dev/null | wc -l > /dev/null; grep -qrF nothing "$closed"; sleep 0.2; done) &
perl "$here/cycles.pl" "$closed" 480
kill -9 "$pid"
wait "$pid"
