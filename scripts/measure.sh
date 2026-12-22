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
  git checkout -q HEAD -- Sources
  echo "built $1"
}
python3 scripts/measure/ab/probe.py; build spare
git checkout -q HEAD~2 -- Sources; python3 scripts/measure/ab/probe.py; build base
cat > "$out/window.swift" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] { print(id) }
SWIFT
swiftc -O "$out/window.swift" -o "$out/window"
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
  for what in DONE SHOWN; do for kind in rest busy back focus afterfocus firstkey; do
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
  sleep 20; echo "MEMORY | $name | 1 tab, another app in front, 20 s later | $(mib) |$(drawables)"
  sys "set frontmost of (first process whose unix id is $pid) to true"
  for _ in 1 2 3; do sys 'keystroke "t" using command down'; sleep 1.5; type_line 'ls -la /usr/bin'; sleep 0.5; done
  sleep 14; echo "MEMORY | $name | 4 tabs, typed into | $(mib) |$(drawables)"
  for _ in 1 2 3 4 5; do for t in 1 2 3 4; do sys "keystroke \"$t\" using command down"; sleep 0.4; done; done
  sys 'set frontmost of process "Finder" to true'; sleep 14
  echo "MEMORY | $name | 4 tabs, another app in front | $(mib) |$(drawables)"
  stats "$name"
  split_panes "$name"
}
# The app ended with a trap here once: what it said, and where it was.
split_panes() {
  sys "set frontmost of (first process whose unix id is $pid) to true"
  sys 'keystroke "d" using command down'; sleep 1; sys 'keystroke "d" using {command down, shift down}'; sleep 14
  if kill -0 "$pid" 2> /dev/null; then
    echo "MEMORY | $1 | 4 tabs, the last with 3 panes | $(mib) |$(drawables)"
    quit
  else
    wait "$pid" 2> /dev/null || true; pid=
    echo "CRASH | $1"; grep -v '^DONE\|^SHOWN' "$out/err.txt" | cut -c1-400 | head -40
    sleep 5
    for f in "$HOME"/Library/Logs/DiagnosticReports/upaa*.ips; do
      [ -e "$f" ] || continue
      echo "$f"; tail -n +2 "$f" | jq -r '(.exception | tostring), (.asi // {} | tostring), (.lastExceptionBacktrace // [] | .[:25][] | "  threw at \(.symbol // .imageOffset)"), (.faultingThread as $t | .threads[$t].frames[:25][] | "  \(.symbol // .imageOffset)")'
      rm -f "$f"
    done
  fi
}
W=2560 H=1400; use_display 2560 1440
round base ""; round spare ""; round spare ""; round base ""; round base ""; round spare ""
use_display
echo '{}' > "$out/results.json"
