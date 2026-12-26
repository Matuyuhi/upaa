#!/bin/sh
# Temporary (#…): many tabs, and what opening things costs: many.sh <which> <app> <out> <results> [profile]
set -eu
which=$1 app=$2 out=$3 results=$4 profile=${5:-}
here="$(cd "$(dirname "$0")/.." && pwd)"
. "$here/app.sh"
prof() { [ -z "$profile" ] || { sample "$pid" 5 1 -mayDie -file "$out/sample-$1.txt" > /dev/null 2>&1; } }
repo="$out/repo"
launch
wait_window
sleep 6
type_line "cd $repo; clear"
sleep 5
record one_tab_footprint_mib "$(footprint)"
if [ -n "$profile" ]; then vmmap --summary "$pid" > "$out/vmmap.txt" 2>/dev/null || true; heap -sortBySize "$pid" 2>/dev/null | head -40 > "$out/heap.txt" || true; fi
# What each opening costs the app: CPU milliseconds for each of 10 times.
times=10
opening() {
  name=$1; shift
  before=$(cpu)
  # Its first seconds, for where the time goes.
  if [ -n "$profile" ]; then sample "$pid" 8 1 -mayDie -file "$out/sample-$name.txt" > /dev/null 2>&1 & fi
  i=0; while [ $i -lt $times ]; do "$@"; sleep 0.8; i=$((i + 1)); done
  record "${name}_cpu_ms" "$(calc 1 "($(cpu) - $before) * 1000 / $times")"
}
opening tab_list_toggle keys -e 'tell application "System Events" to keystroke "b" using command down'
opening changes_toggle keys -e 'tell application "System Events" to keystroke "j" using command down'
opening links_toggle keys -e 'tell application "System Events" to keystroke "j" using {command down, shift down}'
settings() { keys -e 'tell application "System Events" to keystroke "," using command down' -e 'delay 0.7' -e 'tell application "System Events" to keystroke "w" using command down'; }
opening settings settings
closed() { keys -e 'tell application "System Events" to key code 17 using {command down, option down, shift down}' -e 'delay 0.7' -e 'tell application "System Events" to key code 53'; }
# Something for the list of closed tabs to show.
command_key t; command_key t; command_key w; command_key w
[ "$which" = old ] || opening closed_tabs closed
opening new_tab keys -e 'tell application "System Events" to keystroke "t" using command down'
sleep 8
record tabs11_footprint_mib "$(footprint)"
record tabs11_idle_cpu_percent "$(cpu_over 15)"
prof idle
type_line "perl $here/claude.pl title 16; clear"
sleep 3
record tabs11_title_cpu_percent "$(cpu_over 6)"
prof title
sleep 4
type_line "perl $here/claude.pl both 22; clear"
sleep 3
record tabs11_both_cpu_percent "$(cpu_over 6)"
prof both
# The same from a tab that does not show.
command_key 1
sleep 1
record tabs11_hidden_cpu_percent "$(cpu_over 5)"
sleep 6
# New characters on each line: every one drawn into the atlas for the first time.
cat > "$out/kanji.pl" <<'P'
binmode STDOUT, ':utf8';
$| = 1;
for my $line (0..499) {
  print chr(0x4e00 + $line * 6 + $_) for 0..5;
  print "\n";
  select undef, undef, undef, 0.016;
}
P
timed kanji "perl $out/kanji.pl"
quit
