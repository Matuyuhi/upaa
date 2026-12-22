#!/bin/bash
# Throwaway (#371): the speed of the first frame after a rest and of switching tabs, the memory, and blank frames on
# video, for main (base), the spare drawables given up (spare), and trials for hidden tabs (trial, by UPAA_X).
set -eu
cd "$(dirname "$0")/.."
# The pull request's own commit, without what came to main since, so that the patches apply.
if git rev-parse -q --verify HEAD^2 > /dev/null; then git checkout -q --detach HEAD^2; fi
git log --oneline -2
out="$PWD/build/measure"; rm -rf "$out"; mkdir -p "$out/config/upaa"
echo 'mascot = false' > "$out/config/upaa/config"
pid= vpid=
finish() { [ -z "$pid" ] || kill "$pid" 2> /dev/null || true; [ -z "$vpid" ] || kill "$vpid" 2> /dev/null || true; }
trap finish EXIT

zig build -Doptimize=ReleaseFast
build() {
  CONFIG=release sh scripts/build-app.sh > "$out/build-$1.txt" 2>&1 || { tail -40 "$out/build-$1.txt"; exit 1; }
  rm -rf "build/$1.app"; cp -R build/upaa.app "build/$1.app"
  git checkout -q Sources core; git clean -fdq Sources core tests
  echo "built $1"
}
python3 scripts/measure/ab/probe.py; build base
git apply scripts/measure/ab/hidden.patch; python3 scripts/measure/ab/probe.py; build hidden
git apply scripts/measure/ab/compress.patch; zig build -Doptimize=ReleaseFast; python3 scripts/measure/ab/probe.py; build compress
[ -f build/bench.txt ] || head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt

cat > "$out/window.swift" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] { print(id) }
SWIFT
swiftc -O "$out/window.swift" -o "$out/window"
# How much each frame of a movie varies in brightness in the middle of the pane; a blank frame hardly does.
cat > "$out/blank.swift" <<'SWIFT'
import AVFoundation
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let done = DispatchSemaphore(value: 0)
Task {
    let track = try await asset.loadTracks(withMediaType: .video)[0]
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    reader.startReading()
    var spreads: [(Double, Double)] = []
    while let sample = output.copyNextSampleBuffer(), let image = CMSampleBufferGetImageBuffer(sample) {
        CVPixelBufferLockBaseAddress(image, .readOnly)
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image), row = CVPixelBufferGetBytesPerRow(image)
        let bytes = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0, squares = 0.0, n = 0.0
        for y in stride(from: height / 4, to: height * 3 / 4, by: 2) {
            for x in stride(from: width * 3 / 10, to: width * 6 / 10, by: 2) {
                let v = Double(bytes[y * row + x * 4 + 1]); sum += v; squares += v * v; n += 1
            }
        }
        CVPixelBufferUnlockBaseAddress(image, .readOnly)
        spreads.append((CMSampleBufferGetPresentationTimeStamp(sample).seconds, (squares / n - sum / n * sum / n).squareRoot()))
    }
    let sorted = spreads.map(\.1).sorted(), middle = sorted[sorted.count / 2]
    let low = spreads.filter { $0.1 < middle / 2 }
    print("frames \(spreads.count), spread min \(sorted.first!) median \(middle) max \(sorted.last!), below half the median: \(low.count) \(low.prefix(12))")
    done.signal()
}
done.wait()
SWIFT
swiftc -O "$out/blank.swift" -o "$out/blank"
cat > "$out/vdisplay.m" <<'OBJC'
#import <Cocoa/Cocoa.h>
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes;
@property unsigned hiDPI;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned displayID;
@end
int main(int argc, char **argv) {
  @autoreleasepool {
    unsigned w = atoi(argv[1]), h = atoi(argv[2]);  // points; the display has twice as many pixels each way
    CGDirectDisplayID old = CGMainDisplayID();
    CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    d.queue = dispatch_get_main_queue();
    d.name = @"measure";
    d.maxPixelsWide = w * 2; d.maxPixelsHigh = h * 2;
    d.sizeInMillimeters = CGSizeMake(w * 0.2, h * 0.2);
    d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = w;
    CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    s.hiDPI = 1;
    s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:w height:h refreshRate:60]];
    BOOL ok = v && [v applySettings:s];
    printf("virtual display %u applied %d\n", v.displayID, ok);
    [NSThread sleepForTimeInterval:2];
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(v.displayID, (__bridge CFDictionaryRef)@{(__bridge id)kCGDisplayShowDuplicateLowResolutionModes: @YES}));
    CGDisplayModeRef pick = NULL;
    for (id m in modes) {
      CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
      printf("mode %zux%zu pixels %zux%zu\n", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode), CGDisplayModeGetPixelWidth(mode), CGDisplayModeGetPixelHeight(mode));
      if (CGDisplayModeGetWidth(mode) == w && CGDisplayModeGetPixelWidth(mode) == w * 2) pick = mode;
    }
    CGDisplayConfigRef c;
    CGBeginDisplayConfiguration(&c);
    if (pick) CGConfigureDisplayWithDisplayMode(c, v.displayID, pick, NULL);
    CGConfigureDisplayOrigin(c, v.displayID, 0, 0);
    CGConfigureDisplayOrigin(c, old, w, 0);
    printf("configured %d\n", CGCompleteDisplayConfiguration(c, kCGConfigureForSession));
    [NSThread sleepForTimeInterval:2];
    [NSApplication sharedApplication];
    for (NSScreen *screen in NSScreen.screens) printf("screen %s scale %.0f\n", NSStringFromRect(screen.frame).UTF8String, screen.backingScaleFactor);
    printf("ready\n"); fflush(stdout);
    [[NSRunLoop mainRunLoop] run];
  }
}
OBJC
clang -fobjc-arc -framework Cocoa "$out/vdisplay.m" -o "$out/vdisplay" || echo "no vdisplay"
use_display() {
  [ -z "$vpid" ] || { kill "$vpid" || true; wait "$vpid" || true; vpid=; sleep 3; }
  [ -n "${1:-}" ] || return 0
  "$out/vdisplay" "$1" "$2" > "$out/vdisplay.txt" 2>&1 &
  vpid=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q ready "$out/vdisplay.txt" && break; sleep 1; done
  cat "$out/vdisplay.txt"
}

sys() { osascript -e "tell application \"System Events\" to $1" || echo "failed: $1" >&2; }
start() {
  defaults delete com.matuyuhi.upaa 2> /dev/null || true
  UPAA_X="$2" XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "build/$1.app/Contents/MacOS/upaa" -AppleLanguages '(en)' > /dev/null 2> "$out/err.txt" &
  pid=$!
  for _ in $(seq 60); do [ -z "$("$out/window" "$pid")" ] || break; sleep 0.25; done
  sleep 2
  sys "set frontmost of (first process whose unix id is $pid) to true"
  sys "tell (first process whose unix id is $pid) to set position of window 1 to {0, 25}"
  sys "tell (first process whose unix id is $pid) to set size of window 1 to {$W, $H}"
  sleep 2
}
quit() { kill "$pid"; wait "$pid" 2> /dev/null || true; pid=; }
type_line() { sys "keystroke \"$1\""; sys 'key code 36'; }
mib() { vmmap --summary "$pid" 2> /dev/null | awk '/^Physical footprint:/ {print $3}'; }
drawables() { vmmap "$pid" 2> /dev/null | awk '/CAMetalLayer/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+x[0-9]+$/) n[$i]++ } END { for (k in n) printf " %s*%d", k, n[k] }'; }
# Middle, 90th and highest of the times of each kind.
stats() {
  for what in DONE SHOWN; do for kind in rest busy back focus firstkey; do
    grep "^$what $kind " "$out/err.txt" | awk '{print $3}' | sort -n | awk -v name="$1 $what $kind" '
      {v[NR] = $1} END {if (NR) printf "TIME | %s | n %d | middle %.2f | 90%% %.2f | max %.2f ms\n", name, NR, v[int((NR + 1) / 2)], v[int(NR * 0.9 + 0.5)], v[NR]}'
  done; done
}
round() {
  app=$1 x=$2 name="$1"
  start "$app" "$x"
  type_line 'ls -la /usr/bin'
  sleep 14; echo "MEMORY | $name | 1 tab, typed into | $(mib) |$(drawables)"
  for _ in 1 2 3 4; do sys 'keystroke "a"'; sleep 6.5; done
  for _ in $(seq 12); do sys 'keystroke "b"'; sleep 0.3; done
  sys 'key code 32 using control down'
  for _ in 1 2 3 4; do
    sys 'set frontmost of process "Finder" to true'; sleep 8
    sys "set frontmost of (first process whose unix id is $pid) to true"; sleep 0.3
    sys 'keystroke "c"'; sleep 0.5; sys 'keystroke "d"'; sleep 0.5
  done
  sys 'key code 32 using control down'
  sys 'set frontmost of process "Finder" to true'; sleep 14
  echo "MEMORY | $name | 1 tab, another app in front | $(mib) |$(drawables)"
  sys "set frontmost of (first process whose unix id is $pid) to true"
  for _ in 1 2 3; do sys 'keystroke "t" using command down'; sleep 1.5; type_line 'ls -la /usr/bin'; sleep 0.5; done
  sleep 14; echo "MEMORY | $name | 4 tabs, typed into | $(mib) |$(drawables)"
  for _ in 1 2 3 4 5; do for t in 1 2 3 4; do sys "keystroke \"$t\" using command down"; sleep 0.4; done; done
  sys 'set frontmost of process "Finder" to true'; sleep 14
  echo "MEMORY | $name | 4 tabs, another app in front | $(mib) |$(drawables)"
  stats "$name"
  quit
}
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
# A tab with a full scrollback: its memory just after the output and at rest, and the frames of scrolling through it.
history() {
  name="$1"
  start "$1" ""
  type_line "cat $PWD/build/$2.txt"
  sleep 3; echo "HISTORY | $name | $2 | just printed | $(mib) | cpu $(cpu)"
  sleep 16; echo "HISTORY | $name | $2 | at rest | $(mib) | cpu $(cpu)"
  : > "$out/seen.txt"; seen=$(wc -l < "$out/err.txt")
  for _ in $(seq 10); do sys 'key code 116 using command down'; sleep 0.1; done
  sys 'key code 115 using command down'; sleep 0.5
  for _ in $(seq 10); do sys 'key code 121 using command down'; sleep 0.1; done
  sys 'key code 119 using command down'; sleep 1
  tail -n +"$((seen + 1))" "$out/err.txt" > "$out/scroll.txt"; cp "$out/scroll.txt" "$out/err.txt"
  stats "$name scrolling"
  echo "HISTORY | $name | $2 | after scrolling | $(mib) | cpu $(cpu)"
  quit
}
video() {
  name="$1[$2]"
  start "$1" "$2"
  type_line 'ls -la /usr/bin'; sys 'keystroke "t" using command down'; sleep 1.5; type_line 'ls -la /usr/bin'; sleep 1
  screencapture -x -v -V 10 -R "0,25,$W,$H" "$out/switch.mov" & rec=$!
  sleep 2
  for _ in 1 2 3 4 5 6 7; do sys 'keystroke "1" using command down'; sleep 0.4; sys 'keystroke "2" using command down'; sleep 0.4; done
  wait "$rec" || true
  echo "VIDEO | $name | $("$out/blank" "$out/switch.mov" 2>&1)"
  rm -f "$out/switch.mov"; quit
}
# Quit and opened again: whether the window comes back at its size and place, and what the system kept.
restore() {
  defaults delete com.matuyuhi.upaa 2> /dev/null || true
  defaults write com.matuyuhi.upaa NSQuitAlwaysKeepsWindows -bool true
  state="$HOME/Library/Saved Application State/com.matuyuhi.upaa.savedState"
  rm -rf "$state"
  for step in first again; do
    open -n --env UPAA_X="$2" --env UPAA_NO_UPDATE_CHECK=1 --env XDG_CONFIG_HOME="$out/config" "build/$1.app"; sleep 5
    p=$(pgrep -n -x upaa)
    if [ $step = first ]; then
      sys "tell (first process whose unix id is $p) to set position of window 1 to {140, 90}"
      sys "tell (first process whose unix id is $p) to set size of window 1 to {1200, 700}"; sleep 3
    fi
    echo "RESTORE | $1[$2] | $step | windows $(sys "count windows of (first process whose unix id is $p)") at $(sys "get position of window 1 of (first process whose unix id is $p)") size $(sys "get size of window 1 of (first process whose unix id is $p)")"
    sys "set frontmost of (first process whose unix id is $p) to true"; sys 'keystroke "q" using command down'; sleep 3
    kill "$p" 2> /dev/null && echo "still running after Cmd-Q"
    ls -l "$state" 2> /dev/null | awk '{print "   ", $5, $9}'
  done
}

W=2560 H=1400; use_display 2560 1440
round base ""; round hidden ""; round hidden ""; round base ""; round base ""; round hidden ""
# Text as a program prints it, beside the random letters of bench.txt, which compress worse.
sources=$(find Sources core/src -name '*.swift' -o -name '*.zig')
for _ in $(seq 15); do cat $sources; done > build/text.txt; ls -l build/text.txt
for t in text bench text; do history base $t; history compress $t; done
W=1512 H=900; use_display 1512 982
video base ""; video hidden ""; video hidden ""
use_display
echo '{}' > "$out/results.json"
