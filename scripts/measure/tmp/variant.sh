#!/bin/sh
# Temporary: the app of this commit with patches: variant.sh <commit> <folder> <Osize or -> <patch>...
set -eu
commit=$1 folder=$2 size=$3; shift 3
git worktree add --detach "$folder" "$commit"
mkdir "$folder/vendor"
for part in ghostty-vt zig; do
  if cmp -s "scripts/fetch-$part.sh" "$folder/scripts/fetch-$part.sh"; then ln -s "$PWD/vendor/$part" "$folder/vendor/$part"; else sh "$folder/scripts/fetch-$part.sh"; fi
done
for patch; do git -C "$folder" apply "$PWD/scripts/measure/tmp/$patch.patch"; done
cd "$folder"
[ "$size" = - ] || sed -i '' 's/^set -- -c "\$CONFIG" --arch arm64/& -Xswiftc -Osize/' scripts/build-app.sh
PATH="$PWD/vendor/zig:$PATH" CONFIG=release sh scripts/build-app.sh > build.log 2>&1 || { tail -40 build.log; exit 1; }
