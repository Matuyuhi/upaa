#!/bin/bash
# TEMPORARY: copy_file of typed-text.sh, 150 times, checked by another process.
work="$(mktemp -d)"
swiftc -O -o "$work/kinds" .github/tmp-mac/kinds.swift
copied="$work/two words.png"
cp tests/snapshots/styles.png "$copied"
. tests/screens/keys.sh
eval "$(sed -n '/^copy_file() {$/,/^}$/p' tests/screens/typed-text.sh)"
again() { tries=$((tries + 1)); copy_file; }
for round in $(seq 150); do
  printf 'words %s' "$round" | pbcopy
  tries=0
  reached again || echo "COPY gave up"
  seen="$("$work/kinds")"
  if [[ "$seen" = *'two words.png'* ]]; then echo "COPY there after $tries"; else echo "COPY MISSING $seen"; fi
done
