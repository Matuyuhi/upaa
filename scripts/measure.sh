#!/bin/bash
# Throwaway: where upaa ends when a split pane is split the other way (4 tabs, Cmd-D, Shift-Cmd-D).
set -u
cd "$(dirname "$0")/.."
out="$PWD/build/measure"; rm -rf "$out"; mkdir -p "$out/config/upaa"
swiftc -O scripts/measure/WindowID.swift -o "$out/window"
sys() { osascript -e "tell application \"System Events\" to $1" || echo "failed: $1"; }
try() { # name app tabs lldb
  defaults delete com.matuyuhi.upaa 2> /dev/null
  XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$2/Contents/MacOS/upaa" -AppleLanguages '(en)' > /dev/null 2> "$out/err.txt" &
  pid=$!
  for _ in $(seq 60); do [ -z "$("$out/window" "$pid")" ] || break; sleep 0.25; done
  sleep 2
  if [ "$4" = lldb ]; then
    lldb -p "$pid" --batch -o continue -k "thread info" -k "bt 45" -k "frame variable" -k quit > "$out/lldb.txt" 2>&1 & debugger=$!
    sleep 12
  fi
  sys "set frontmost of (first process whose unix id is $pid) to true"; sleep 0.5
  for _ in $(seq 2 "$3"); do sys 'keystroke "t" using command down'; sleep 1; done
  sys 'keystroke "d" using command down'; sleep 2
  kill -0 "$pid" 2> /dev/null && ! grep -q "stop reason" "$out/lldb.txt" 2> /dev/null && first=alive || first=gone
  sys 'keystroke "d" using {command down, shift down}'; sleep 6
  if kill -0 "$pid" 2> /dev/null && ! grep -q "stop reason = [^S]" "$out/lldb.txt" 2> /dev/null; then second=alive; else second=gone; fi
  echo "CRASH | $1 | tabs $3 | after Cmd-D: $first | after Shift-Cmd-D: $second"
  grep -v "ambiguous" "$out/err.txt" | cut -c1-500 | head -20 | sed 's/^/ERR /'
  if [ "$4" = lldb ]; then sleep 10; sed 's/^/LLDB /' "$out/lldb.txt" | cut -c1-300 | head -90; kill "$debugger" 2> /dev/null; rm -f "$out/lldb.txt"; fi
  kill -9 "$pid" 2> /dev/null; wait "$pid" 2> /dev/null
}
mkdir -p "$out/release"
curl -fsSL -o "$out/release/upaa.zip" https://github.com/Matuyuhi/upaa/releases/download/v1.12.0/upaa-macos-arm64.zip &&
  ditto -x -k "$out/release/upaa.zip" "$out/release" && ls "$out/release"
app=$(find "$out/release" -maxdepth 2 -name upaa.app | head -1)
if [ -n "$app" ]; then try v1.12.0 "$app" 1 no; try v1.12.0 "$app" 4 no; fi
zig build && CONFIG=debug sh scripts/build-app.sh > "$out/build.txt" 2>&1 || { tail -30 "$out/build.txt"; exit 1; }
echo "built $(git log --oneline -1)"
try main build/upaa.app 1 no
try main build/upaa.app 4 no
try main build/upaa.app 4 lldb
echo '{}' > "$out/results.json"
