#!/bin/bash
# What the scripts here that launch upaa need, in either job.
# Run by both Mac jobs of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, and the name of the job.
set -e
. "$(dirname "$0")/keys.sh"

# The shell prompt shows the host name, which differs on every runner; one name keeps it out of the comparison.
sudo scutil --set HostName upaa-ci
dir="$1"
mkdir -p "$dir/default/upaa" "$dir/config/upaa" "$dir/plain/upaa" "$dir/clear/upaa" "$dir/panels/upaa" "$dir/remote/upaa" "$dir/quiet/upaa" "$dir/alone/upaa" "$dir/ended/upaa" "$dir/zsh"
# Which runner image and screen took the pictures. Pictures from another differ all over (the window's size, the
# edges of the text), so screenshots-comment compares these only with main's from the same.
echo "${ImageOS:-} ${ImageVersion:-}, screen $(osascript -e 'tell application "Finder" to get bounds of window of desktop' || true)" | tee "$dir/runner-$2.txt"
# zsh's own startup file for the launches that start zsh: without one, zsh asks to make it. This one runs what bash runs
# before each prompt by itself (follow_shells in keys.sh).
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$dir/zsh/.zshrc"
printf '%s\n' 'font-family = Menlo' 'font-family = Apple Color Emoji' 'font-size = 16' 'foreground = #cdd6f4' 'background = #1e1e2e' 'window-width = 100' \
  'cursor-style = bar' 'window-height = 2' > "$dir/config/upaa/config"
# The background's two sliders in Settings: no gradient, and a window the desktop shows through. plain is also in
# dark mode by its file while the runner is in light mode, for the appearance setting.
printf '%s\n' 'background-gradient = 0' 'appearance = dark' > "$dir/plain/upaa/config"
echo 'background-opacity = 0.6' > "$dir/clear/upaa/config"
# The changes, the usage and Claude Code turned off: the links' button alone in place of the two-button switch,
# no row of tools under the tab list and no New Claude Tab button over it.
printf '%s\n' 'changes-panel = false' 'usage-panel = false' 'claude = false' > "$dir/panels/upaa/config"
# For the colors shots and the upaa command's step: the command on, and no macOS notification, as for the notice shots.
printf '%s\n' 'remote-control = true' 'notifications = false' > "$dir/remote/upaa/config"
# For the notice shots: no macOS notification, which would ask the runner for permission if upaa were not in front.
echo 'notifications = false' > "$dir/quiet/upaa/config"
printf '%s\n' 'notifications = false' 'mascot = false' > "$dir/alone/upaa/config"
printf '%s\n' 'remote-control = true' 'notifications = false' 'notify-on-command-finish = unfocused' > "$dir/ended/upaa/config"
