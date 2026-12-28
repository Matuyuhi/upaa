#!/bin/sh
# Measures how big and how fast upaa is, for the weekly measurements (.github/workflows/measure.yml):
#   measure.sh [<commit>]
# Builds the release app, then launches it and presses keys with System Events, as tests/screens/launch-screenshots.sh does,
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
retina_width=2560
retina_height=1440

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
  # vmmap, for the memory, cannot look into an app with the hardened runtime, so the turns go without it.
  codesign --force --sign - "$app"
}

# Only for the app here, so nothing calls them worse: the commit's own build starts with what this one left in Zig's cache,
# and one cold build took 99 to 212 seconds on the same day.
start=$(now)
zig build -Doptimize=ReleaseFast --summary all
zig_done=$(now)
CONFIG=release sh scripts/build-app.sh > /dev/null
app_done=$(now)
record build_zig_s "$(calc 1 "$zig_done - $start")"
record build_swift_and_bundle_s "$(calc 1 "$app_done - $zig_done")"
keep .

apps=new
# Goes on without the old app. A commit that does not build or run here (after a change of Xcode, say) would otherwise
# stop every run from now on, since a run that fails does not move on to a newer commit.
without_old() {
  echo "$1, so only the app here is measured" >&2
  apps=new
  grep -v '^old' "$results" > "$out/new.tsv"
  mv "$out/new.tsv" "$results"
}
if [ -n "${1:-}" ]; then
  # In a subshell, since a missing file (one that has moved since, say) ends the script it is recorded in.
  if sh scripts/measure/build-old.sh "$1" "$out/old" && (which=old; keep "$out/old"); then
    apps="old new"
  else
    without_old "$1 does not build as this one does"
  fi
fi
# One turn of each app, with the script and what it takes after the results.
take_turns() {
  script=$1
  shift
  for which in $apps; do
    sh "scripts/measure/$script" "$which" "$out/$which.app" "$out" "$results" "$@" ||
      { [ "$which" = old ] || exit 1; without_old "The old app failed in $script"; }
  done
  # The one that went first goes last next, so that neither always runs on the warmer Mac.
  case "$apps" in "old new") apps="new old" ;; "new old") apps="old new" ;; esac
}

# Only for one run on a pull request (#736), taken out again: the time to build a frame, plain and with colors, styles and
# underlines on every line, in many short turns, since three were too few to tell 5%.
awk 'BEGIN { for (i = 0; i < 200; i++) print i, "let name = value(text) bold faint link unused, and the rest of a plain line" }' > build/plain.txt
awk 'BEGIN { for (i = 0; i < 200; i++) printf "%d \033[38;2;200;120;40mlet\033[0m name = \033[4:3;58;2;255;0;0mvalue\033[0m(\033[32mtext\033[0m) \033[1mbold\033[0m \033[2mfaint\033[0m \033[4mlink\033[0m \033[4:3;58;5;3munused\033[0m\n", i }' > build/styled.txt
for _ in $(seq 40); do
  for which in $apps; do
    for text in plain styled; do
      "$out/$which.app/Contents/MacOS/upaa" --bench-headless "$PWD/build/$text.txt" | sed -n "s/^1 frame build: \([0-9.]*\) ms.*/$which $text \1/p" >> "$out/frames.txt"
    done
  done
  case "$apps" in "old new") apps="new old" ;; "new old") apps="old new" ;; esac
done
for text in plain styled; do for which in old new; do
  echo "LOOK736 $which $text $(grep "^$which $text " "$out/frames.txt" | cut -d' ' -f3 | sort -n | tr '\n' ' ')"
done; done
echo '{}' > "$out/results.json"
exit 0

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

for _ in $(seq "$turns"); do
  launch_calculator
  take_turns window.sh
done

# Only on CI, since the Retina screen takes the place of the Mac's own while it is there. Without it, the other numbers
# still count.
if [ -n "${CI:-}" ]; then
  clang -fobjc-arc -framework Cocoa scripts/measure/VirtualDisplay.m -o "$out/display"
  "$out/display" "$retina_width" "$retina_height" > "$out/display.txt" &
  display=$!
  until grep -q ready "$out/display.txt" || ! kill -0 "$display" 2> /dev/null; do sleep 1; done
  if grep -q ready "$out/display.txt"; then
    for _ in $(seq "$turns"); do take_turns retina.sh "$retina_width" "$retina_height"; done
    kill "$display"
  else
    echo "no Retina screen could be added, so its memory is not measured" >&2
  fi
fi

jq -Rn '
  def middle: sort | .[length / 2 | floor];
  [inputs | split("\t") | {which: .[0], name: .[1], value: (.[2] | tonumber)}]
  | reduce .[] as $r ({}; .[$r.name][$r.which + "_all"] += [$r.value])
  | map_values((if .new_all then .new = (.new_all | middle) else . end) | (if .old_all then .old = (.old_all | middle) else . end))
' "$results" > "$out/results.json"
cat "$out/results.json"
