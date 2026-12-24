#!/bin/bash
# TEMPORARY: which windows are over upaa's from the key for Japanese input until the candidates show, as composing.sh types.
set -uo pipefail
. tests/screens/keys.sh
app="$PWD/build/upaa.app"
work="$(mktemp -d)"
stop() { echo "stopped: $1"; exit 1; }
mkdir "$work/upaa"
printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
cat > "$work/claude" <<SH
clear
printf '%s\n' '● 保存の処理を直しました。' '' '❯ ログイン画面で、保存したあとに一覧へ' '' '  ? for shortcuts'
printf '\033[3;39H\033[?25l'
read -r text
SH
compose=()
for key in 46 31 2 31 15 0 45 0 34 3 32 5 32 0 34 13 31 45 0 31 1 4 34 17 14 49 49; do compose+=("key code $key"); done
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time - $ARGV[0]' "$began"; }
# Every change of the windows over upaa's, for $1 seconds.
watch_windows() {
  local last=none this until=$((SECONDS + $1))
  while [ "$SECONDS" -lt "$until" ]; do
    this="$("$work/frames" "$pid" above | tr '\n' '|')"
    [ "$this" = "$last" ] || echo "WINDOWS $n $how $(now): $this"
    last="$this"
  done
}
n=0
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese > /dev/null
while [ "$SECONDS" -lt "$1" ]; do
  for how in plain killed; do
    n=$((n + 1))
    "$work/input" com.apple.keylayout.US > /dev/null
    start -ApplePersistenceIgnoreState YES 2> /dev/null
    type_line "sh $work/claude"; sleep 0.7
    [ "$how" = plain ] || pkill -KILL JapaneseIM
    echo "WINDOWS $n $how upaa: $("$work/frames" "$pid")"
    began="$(perl -MTime::HiRes=time -e 'print time')"
    { watch_windows 7; } & watching=$!
    press 'key code 104'; echo "WINDOWS $n $how $(now): 104 pressed"
    press "${compose[@]}"; echo "WINDOWS $n $how $(now): text pressed"
    wait "$watching"
    kill "$pid"; wait "$pid" 2> /dev/null
  done
done
"$work/input" com.apple.keylayout.US > /dev/null
echo "WINDOWS end"
