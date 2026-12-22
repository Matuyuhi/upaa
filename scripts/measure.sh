#!/bin/sh
# TEMPORARY, for #377: removed before this pull request is reviewed. What each part of a title change costs.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/measure"; rm -rf "$out"; mkdir -p "$out/config"
CONFIG=release sh scripts/build-app.sh > "$out/build.log" 2>&1 || { grep -E "error|rror:" "$out/build.log" | head -40; exit 1; }
keys() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"; }
cat > "$out/t.pl" <<'PERL'
use strict; use Time::HiRes qw(sleep time);
my @spinner = map { chr } (0x2802, 0x2804, 0x2810, 0x2820, 0x2840, 0x2880);
binmode STDOUT, ':utf8'; $| = 1; my @v = split //, 'AFSDE'; my $i = 0;
for my $round (0 .. 11) {
  for my $v (map { $v[($_ * ($round % 4 + 1) + $round) % @v] } 0 .. $#v) {
    my $end = time + 1.5;
    print "\e]0;$v$spinner[0] Fixing the build\a";
    while (time < $end) {
      my $s = $spinner[$i++ % 6];
      print "\e]0;$v$s Fixing the build\a" if $v ne 'S';
      if ($v =~ /[SDE]/) { print "\e[H\e[38;5;208m$s Working\x{2026} (${i}s, $i tokens)\e[0m\e[K\n", map { "\e[2m  line $_ of the block\e[0m\e[K\n" } 2 .. 6 }
      sleep 0.1;
    }
  }
}
print "\e]0;-Fixing\a"; sleep 1;
PERL
for top in NO YES; do
  defaults delete com.matuyuhi.upaa 2>/dev/null || true
  defaults write com.matuyuhi.upaa tabs-on-top -bool $top
  XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' > /dev/null 2> "$out/$top.log" &
  pid=$!
  sleep 5
  for i in 1 2 3 4; do keys -e 'tell application "System Events" to keystroke "t" using command down'; sleep 1; done
  keys -e "tell application \"System Events\" to keystroke \"cd $PWD; perl $out/t.pl; clear\"" -e 'tell application "System Events" to key code 36'
  sleep 96
  kill $pid; wait $pid || true
  grep ABL "$out/$top.log" | sort | awk -v t=$top '{ v[$2] = v[$2] sprintf(" %.2f", $3); s[$2] += $3; n[$2]++ } END { for (k in s) printf "RESULT top=%s %s mean %.2f (%s )\n", t, k, s[k] / n[k], v[k] }' | sort
done
echo '{}' > "$out/results.json"
