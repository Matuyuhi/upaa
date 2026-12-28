#!/bin/sh
# Temporary (#160): the CPU at rest before and after #708, with VoiceOver off.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/measure"
mkdir -p "$out/config"
results="$out/results.tsv"
: > "$results"
swiftc -O scripts/measure/WindowID.swift -o "$out/window"
# What #708 asks after each frame.
cat > "$out/ask.swift" <<'S'
import AppKit
_ = NSWorkspace.shared.isVoiceOverEnabled
for _ in 0..<5 {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    for _ in 0..<20000 { _ = NSWorkspace.shared.isVoiceOverEnabled }
    print("ASK \((clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 20000) ns")
}
S
swiftc -O "$out/ask.swift" -o "$out/ask" && "$out/ask"
sh scripts/measure/build-old.sh f19b669^ "$out/a" & a=$!
sh scripts/measure/build-old.sh f19b669 "$out/b" & b=$!
wait $a; wait $b
ditto "$out/a/build/upaa.app" "$out/before.app"; ditto "$out/b/build/upaa.app" "$out/after.app"
for which in before after; do codesign --force --sign - "$out/$which.app"; done
# The one before twice, for what the turns differ by themselves.
ditto "$out/before.app" "$out/same.app"
apps="before after same"
for turn in 1 2 3 4 5 6; do
  for which in $apps; do sh scripts/measure/tmp/idle.sh "$which" "$out/$which.app" "$out" "$results"; done
  apps="${apps#* } ${apps%% *}"
done
echo '{}' > "$out/results.json"
