#!/bin/sh
# Measures how big and how fast upaa is, for the weekly measurements (.github/workflows/measure.yml).
# Builds the release app, then launches it and presses keys with System Events, as the launch screenshots in test.yml do,
# so it needs a Mac with a desktop session that allows that. Prints each number and writes build/measure/results.json
# (name: number). Names ending in _per_s are better higher; all others are better lower.
# The workflow runs it without the build cache, so the build times are of a cold build.
set -eu
cd "$(dirname "$0")/.."

out="$PWD/build/measure"
rm -rf "$out"
mkdir -p "$out/config"
results="$out/results.tsv"
: > "$results"

now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
calc() { awk "BEGIN { printf \"%.$1f\", $2 }"; }
record() {
  case "$2" in '' | *[!0-9.]* | *.*.*) echo "no number for $1: $2" >&2; exit 1 ;; esac
  printf '%s\t%s\n' "$1" "$2" >> "$results"
  echo "$1: $2"
}
kib() { echo $(( $(stat -f%z "$1") / 1024 )); }

# Throwaway: switches read from UPAA_X, put into the checkout only here (#371).
/usr/bin/python3 - <<'PY'
p = "Sources/UpaaKit/Terminal/TerminalView.swift"
s = open(p).read()
def sub(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
sub("""        // A renderer starts with the keyboard, for""", """        if Self.x.contains("two") { (layer as? CAMetalLayer)?.maximumDrawableCount = 2 }
        // A renderer starts with the keyboard, for""")
sub("""                if drawableSize != size { metal.drawableSize = size }
            } else if""", """                if drawableSize != size { metal.drawableSize = size }
            } else if""")
sub("""        guard let pass = currentRenderPassDescriptor,""", """        let trimmed = self.trimmed
        self.trimmed = false
        if let metal = layer as? CAMetalLayer, metal.drawableSize == Self.hiddenDrawableSize { metal.drawableSize = drawableSize }
        let asked = DispatchTime.now().uptimeNanoseconds
        defer {
            if Self.x.contains("time") {
                let ms = Double(DispatchTime.now().uptimeNanoseconds - asked) / 1e6
                FileHandle.standardError.write(Data("draw \\(trimmed ? "after-trim" : "normal") \\(ms) ms\\n".utf8))
            }
            if Self.x.contains("idle") {
                idleTrim?.invalidate()
                idleTrim = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                    guard let self, self.window != nil, let metal = self.layer as? CAMetalLayer else { return }
                    let size = self.drawableSize
                    self.releaseDrawables()
                    metal.drawableSize = Self.hiddenDrawableSize
                    if self.drawableSize != size { metal.drawableSize = size }
                    self.trimmed = true
                }
            }
        }
        guard let pass = currentRenderPassDescriptor,""")
sub("""    let session: TerminalSession
""", """    let session: TerminalSession
    static let x = ProcessInfo.processInfo.environment["UPAA_X"] ?? ""
    private var idleTrim: Timer?
    private var trimmed = false
""")
sub("""                if drawableSize != size { metal.drawableSize = size }
            } else if""", """                if drawableSize != size { metal.drawableSize = size }
                if Self.x.contains("relayer") {
                    let new = CAMetalLayer()
                    new.device = metal.device
                    new.pixelFormat = metal.pixelFormat
                    new.framebufferOnly = metal.framebufferOnly
                    new.isOpaque = metal.isOpaque
                    new.contentsScale = metal.contentsScale
                    new.contentsGravity = metal.contentsGravity
                    new.colorspace = metal.colorspace
                    new.drawableSize = Self.hiddenDrawableSize
                    releaseDrawables()
                    layer = new
                }
                if Self.x.contains("rewants") {
                    releaseDrawables()
                    wantsLayer = false
                    wantsLayer = true
                    (layer as? CAMetalLayer)?.drawableSize = size
                }
                FileHandle.standardError.write(Data("hidden: view \\(drawableSize) layer \\((layer as? CAMetalLayer)?.drawableSize ?? .zero) \\(type(of: layer))\\n".utf8))
            } else if""")
sub("""    /// A tab that comes back into the window needs a frame, since""", """    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        guard Self.x.contains("will"), new == nil, window != nil, let metal = layer as? CAMetalLayer else { return }
        metal.presentsWithTransaction = true
        metal.drawableSize = Self.hiddenDrawableSize
        if let drawable = metal.nextDrawable(), let buffer = commandQueue.makeCommandBuffer() {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        }
        if Self.x.contains("flushwill") { CATransaction.flush() }
        metal.presentsWithTransaction = false
    }

    /// A tab that comes back into the window needs a frame, since""")
open(p, "w").write(s)
p = "Sources/UpaaKit/App/AppDelegate.swift"
s = open(p).read()
sub("""        window.restorationClass = Self.self
""", """        window.restorationClass = Self.self
        if TerminalView.x.contains("nosnap") { window.disableSnapshotRestoration() }
""")
open(p, "w").write(s)
PY

# Build
start=$(now)
zig build -Doptimize=ReleaseFast --summary all
zig_done=$(now)
CONFIG=release sh scripts/build-app.sh > /dev/null
app_done=$(now)
app=build/upaa.app
bin="$app/Contents/MacOS/upaa"

# With a window. Prints the id of the window owned by the given process, or nothing yet.
cat > "$out/window.swift" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] {
    print(id)
}
SWIFT
swiftc -O "$out/window.swift" -o "$out/window"

pid=
vpid=
# Each launch starts at the default size, so upaa's saved windows are deleted, and put back at the end, for a Mac in use.
# The defaults of the bundle ID before com.matuyuhi.upaa too, since the first launch copies them and marks them copied
# (OldIdentifier.swift).
domains="com.matuyuhi.upaa local.upaa"
for domain in $domains; do
  defaults export "$domain" "$out/$domain.plist" 2> /dev/null || rm -f "$out/$domain.plist"
done
# Also on a failure on the way, which leaves no app running.
finish() {
  [ -z "$vpid" ] || kill "$vpid" 2> /dev/null || true
  [ -z "$pid" ] || kill "$pid" 2> /dev/null || true
  for domain in $domains; do
    if [ -f "$out/$domain.plist" ]; then defaults import "$domain" "$out/$domain.plist"; else defaults delete "$domain" 2> /dev/null || true; fi
  done
}
trap finish EXIT
launch() {
  # Each launch starts with no config file, and without the daily update check.
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  UPAA_X="${x:-}" XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$bin" -AppleLanguages '(en)' > /dev/null 2> "$out/err.txt" &
  pid=$!
}
calculator() {
  /System/Applications/Calculator.app/Contents/MacOS/Calculator > /dev/null 2>&1 &
  pid=$!
}
quit() {
  kill "$pid"
  wait "$pid" || true
}
# Waits for the window to be on screen.
wait_window() {
  deadline=$(( $(date +%s) + 30 ))
  until [ -n "$("$out/window" "$pid")" ]; do
    kill -0 "$pid" || { echo "the app exited during launch" >&2; exit 1; }
    [ "$(date +%s)" -lt "$deadline" ] || { echo "the app opened no window in 30 seconds" >&2; exit 1; }
    sleep 0.02
  done
}
keys() {
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"
}
# CPU seconds the app has used so far (ps prints [hours:]minutes:seconds).
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
# Percent of one core the app used over the given seconds.
cpu_over() {
  before=$(cpu)
  sleep "$1"
  calc 2 "($(cpu) - $before) / $1 * 100"
}
# The app's physical footprint in MiB, as Activity Monitor's Memory column (Metal buffers included).
footprint() {
  vmmap --summary "$pid" 2>/dev/null | awk '/^Physical footprint:/ {
    v = $3; u = substr(v, length(v)); v = substr(v, 1, length(v) - 1)
    if (u == "K") v /= 1024; else if (u == "G") v *= 1024
    printf "%.1f", v }'
}
# Types the command into the window and waits for it to write its time (/usr/bin/time -p) into the given file.
# Prints the seconds it took, and records the app's CPU seconds meanwhile under the given name.
timed() {
  file="$out/$1.time"
  before=$(cpu)
  keys -e "tell application \"System Events\" to keystroke \"/usr/bin/time -p $2 2> $file; clear\"" \
    -e 'tell application "System Events" to key code 36'
  deadline=$(( $(date +%s) + 180 ))
  until grep -q '^real' "$file" 2>/dev/null; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "$2 did not finish in 180 seconds" >&2; exit 1; }
    sleep 0.1
  done
  record "$1_s" "$(awk '/^real/ { print $2 }' "$file")"
  record "$1_app_cpu_s" "$(calc 2 "$(cpu) - $before")"
}


# The breakdown.
[ -f build/bench.txt ] || head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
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
sw_vers; sysctl -n hw.model hw.memsize machdep.cpu.brand_string
system_profiler SPDisplaysDataType

use_display() {
  [ -z "$vpid" ] || { kill "$vpid" || true; wait "$vpid" || true; vpid=; sleep 3; }
  [ -n "${1:-}" ] || return 0
  "$out/vdisplay" "$1" "$2" > "$out/vdisplay.txt" 2>&1 &
  vpid=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q ready "$out/vdisplay.txt" && break; sleep 1; done
  cat "$out/vdisplay.txt"
}
trap 'e=$?; finish; exit $e' EXIT
# Fills the main screen with the window.
fill() {
  keys -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set position of window 1 to {0, 25}" \
    -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {$1, $2}" || true
  sleep 1
}
# One line to compare, then the tables.
show() {
  name=$1
  size=$(osascript -e "tell application \"System Events\" to get size of window 1 of (first process whose unix id is $pid)" || echo '?')
  command footprint -p "$pid" > "$out/fp.txt" 2>&1 || true
  vmmap "$pid" > "$out/vm.txt" 2>/dev/null || true
  echo "RESULT | $name | window $size | $(footprint_mib) MiB | IOSurface $(awk '/^IOSurface/ && /\[/ {n++} END {print n+0}' "$out/vm.txt") regions"
  echo "::group::$name details"
  cat "$out/fp.txt"
  grep '^IOSurface' "$out/vm.txt" || true
  vmmap --summary "$pid" 2>/dev/null | sed -n '/^Physical/p;/REGION TYPE/,/TOTAL/p;/MALLOC ZONE/,$p'
  echo "::endgroup::"
}
footprint_mib() {
  vmmap --summary "$pid" 2>/dev/null | awk '/^Physical footprint:/ {
    v = $3; u = substr(v, length(v)); v = substr(v, 1, length(v) - 1)
    if (u == "K") v /= 1024; else if (u == "G") v *= 1024
    printf "%.1f", v }'
}
series() {
  printf 'SERIES | %s |' "$1"
  for _ in 1 2 3 4 5 6 7 8; do printf ' %s' "$(footprint_mib)"; sleep 1; done
  echo
}
press() { osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down"; sleep "${2:-1}"; }
newtabs() { n=0; while [ $n -lt "$1" ]; do press t 1; n=$((n + 1)); done; sleep 8; }
start() { launch; wait_window; }
panes4() { keys; press d; press d; press d; sleep 8; }

# default size, then filled, then split in four, on this screen
round() {
  label=$1 w=$2 h=$3
  x= ; start; series "$label launch"; show "$label default"
  fill "$w" "$h"; sleep 10; show "$label filled"
  panes4; show "$label filled 4 panes"
  quit; pid=
}
# 16 tabs in a filled window, empty and then with full scrollbacks; $4 = switches
tabs16() {
  label=$1 w=$2 h=$3; x=${4:-}
  start; sleep 2; fill "$w" "$h"; sleep 8; show "$label [$x] 1 tab"
  keys; newtabs 15; show "$label [$x] 16 tabs"
  if [ "${5:-}" = scroll ]; then
    n=0
    while [ $n -lt 16 ]; do
      osascript -e "tell application \"System Events\" to keystroke \"cat $PWD/build/bench.txt\"" -e 'tell application "System Events" to key code 36'
      sleep 4
      # the next tab
      osascript -e 'tell application "System Events" to key code 48 using control down'
      sleep 1
      n=$((n + 1))
    done
    sleep 8; show "$label [$x] 16 tabs, scrollback"
    heap "$pid" 2>/dev/null | sed -n 1,40p || true
  fi
  quit; pid=
}


mkdir -p "$out/config/upaa"
scroll_one() {
  osascript -e "tell application \"System Events\" to keystroke \"cat $PWD/build/bench.txt\"" -e 'tell application "System Events" to key code 36'
}
quiet() { echo 'mascot = false' > "$out/config/upaa/config"; }
loud() { rm -f "$out/config/upaa/config"; }

pic() { screencapture -x -o -l "$("$out/window" "$pid")" "$out/$1.png"; echo "PIC | $1 | $(stat -f%z "$out/$1.png") bytes | $(shasum "$out/$1.png" | cut -c1-10)"; }
# The switches' effect: one tab, then 16, with a picture before the drawables go, after, and of a tab come back.
trial() {
  x=$1; name="[$x] $3"; tag=$(echo "$1$3" | tr -d ' '); start; sleep 2; fill 2560 1400; sleep 3; keys
  osascript -e 'tell application "System Events" to keystroke "ls -la /"' -e 'tell application "System Events" to key code 36'
  sleep 0.3; pic "$tag-before"
  sleep "$2"; pic "$tag-after"; show "5k $name 1 tab"
  [ -z "${4:-}" ] || {
    keys; newtabs 15; pic "$tag-new"; show "5k $name 16 tabs"
    press 1 0.2; pic "$tag-back-soon"; sleep 3; pic "$tag-back"; show "5k $name 16 tabs, the first again"
  }
  grep hidden "$out/err.txt" | sort | uniq -c || true
  quit; pid=
}
use_display 2560 1440
quiet
trial "will flushwill" 4 quiet 16
trial relayer 4 quiet 16
trial rewants 4 quiet 16
use_display
echo '{}' > "$out/results.json"
