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

# Build
start=$(now)
zig build -Doptimize=ReleaseFast --summary all
zig_done=$(now)
CONFIG=release sh scripts/build-app.sh > /dev/null
app_done=$(now)
record build_zig_s "$(calc 1 "$zig_done - $start")"
record build_swift_and_bundle_s "$(calc 1 "$app_done - $zig_done")"

# Size
app=build/upaa.app
bin="$app/Contents/MacOS/upaa"
record app_kib "$(du -sk "$app" | cut -f1)"
ditto -c -k --keepParent "$app" "$out/upaa.zip"
record zip_kib "$(kib "$out/upaa.zip")"
record binary_kib "$(kib "$bin")"
record core_lib_kib "$(kib zig-out/lib/libupaacore.a)"
record metallib_kib "$(kib "$app/Contents/Resources/default.metallib")"

# Without a window: how fast cat goes through a session, and one frame's build (as in test.sh).
[ -f build/bench.txt ] || head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
bench="$("$bin" --bench-headless "$PWD/build/bench.txt")"
record headless_cat_mb_per_s "$(echo "$bench" | sed -n 's/^cat (no rendering): \([0-9.]*\) MB\/s.*/\1/p')"
record headless_frame_ms "$(echo "$bench" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p')"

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
# Each launch starts at the default size, so upaa's saved windows are deleted, and put back at the end, for a Mac in use.
# The defaults of the bundle ID before com.matuyuhi.upaa too, since the first launch copies them and marks them copied
# (OldIdentifier.swift).
domains="com.matuyuhi.upaa local.upaa"
for domain in $domains; do
  defaults export "$domain" "$out/$domain.plist" 2> /dev/null || rm -f "$out/$domain.plist"
done
# Also on a failure on the way, which leaves no app running.
finish() {
  [ -z "$pid" ] || kill "$pid" 2> /dev/null || true
  for domain in $domains; do
    if [ -f "$out/$domain.plist" ]; then defaults import "$domain" "$out/$domain.plist"; else defaults delete "$domain" 2> /dev/null || true; fi
  done
}
trap finish EXIT
launch() {
  # Each launch starts with no config file, and without the daily update check.
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$bin" -AppleLanguages '(en)' > /dev/null &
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

# From starting the process to its window on screen, the middle of three. Calculator's, for how fast the runner opens
# any app's window, and upaa --version's, for the part before AppKit starts.
launch_time() {
  : > "$out/launch.txt"
  for i in 1 2 3; do
    start=$(now)
    "$1"
    wait_window
    echo "$(calc 3 "$(now) - $start")" >> "$out/launch.txt"
    quit
  done
}
# THROWAWAY for #344, not for main: lines written one at a time through upaa's window, through a pty read by a program
# that does nothing with them (by how it reads), and through Terminal.app, in the same run.
cat > "$out/ptybench.c" <<'PTYBENCH'
// Throwaway: how fast lines written one at a time come through a pty, by how the master side reads.
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <util.h>
#else
#include <pty.h>
#endif

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec + t.tv_nsec / 1e9;
}
static double cpu(int who) {
  struct rusage r;
  getrusage(who, &r);
  return r.ru_utime.tv_sec + r.ru_utime.tv_usec / 1e6 + r.ru_stime.tv_sec + r.ru_stime.tv_usec / 1e6;
}
static void spin(double us) {
  double end = now() + us / 1e6;
  while (now() < end) {}
}
static void yield_for(double us) {
  double end = now() + us / 1e6;
  while (now() < end) sched_yield();
}

// modes: poll, block, drain (nonblocking until EAGAIN, then poll), sleep:<us>, spin:<us>, yield:<us>,
// busy:<us> (nonblocking; after EAGAIN keep trying for <us> before poll),
// lag:<us> (after a read that came within <gap> of the one before, spin <us> before the next read)
int main(int argc, char **argv) {
  const char *mode = argv[1];
  const char *command = argv[2];
  double arg = 0;
  const char *colon = strchr(mode, ':');
  if (colon) arg = atof(colon + 1);

  if (!strcmp(mode, "gran")) {
    for (int us = 1; us <= 1000; us *= 10) {
      double t = now();
      for (int i = 0; i < 200; i++) usleep(us);
      printf("usleep(%d) takes %.1f us\n", us, (now() - t) / 200 * 1e6);
    }
    double t = now();
    for (int i = 0; i < 100000; i++) sched_yield();
    printf("sched_yield takes %.2f us\n", (now() - t) / 100000 * 1e6);
    return 0;
  }
  struct winsize size = {24, 80, 0, 0};
  int master;
  double start = now();
  pid_t pid = forkpty(&master, NULL, NULL, &size);
  if (pid == 0) {
    execl("/bin/sh", "sh", "-c", command, (char *)NULL);
    _exit(127);
  }
  int nonblocking = !strncmp(mode, "drain", 5) || !strncmp(mode, "busy", 4);
  if (nonblocking) fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK);

  static char buf[64 * 1024];
  long reads = 0, bytes = 0, polls = 0, empty = 0, largest = 0;
  struct pollfd fds[1] = {{master, POLLIN, 0}};
  double last = 0;
  for (;;) {
    if (!strncmp(mode, "block", 5)) {
    } else if (nonblocking) {
    } else {
      polls++;
      if (poll(fds, 1, -1) < 0) break;
    }
    ssize_t n = read(master, buf, sizeof buf);
    if (n < 0 && errno == EAGAIN) {
      empty++;
      if (!strncmp(mode, "busy", 4)) {
        double end = now() + arg / 1e6;
        while ((n = read(master, buf, sizeof buf)) < 0 && errno == EAGAIN && now() < end) empty++;
      }
      if (n < 0 && errno == EAGAIN) {
        polls++;
        if (poll(fds, 1, -1) < 0) break;
        continue;
      }
    }
    if (n <= 0) break;
    reads++;
    bytes += n;
    if (n > largest) largest = n;
    if (!strncmp(mode, "sleep", 5)) usleep((useconds_t)arg);
    if (!strncmp(mode, "spin", 4)) spin(arg);
    if (!strncmp(mode, "yield", 5)) yield_for(arg);
    if (!strncmp(mode, "lag", 3)) {
      double t = now();
      if (t - last < 50e-6) spin(arg);
      last = now();
    }
  }
  int status;
  waitpid(pid, &status, 0);
  printf("%-10s wall %6.2f s  reader cpu %5.2f s  children cpu %5.2f s  reads %8ld  polls %8ld  empty %9ld  bytes/read %7.1f  largest %ld\n",
         mode, now() - start, cpu(RUSAGE_SELF), cpu(RUSAGE_CHILDREN), reads, polls, empty, reads ? (double)bytes / reads : 0, largest);
  return 0;
}
PTYBENCH
cc -O2 -o "$out/ptybench" "$out/ptybench.c"
sysctl hw.ncpu || true
lines="yes | head -n 2000000"
printf '#!/bin/sh\n/usr/bin/time -p sh -c "%s" 2> %s/terminal.time\n' "$lines" "$out" > "$out/terminal.command"
chmod +x "$out/terminal.command"
launch
wait_window
sleep 6
for round in 1 2 3; do
  echo "=== round $round"
  timed "upaa_$round" "sh -c '$lines'"
  for mode in poll block drain sleep:50; do "$out/ptybench" "$mode" "$lines"; done
  # The same with upaa hidden (Cmd-H), so it draws nothing: the command waits 4 seconds for that first.
  file="$out/hidden_$round.time"
  before=$(cpu)
  keys -e "tell application \"System Events\" to keystroke \"sleep 4; /usr/bin/time -p sh -c '$lines' 2> $file; clear\"" \
    -e 'tell application "System Events" to key code 36'
  sleep 1
  osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to false"
  deadline=$(( $(date +%s) + 120 ))
  until grep -q '^real' "$file" 2>/dev/null; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "hidden: did not finish"; break; }
    sleep 0.1
  done
  echo "upaa hidden: $(awk '/^real/ { print $2 }' "$file") s, app cpu $(calc 2 "$(cpu) - $before") s"
  osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to true"
  sleep 2
  rm -f "$out/terminal.time"
  open -a Terminal "$out/terminal.command" || echo "Terminal.app did not open"
  deadline=$(( $(date +%s) + 90 ))
  until grep -q '^real' "$out/terminal.time" 2>/dev/null; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "Terminal.app did not finish in 90 seconds"; break; }
    sleep 0.2
  done
  echo "Terminal.app: $(awk '/^real/ { print $2 }' "$out/terminal.time" 2>/dev/null) s"
  sleep 1
done
killall Terminal || true
quit
pid=
echo '{}' > "$out/results.json"
exit 0

launch_time launch
record launch_to_window_s "$(sort -n "$out/launch.txt" | sed -n 2p)"
launch_time calculator
record calculator_launch_to_window_s "$(sort -n "$out/launch.txt" | sed -n 2p)"
: > "$out/version.txt"
for i in 1 2 3; do
  start=$(now)
  "$bin" --version > /dev/null
  echo "$(calc 3 "$(now) - $start")" >> "$out/version.txt"
done
record version_exit_s "$(sort -n "$out/version.txt" | sed -n 2p)"

launch
wait_window
# The mascot greets for about 2 seconds, then idles.
sleep 8
record idle_cpu_percent "$(cpu_over 20)"
record idle_footprint_mib "$(footprint)"

# Hidden (Cmd-H): nothing on screen needs drawing.
osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to false"
sleep 3
record hidden_cpu_percent "$(cpu_over 20)"
osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to true"
sleep 2

# In a git repository, where the tab list's subtitle and the changes panel read git every 3 seconds.
keys -e "tell application \"System Events\" to keystroke \"cd $PWD; clear\"" -e 'tell application "System Events" to key code 36'
sleep 5
record idle_in_repo_cpu_percent "$(cpu_over 20)"

# Output through the window, drawn as it comes.
timed cat_15mb "cat $PWD/build/bench.txt"
timed yes_2m_lines "sh -c 'yes | head -n 2000000'"

# As Claude Code draws while it works: a spinner in the window's title, a block of lines drawn again in place under it,
# or both, each tick. Each runs for claude_s and is measured over its middle claude_measure_s.
claude_s=16
claude_measure_s=10
claude_settle_s=3
# After each, for its last frame and the clear.
claude_gap_s=1
cat > "$out/claude.pl" <<'PERL'
use strict;
use Time::HiRes qw(sleep time);
my ($what, $seconds) = @ARGV;
my $tick_s = 0.1;
my $block_lines = 6;
my $orange = 208;
my $tokens_per_tick = 37;
my @spinner = map { chr } (0x2802, 0x2804, 0x2810, 0x2820, 0x2840, 0x2880);
binmode STDOUT, ':utf8';
$| = 1;
my $end = time + $seconds;
for (my $i = 0; time < $end; $i++) {
  my $spin = $spinner[$i % @spinner];
  print "\e]0;$spin Fixing the build\a" if $what ne 'screen';
  if ($what ne 'title') {
    print "\e[${block_lines}A" if $i;
    printf "\e[38;5;%dm%s Working\x{2026} (%ds, %d tokens)\e[0m\e[K\n", $orange, $spin, $i * $tick_s, $i * $tokens_per_tick;
    print "\e[2m  line $_ of the block\e[0m\e[K\n" for 2 .. $block_lines;
  }
  sleep $tick_s;
}
PERL
for what in title screen both; do
  keys -e "tell application \"System Events\" to keystroke \"perl $out/claude.pl $what $claude_s; clear\"" \
    -e 'tell application "System Events" to key code 36'
  sleep "$claude_settle_s"
  record "claude_${what}_cpu_percent" "$(cpu_over "$claude_measure_s")"
  sleep "$(( claude_s - claude_settle_s - claude_measure_s + claude_gap_s ))"
done

# Four tabs, the last split in two: five shells.
keys -e 'tell application "System Events" to keystroke "t" using command down' -e 'delay 1' \
  -e 'tell application "System Events" to keystroke "t" using command down' -e 'delay 1' \
  -e 'tell application "System Events" to keystroke "t" using command down' -e 'delay 1' \
  -e 'tell application "System Events" to keystroke "d" using command down'
sleep 8
record five_panes_idle_cpu_percent "$(cpu_over 20)"
record five_panes_footprint_mib "$(footprint)"
quit
pid=

awk -F '\t' 'BEGIN { printf "{" } { printf "%s\"%s\": %s", (NR > 1 ? ", " : ""), $1, $2 } END { print "}" }' "$results" > "$out/results.json"
cat "$out/results.json"
