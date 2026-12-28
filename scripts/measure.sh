#!/bin/sh
# Temporary (#746): three drawables against two, on a full 5K Retina screen.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/measure"
mkdir -p "$out/config"
results="$out/results.tsv"
: > "$results"
swiftc -O scripts/measure/WindowID.swift -o "$out/window"
sh scripts/measure/tmp/variant.sh HEAD "$out/a" three & a=$!
sh scripts/measure/tmp/variant.sh HEAD "$out/b" & b=$!
wait $a; wait $b
ditto "$out/a/build/upaa.app" "$out/three.app"; ditto "$out/b/build/upaa.app" "$out/two.app"
for which in three two; do codesign --force --sign - "$out/$which.app"; done
head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
# A line every 2 ms, faster than the display shows frames.
cat > "$out/flood.pl" <<'P'
use Time::HiRes qw(sleep time);
$| = 1;
my $end = time + 12;
for (my $i = 0; time < $end; $i++) { print "line $i ", "x" x ($i % 90), "\n"; sleep 0.002; }
P
clang -fobjc-arc -framework Cocoa scripts/measure/VirtualDisplay.m -o "$out/display"
"$out/display" 2560 1440 > "$out/display.txt" &
display=$!
until grep -q ready "$out/display.txt" || ! kill -0 "$display" 2> /dev/null; do sleep 1; done
apps="three two"
for turn in 1 2 3 4 5 6; do
  for which in $apps; do sh scripts/measure/tmp/two.sh "$which" "$out/$which.app" "$out" "$results" 2560 1440 || echo "FAILED $which"; done
  apps="${apps#* } ${apps%% *}"
done
kill "$display" || true
echo '{}' > "$out/results.json"
