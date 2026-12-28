#!/bin/sh
set -eu
commit=$1 folder=$2
git worktree add --detach "$folder" "$commit"
mkdir "$folder/vendor"
for part in ghostty-vt zig; do ln -s "$PWD/vendor/$part" "$folder/vendor/$part"; done
python3 -I scripts/measure/tmp/probe.py "$folder"
[ "${3:-}" != three ] || sed -i '' 's/private static let drawables = 2/private static let drawables = 3/' "$folder/Sources/UpaaKit/Terminal/TerminalView.swift"
cd "$folder"
PATH="$PWD/vendor/zig:$PATH" CONFIG=release sh scripts/build-app.sh > build.log 2>&1 || { tail -40 build.log; exit 1; }
