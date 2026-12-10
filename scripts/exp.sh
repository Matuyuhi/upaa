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
my ($lines, $tick, $s) = @ARGV; my $end = time + $s;
for (my $i = 0; time < $end; $i++) {
  print "\e[H\e[2J\e[3J", map { "$_ of $i: see https://example.com/issues/$_ and https://github.com/a/b/pull/$_\n" } 1 .. $lines;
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

echo "## title changes, 10 a second (1) and 10 at a time 10 a second (10)"
for exp in base coalesce noheader nowindowtitle badgeguard; do
  launch "$exp" ""
  run "title1_$exp" "perl $out/title.pl 1 16"
  run "title10_$exp" "perl $out/title.pl 10 16"
  quit
done
echo "## reprint 2000 lines with links every second"
for links in true false; do
  launch base "links-panel = $links"
  run "reprint_links_$links" "perl $out/reprint.pl 2000 1 16"
  quit
done
echo "## transcript: 256 KiB entries with cwd first, two a second"
for claude in true false; do
  launch base "claude = $claude"
  run "transcript_claude_$claude" "perl $out/transcript.pl $out/claude 256 0.5 16"
  quit
done
echo "## git, 20 times each, in this repository"
time_git() { s=$(now); for i in $(seq 20); do eval "$1" > /dev/null 2>&1; done; echo "$2: $(calc 3 "($(now) - $s) / 20 * 1000") ms"; }
d=$PWD
time_git "git -C $d rev-parse --show-toplevel; git -C $d diff HEAD --name-only; git -C $d ls-files --others --exclude-standard; git -C $d branch --show-current; git -C $d log -n 51 --format=%h; git -C $d diff HEAD -- README.md" now_6
time_git "git -C $d rev-parse --show-toplevel; git -C $d status --porcelain=v1 -z -b --untracked-files=all; git -C $d log -n 51 --format=%h; git -C $d diff HEAD -- README.md" status_4
time_git "git -C $d diff HEAD --name-only; git -C $d ls-files --others --exclude-standard; git -C $d branch --show-current" three
time_git "git -C $d status --porcelain=v1 -z -b --untracked-files=all" status
