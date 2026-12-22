#!/bin/sh
# Measures how big and how fast upaa is, for the weekly measurements (.github/workflows/measure.yml):
#   measure.sh [<commit>]
# Builds the release app, then launches it and presses keys with System Events, as the launch screenshots in test.yml do,
# so it needs a Mac with a desktop session that allows that. With a commit, it also builds the app of that commit, and
# the two take turns: the runner's own speed changes by more within a day than upaa does in a week, but both see the
# same. Prints each number and writes build/measure/results.json: for each name the middle number of the app here (new)
# and of the commit's (old), and all of them. Names ending in _per_s are better higher; all others are better lower.
# The workflow runs it without the build cache, so the build times are of a cold build.
set -eu
cd "$(dirname "$0")/.."

# How many turns each app takes.
turns=3
# The Retina screen the memory is measured on, in points: a 5K display's.
retina="2560 1440"

out="$PWD/build/measure"
rm -rf "$out"
git worktree prune
mkdir -p "$out/config"
results="$out/results.tsv"
: > "$results"
which=new app="$out/new.app"
. scripts/measure/app.sh

kib() { echo $(( $(stat -f%z "$1") / 1024 )); }
# The size of the app built in the given folder, and the app kept where the turns find it.
keep() {
  app="$out/$which.app"
  ditto "$1/build/upaa.app" "$app"
  record app_kib "$(du -sk "$app" | cut -f1)"
  ditto -c -k --keepParent "$app" "$out/upaa.zip"
  record zip_kib "$(kib "$out/upaa.zip")"
  record binary_kib "$(kib "$app/Contents/MacOS/upaa")"
  record core_lib_kib "$(kib "$1/zig-out/lib/libupaacore.a")"
  record metallib_kib "$(kib "$app/Contents/Resources/default.metallib")"
}

start=$(now)
zig build -Doptimize=ReleaseFast --summary all
zig_done=$(now)
CONFIG=release sh scripts/build-app.sh > /dev/null
app_done=$(now)
record build_zig_s "$(calc 1 "$zig_done - $start")"
record build_swift_and_bundle_s "$(calc 1 "$app_done - $zig_done")"
keep .

apps=new
if [ -n "${1:-}" ]; then
  which=old
  git worktree add --detach "$out/old" "$1"
  mkdir "$out/old/vendor"
  # The commit's own libghostty-vt and Zig, which are the ones here unless it fetches others.
  for part in ghostty-vt zig; do
    if cmp -s "scripts/fetch-$part.sh" "$out/old/scripts/fetch-$part.sh"; then
      ln -s "$PWD/vendor/$part" "$out/old/vendor/$part"
    else
      sh "$out/old/scripts/fetch-$part.sh"
    fi
  done
  (cd "$out/old" && PATH="$PWD/vendor/zig:$PATH" && CONFIG=release sh scripts/build-app.sh > /dev/null)
  keep "$out/old"
  apps="old new"
fi

[ -f build/bench.txt ] || head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
swiftc -O scripts/measure/WindowID.swift -o "$out/window"

# Calculator's launch, for how fast the runner opens any app's window.
launch_calculator() {
  start=$(now)
  /System/Applications/Calculator.app/Contents/MacOS/Calculator > /dev/null 2>&1 &
  pid=$!
  wait_window
  which=new
  record calculator_launch_to_window_s "$(calc 3 "$(now) - $start")"
  quit
}

turn=0
while [ "$turn" -lt "$turns" ]; do
  launch_calculator
  for which in $apps; do sh scripts/measure/window.sh "$which" "$out/$which.app" "$out" "$results"; done
  # The one that went first goes last next, so that neither always runs on the warmer Mac.
  [ "$apps" = new ] || { [ "$apps" = "old new" ] && apps="new old" || apps="old new"; }
  turn=$((turn + 1))
done

# Only on CI, since the Retina screen takes the place of the Mac's own while it is there.
if [ -n "${CI:-}" ]; then
  clang -fobjc-arc -framework Cocoa scripts/measure/VirtualDisplay.m -o "$out/display"
  "$out/display" $retina > "$out/display.txt" &
  display=$!
  until grep -q ready "$out/display.txt"; do kill -0 "$display"; sleep 1; done
  for which in $apps; do sh scripts/measure/retina.sh "$which" "$out/$which.app" "$out" "$results"; done
  kill "$display"
fi

jq -Rn '
  def middle: sort | .[length / 2 | floor];
  [inputs | split("\t") | {which: .[0], name: .[1], value: (.[2] | tonumber)}]
  | reduce .[] as $r ({}; .[$r.name][$r.which + "_all"] += [$r.value])
  | map_values((if .new_all then .new = (.new_all | middle) else . end) | (if .old_all then .old = (.old_all | middle) else . end))
' "$results" > "$out/results.json"
cat "$out/results.json"
