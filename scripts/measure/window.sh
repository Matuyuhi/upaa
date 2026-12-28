#!/bin/sh
# One turn of the measurements that need a window or only a moment: window.sh <old|new> <app> <out> <results>.
set -eu
which=$1 app=$2 out=$3 results=$4
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/app.sh"

# Over how many seconds CPU use is measured: a few rounds of what upaa does every 3 seconds.
cpu_s=12

# Without a window: how fast cat goes through a session, and one frame's build (as in test.sh).
bench="$("$bin" --bench-headless "$PWD/build/bench.txt")"
record headless_cat_mb_per_s "$(echo "$bench" | sed -n 's/^cat (no rendering): \([0-9.]*\) MB\/s.*/\1/p')"
record headless_frame_ms "$(echo "$bench" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p')"
# Only for one run on a pull request (#736), taken out again: the same with colors, styles and underlines on every line.
[ -f build/styled.txt ] || awk 'BEGIN { for (i = 0; i < 60000; i++) printf "%d \033[38;2;200;120;40mlet\033[0m name = \033[4:3;58;2;255;0;0mvalue\033[0m(\033[32mtext\033[0m) \033[1mbold\033[0m \033[2mfaint\033[0m \033[4mlink\033[0m \033[4:3;58;5;3munused\033[0m\n", i }' > build/styled.txt
bench="$("$bin" --bench-headless "$PWD/build/styled.txt")"
record headless_styled_mb_per_s "$(echo "$bench" | sed -n 's/^cat (no rendering): \([0-9.]*\) MB\/s.*/\1/p')"
record headless_styled_frame_ms "$(echo "$bench" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p')"
# The part of a launch before AppKit starts.
start=$(now)
"$bin" --version > /dev/null
record version_exit_s "$(calc 3 "$(now) - $start")"

# From starting the process to its window on screen.
start=$(now)
launch
wait_window
record launch_to_window_s "$(calc 3 "$(now) - $start")"
# The mascot greets for about 2 seconds, then idles.
sleep 8
record idle_cpu_percent "$(cpu_over "$cpu_s")"
record idle_footprint_mib "$(footprint)"

# Hidden (Cmd-H): nothing on screen needs drawing.
osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to false"
sleep 3
record hidden_cpu_percent "$(cpu_over "$cpu_s")"
osascript -e "tell application \"System Events\" to set visible of (first process whose unix id is $pid) to true"
sleep 2

# In a git repository, where the tab list's subtitle and the changes panel read git every 3 seconds.
type_line "cd $PWD; clear"
sleep 5
record idle_in_repo_cpu_percent "$(cpu_over "$cpu_s")"

# Output through the window, drawn as it comes.
timed cat_15mb "cat $PWD/build/bench.txt"
timed yes_2m_lines "sh -c 'yes | head -n 2000000'"

# As Claude Code draws while it works (claude.pl). Each runs for claude_s and is measured over claude_measure_s of it.
claude_s=11
claude_measure_s=6
claude_settle_s=3
# After each, for its last frame and the clear.
claude_gap_s=1
for what in title screen both; do
  type_line "perl $here/claude.pl $what $claude_s; clear"
  sleep "$claude_settle_s"
  record "claude_${what}_cpu_percent" "$(cpu_over "$claude_measure_s")"
  sleep "$(( claude_s - claude_settle_s - claude_measure_s + claude_gap_s ))"
done

# Four tabs, the last split in two: five shells.
command_key t; command_key t; command_key t; command_key d
sleep 8
record five_panes_idle_cpu_percent "$(cpu_over "$cpu_s")"
record five_panes_footprint_mib "$(footprint)"
quit
