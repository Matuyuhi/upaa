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

base=$(git merge-base HEAD origin/main)
rm -rf "$out/old" "$out/fix" "$out/small" "$out/base"
sh scripts/measure/tmp/variant.sh "$1" "$out/old" - & a=$!
sh scripts/measure/tmp/variant.sh "$base" "$out/base" - & b=$!
wait $a; wait $b
sh scripts/measure/tmp/variant.sh "$base" "$out/fix" - frame atlas icon title & a=$!
sh scripts/measure/tmp/variant.sh "$base" "$out/small" Osize frame atlas icon title & b=$!
wait $a; wait $b
for w in old:old base:new fix:fix small:small; do (which=${w#*:}; keep "$out/${w%:*}"); done
# What the size is made of, and what other ways of linking would take off.
(
  cd "$out/base"
  sdk="$(xcrun --sdk macosx --show-sdk-path)"
  link() { rm -f "$(swift build -c release --arch arm64 --show-bin-path)/upaa"; swift build -c release --arch arm64 -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$sdk" "$@" > /dev/null 2>&1; cp "$(swift build -c release --arch arm64 --show-bin-path)/upaa" "$out/linked"; }
  sizes() { ls -l "$out/linked" | awk -v n="$1" '{ print "SIZE", n, $5 }'; strip -x "$out/linked" -o "$out/s1" 2> /dev/null; strip "$out/linked" -o "$out/s2" 2> /dev/null || true; ls -l "$out/s1" "$out/s2" | awk -v n="$1" '{ print "SIZE", n, "stripped", $5 }'; }
  link -Xlinker -map -Xlinker "$out/map.txt" && sizes plain
  size -m "$out/s1" | sed 's/^/SEG /'
  python3 -I "$OLDPWD/scripts/measure/tmp/map.py" "$out/map.txt" || true
  link -Xlinker -no_exported_symbols && sizes no_exports
) || true
# The icon is the same picture.
for w in base fix; do sips -s format png "$out/$w/Resources/upaa.icns" --out "$out/icon-$w.png" > /dev/null; sips -s format bmp "$out/icon-$w.png" --out "$out/icon-$w.bmp" > /dev/null; iconutil -c iconset "$out/$w/Resources/upaa.icns" -o "$out/$w.iconset" || true; sips -g pixelWidth "$out/icon-$w.png"; done
cmp "$out/icon-base.bmp" "$out/icon-fix.bmp" && echo "ICON same"; ls "$out/fix.iconset" | tr '\n' ' '
for f in "$out/base.iconset"/*; do sips -s format bmp "$f" --out "$out/a.bmp" > /dev/null; sips -s format bmp "$out/fix.iconset/$(basename "$f")" --out "$out/b.bmp" > /dev/null; cmp -s "$out/a.bmp" "$out/b.bmp" && echo "ICON $(basename "$f") same" || echo "ICON $(basename "$f") DIFFERENT"; done
mkdir -p "$out/repo"
(cd "$out/repo"; git init -q; for i in $(seq 40); do seq 200 > "file$i.txt"; done; git add .; git -c user.name=t -c user.email=t@t commit -qm x; for i in $(seq 40); do sed -i '' 's/5/five/' "file$i.txt"; done)
apps="old new fix small"
# One turn of each app, with the script and what it takes after the results.
take_turns() {
  script=$1
  shift
  for which in $apps; do
    # Only how fast it is: its memory and its views are those of fix.
    case "$which$script" in smalltmp/many.sh | smallretina.sh) continue ;; esac
    sh "scripts/measure/$script" "$which" "$out/$which.app" "$out" "$results" "$@" || echo "FAILED $which $script"
  done
  # The one that went first goes last next, so that neither always runs on the warmer Mac.
  apps="${apps#* } ${apps%% *}"
}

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
  take_turns tmp/many.sh
done
sh scripts/measure/tmp/many.sh new "$out/new.app" "$out" "$out/profile.tsv" profile || echo "FAILED profile"
which=new
for f in idle title both tab_list_toggle changes_toggle links_toggle settings closed_tabs new_tab; do echo "=== SAMPLE $f"; python3 -I scripts/measure/tmp/tree.py "$out/sample-$f.txt" || true; done
echo "=== VMMAP"; cat "$out/vmmap.txt"; echo "=== HEAP"; cat "$out/heap.txt"

# Only on CI, since the Retina screen takes the place of the Mac's own while it is there. Without it, the other numbers
# still count.
if [ -n "${CI:-}" ]; then
  clang -fobjc-arc -framework Cocoa scripts/measure/VirtualDisplay.m -o "$out/display"
  "$out/display" "$retina_width" "$retina_height" > "$out/display.txt" &
  display=$!
  until grep -q ready "$out/display.txt" || ! kill -0 "$display" 2> /dev/null; do sleep 1; done
  if grep -q ready "$out/display.txt"; then
    for _ in 1 2; do take_turns retina.sh "$retina_width" "$retina_height"; done
    kill "$display"
  else
    echo "no Retina screen could be added, so its memory is not measured" >&2
  fi
fi

jq -Rn '
  def middle: sort | .[length / 2 | floor];
  [inputs | split("\t") | {which: .[0], name: .[1], value: (.[2] | tonumber)}]
  | reduce .[] as $r ({}; .[$r.name][$r.which + "_all"] += [$r.value])
  | map_values(reduce ("old", "new", "fix", "small") as $w (.; if .[$w + "_all"] then .[$w] = (.[$w + "_all"] | middle) else . end))
' "$results" > "$out/results.json"
cat "$out/results.json"
