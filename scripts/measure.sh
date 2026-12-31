#!/bin/sh
# Temporary: what a closed pane leaves.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/measure"
mkdir -p "$out/config"
: > "$out/results.tsv"
swiftc -O scripts/measure/WindowID.swift -o "$out/window"
swiftc -O scripts/measure/tmp/Colors.swift -o "$out/colors"
printf 'printf "\\033[41m\\033[2J"\n' > "$out/red.sh"
printf 'printf "\\033[42m\\033[2J"\n' > "$out/green.sh"
cat "$out/red.sh"
CONFIG=release sh scripts/build-app.sh > "$out/build.log" 2>&1 || { tail -40 "$out/build.log"; exit 1; }
codesign --force --sign - build/upaa.app
ditto build/upaa.app "$out/now.app"
for v in 0 10 15 16; do bash scripts/measure/tmp/run.sh $v "$out/now.app" || echo "FAILED $v"; done
echo '{}' > "$out/results.json"
