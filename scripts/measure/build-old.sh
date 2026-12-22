#!/bin/sh
# Builds the release app of another commit in a folder of its own: build-old.sh <commit> <folder>.
set -eu
commit=$1 folder=$2

git worktree add --detach "$folder" "$commit"
mkdir "$folder/vendor"
# Its own libghostty-vt and Zig, which are the ones here unless it fetches others.
for part in ghostty-vt zig; do
  if cmp -s "scripts/fetch-$part.sh" "$folder/scripts/fetch-$part.sh"; then
    ln -s "$PWD/vendor/$part" "$folder/vendor/$part"
  else
    sh "$folder/scripts/fetch-$part.sh"
  fi
done
cd "$folder"
PATH="$PWD/vendor/zig:$PATH" CONFIG=release sh scripts/build-app.sh > /dev/null
