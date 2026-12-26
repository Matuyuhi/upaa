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
# Only for one run on a pull request (#697, #698), taken out again: the same with text, Japanese and emoji.
[ -f build/emoji.txt ] || awk 'BEGIN { for (i = 0; i < 40000; i++) print i, "✅ 直しました ❌ 失敗 🟢 🔴 🟡 🔵 🚀 🎉 🐛 🔥 📦 📝 🧪 🔧 ⏳ 👍 👀 💡 🎯 🌙 ⭐ 🍎 🐟 🐙 🦀 🧵" }' > build/emoji.txt
[ -f build/japanese.txt ] || awk 'BEGIN { for (i = 0; i < 80000; i++) print i, "変換している日本語の文章を、端末にたくさん流したときの速さを測るための行です。カタカナとABCも少し混ぜる。" }' > build/japanese.txt
for text in emoji japanese; do
  bench="$("$bin" --bench-headless "$PWD/build/$text.txt")"
  record "headless_${text}_mb_per_s" "$(echo "$bench" | sed -n 's/^cat (no rendering): \([0-9.]*\) MB\/s.*/\1/p')"
  record "headless_${text}_frame_ms" "$(echo "$bench" | sed -n 's/^1 frame build: \([0-9.]*\) ms.*/\1/p')"
done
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

# With emoji on the screen, and output of them drawn as it comes (as above, only for one run).
type_line "clear; head -n 20 $PWD/build/emoji.txt"
sleep 3
record emoji_footprint_mib "$(footprint)"
[ -x "$out/colors" ] || swiftc -O "$here/EmojiColors.swift" -o "$out/colors"
screencapture -x -o -l "$("$out/window" "$pid")" "$out/emoji-$which.png" && "$out/colors" "$out/emoji-$which.png" > "$out/colors.txt" || : > "$out/colors.txt"
while read -r hue count; do record "emoji_${hue}_pixels" "$count"; done < "$out/colors.txt"
timed cat_emoji "cat $PWD/build/emoji.txt"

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
