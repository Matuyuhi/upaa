#!/bin/sh
# Throwaway experiment for #300 and #297. Not to be merged.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/exp"
rm -rf "$out"; mkdir -p "$out/config/upaa" "$out/claude/sessions"
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
calc() { awk "BEGIN { printf \"%.$1f\", $2 }"; }
zig build -Doptimize=ReleaseFast > /dev/null
CONFIG=release sh scripts/build-app.sh > /dev/null
bin="$PWD/build/upaa.app/Contents/MacOS/upaa"
cat > "$out/window.swift" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] { print(id) }
SWIFT
swiftc -O "$out/window.swift" -o "$out/window"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true' EXIT
launch() { # exp, config text
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  printf '%s\n' "$2" > "$out/config/upaa/config"
  UPAA_EXP="$1" CLAUDE_CONFIG_DIR="$out/claude" XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$bin" -AppleLanguages '(en)' > /dev/null &
  pid=$!
  until [ -n "$("$out/window" "$pid")" ]; do sleep 0.05; done
  sleep 6
}
quit() { kill "$pid"; wait "$pid" || true; pid=; }
keys() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"; }
type_cmd() { keys -e "tell application \"System Events\" to keystroke \"$1\"" -e 'tell application "System Events" to key code 36'; }
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
cpu_over() { b=$(cpu); sleep "$1"; calc 2 "($(cpu) - $b) / $1 * 100"; }
run() { # name, command (runs 16 s), measured over 10 s in the middle
  type_cmd "$2; clear"; sleep 3
  echo "$1: $(cpu_over 10)"; sleep 4
}
cat > "$out/title.pl" <<'PERL'
use Time::HiRes qw(sleep time); binmode STDOUT, ':utf8'; $| = 1;
my ($per, $s) = @ARGV; my @sp = map { chr } (0x2802, 0x2804, 0x2810, 0x2820, 0x2840, 0x2880);
my $end = time + $s;
for (my $i = 0; time < $end; $i++) { print join '', map { "\e]0;$sp[($i + $_) % 6] Fixing the build\a" } 1 .. $per; sleep 0.1 }
PERL
cat > "$out/reprint.pl" <<'PERL'
use Time::HiRes qw(sleep time); $| = 1;
my ($lines, $tick, $s, $text) = @ARGV; my $end = time + $s;
for (my $i = 0; time < $end; $i++) {
  print "\e[H\e[2J\e[3J", map { $text ? "$_ of $i: see the issue and the pull request about it\n" : "$_ of $i: see https://example.com/issues/$_ and https://github.com/a/b/pull/$_\n" } 1 .. $lines;
  sleep $tick;
}
PERL
cat > "$out/transcript.pl" <<'PERL'
use Time::HiRes qw(sleep time); $| = 1;
my ($dir, $kib, $tick, $s) = @ARGV; my $end = time + $s;
my $id = '11111111-2222-3333-4444-555555555555'; my $cwd = $ENV{PWD};
(my $name = $cwd) =~ s/[^A-Za-z0-9]/-/g;
mkdir "$dir/projects"; mkdir "$dir/projects/$name";
open my $f, '>', "$dir/sessions/$$.json"; print $f qq({"pid":$$,"sessionId":"$id","cwd":"$cwd","status":"busy"}); close $f;
open my $t, '>>', "$dir/projects/$name/$id.jsonl";
my $big = 'x' x ($kib * 1024);
for (my $i = 0; time < $end; $i++) {
  print $t qq({"cwd":"$cwd","sessionId":"$id","type":"user","toolUseResult":{"content":"$big"}}\n); $t->flush;
  print "\r$i working"; sleep $tick;
}
unlink "$dir/sessions/$$.json";
PERL

echo "## reprint 2000 lines with 4000 links every second for 40 s, measured over 0-10, 15-25 and 30-40 s"
for exp in base noshow nofind setadd; do
  launch "$exp" ""
  type_cmd "perl $out/reprint.pl 2000 1 42; clear"
  echo "reprint_${exp}: $(cpu_over 10) $(sleep 5; cpu_over 10) $(sleep 5; cpu_over 10)"
  sleep 4
  quit
done
echo "## transcript: how often upaa opens it (fs_usage), Claude on and off"
for claude in true false; do
  launch base "claude = $claude"
  type_cmd "perl $out/transcript.pl $out/claude 256 0.5 16; clear"; sleep 4
  b=$(cpu); sudo fs_usage -w -t 8 -f filesys "$pid" > "$out/fs_$claude.txt" 2>&1 || true
  echo "transcript_claude_$claude: $(calc 2 "($(cpu) - $b) / 8 * 100") opens of jsonl: $(grep -c 'jsonl' "$out/fs_$claude.txt") of sessions: $(grep -c 'sessions/' "$out/fs_$claude.txt")"
  sleep 6
  quit
done
