#!/bin/sh
# Throwaway experiment (removed before merge): CPU while the title changes 10 times a second, with parts of refresh off.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/exp"; rm -rf "$out"; mkdir -p "$out/config"
CONFIG=release sh scripts/build-app.sh > /dev/null
bin=build/upaa.app/Contents/MacOS/upaa
sed -n "/<<'PERL'/,/^PERL/p" scripts/measure.sh | sed '1d;$d' > "$out/claude.pl"
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
keys() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"; }
run() {
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  UPAA_EXP="$1" XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$bin" -AppleLanguages '(en)' > /dev/null &
  pid=$!
  sleep 8
  i=1; while [ "$i" -lt "$2" ]; do keys -e 'tell application "System Events" to keystroke "t" using command down'; sleep 1; i=$((i+1)); done
  sleep 3
  b=$(cpu); sleep 5; idle=$(awk "BEGIN { printf \"%.2f\", ($(cpu) - $b) / 5 * 100 }")
  keys -e "tell application \"System Events\" to keystroke \"perl $out/claude.pl $3 14\"" -e 'tell application "System Events" to key code 36'
  sleep 3; b=$(cpu); sleep 10
  echo "EXP variant=$1 tabs=$2 what=$3 idle=$idle cpu=$(awk "BEGIN { printf \"%.2f\", ($(cpu) - $b) / 10 * 100 }")"
  kill "$pid"; wait "$pid" || true; sleep 2
}
for v in normal skip notable noheader nolayout; do run "$v" 1 title; done
run normal 6 title
run skip 6 title
run notable 6 title
run normal 1 screen
