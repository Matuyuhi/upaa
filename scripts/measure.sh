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

[ -f build/bench.txt ] || head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
swiftc -O scripts/measure/WindowID.swift -o "$out/window"

# Only for one run on a pull request (#737), taken out again: what the app with the copy (old) and the one without it (new)
# do with settings of an upaa from before 1.0.0, copied already (kept), not copied yet (before) and unreadable (broken).
settle_s=3
old_domain=local.upaa
forget() {
  for one in "$domain" "$old_domain"; do
    defaults delete "$one" 2> /dev/null || true
    rm -rf "$HOME/Library/Caches/$one" "$HOME/Library/Saved Application State/$one.savedState"
  done
  rm -f "$HOME/Library/Preferences/$old_domain.plist"
  killall cfprefsd 2> /dev/null || true
  sleep 1
}
prepare() {
  forget
  case "$1" in
    kept)
      defaults write "$domain" AppleLanguages -array ja
      defaults write "$domain" tabs-on-top -bool true
      defaults write "$old_domain" AppleLanguages -array en
      defaults write "$old_domain" tabs-on-top -bool false
      defaults write "$old_domain" SecureKeyboardEntry -bool true
      defaults write "$old_domain" UpaaCopiedToNewIdentifier -bool true ;;
    before)
      defaults write "$old_domain" AppleLanguages -array ja
      defaults write "$old_domain" tabs-on-top -bool true ;;
    broken) echo 'not a property list' > "$HOME/Library/Preferences/$old_domain.plist"; killall cfprefsd 2> /dev/null || true ;;
  esac
  mkdir -p "$HOME/Library/Caches/$old_domain/closed-tabs"
  echo 'not a tab' > "$HOME/Library/Caches/$old_domain/closed-tabs/one"
}
look() {
  echo "LOOK737 $state $which $1: old $(defaults export "$old_domain" - 2> /dev/null | cksum), its folder $(find "$HOME/Library/Caches/$old_domain" -type f | xargs cksum | cut -d' ' -f1,2)"
}
for state in kept before broken; do
  for which in old new; do
    prepare "$state"
    look 'before the launch'
    for launch in first second; do
      XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$out/$which.app/Contents/MacOS/upaa" 2> "$out/errors.txt" > /dev/null &
      pid=$!
      wait_window
      sleep "$settle_s"
      kill -0 "$pid" && echo "LOOK737 $state $which $launch launch: runs, with the menus $(osascript -e "tell application \"System Events\" to get name of menu bar items of menu bar 1 of (first process whose unix id is $pid)")"
      quit || true
      echo "LOOK737 $state $which $launch launch: tabs-on-top $(defaults read "$domain" tabs-on-top 2>&1 | tail -n 1), SecureKeyboardEntry $(defaults read "$domain" SecureKeyboardEntry 2>&1 | tail -n 1), keys $(defaults export "$domain" - | sed -n 's/^.<key>\(.*\)<\/key>$/\1/p' | tr '\n' ' ')"
      echo "LOOK737 $state $which $launch launch: errors $(wc -l < "$out/errors.txt"), closed tabs $(ls "$HOME/Library/Caches/$domain/closed-tabs" 2> /dev/null | grep -c '^one$')"
    done
    look 'after the launches'
  done
done
forget
echo '{}' > "$out/results.json"
exit 0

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
