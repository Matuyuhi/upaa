#!/bin/bash
# One time only (#741): what Neovim sends for the color of an underline in upaa, and what upaa draws.
set -uo pipefail
. tests/screens/keys.sh
stop() { echo "stopped: $1"; exit 1; }
app="$PWD/build/upaa.app"
dir="$PWD/build/nvim"
here="$PWD/.github/tmp-nvim"
mkdir -p "$dir/config/upaa" "$dir/home"
export XDG_DATA_HOME="$dir/home" XDG_STATE_HOME="$dir/home" XDG_CACHE_HOME="$dir/home" UPAA_NO_UPDATE_CHECK=1
nvim --version | head -n 2
echo "terminfo of xterm-256color: $(infocmp -x xterm-256color | grep -oE '(Su|Smulx|Setulc)[^,]*' | tr '\n' ' ')(end)"
nvim --headless -u "$here/init.lua" +q "$here/text.txt" 2>&1 | head -n 5
printf '\n'
seen() {
  echo "== $1: what Neovim found"; cat "$dir/$1.txt" 2>&1
  echo "== $1: asked and answered"; LC_ALL=C cat -v "$dir/$1.log" | grep -oE '\^\[P[^\\]{0,60}\\' | sort | uniq -c | head -n 20
  echo "== $1: SGR with an underline"; LC_ALL=C cat -v "$dir/$1.log" | grep -oE '\^\[\[[0-9:;]*m' | grep -E '58|59|4:|\[4m|;4m|;4;' | sort | uniq -c | head -n 30
  echo "== $1: drawn"; swift "$here/colors.swift" "$dir/$1.png" "$2" "$3"
}
# In a pane without a window: as Neovim starts, and once it draws all of it again (Ctrl-L). The zero bytes, which the
# terminal ignores, keep the picture from being taken before Neovim's first output.
for state in start redraw; do
  cat > "$dir/run.sh" <<S
(for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do printf '\\0'; sleep 0.1; done) &
export LOOK_REPORT='$dir/$state.txt'
exec script -q -k -t 0 '$dir/$state.log' nvim -u '$here/init.lua' -i NONE -n '$here/text.txt'
S
  input=()
  [ "$state" = start ] || input=(--input $'\f')
  "$app/Contents/MacOS/upaa" --snapshot "$dir/$state.png" --command "sh '$dir/run.sh'" ${input[@]+"${input[@]}"}
  seen "$state" 32 4
done
# In the app as people have it, with its window, typed into the shell.
printf '%s\n' 'mascot = false' 'notifications = false' 'window-height = 14' > "$dir/config/upaa/config"
export XDG_CONFIG_HOME="$dir/config"
defaults delete com.matuyuhi.upaa 2> /dev/null || true
cat > /tmp/look.sh <<S
export LOOK_REPORT='$dir/app.txt'
exec script -q -k -t 0 '$dir/app.log' nvim -u '$here/init.lua' -i NONE -n '$here/text.txt'
S
start
type_line 'clear; sh /tmp/look.sh'
reached test -s "$dir/app.txt" || echo 'Neovim did not come to its end'
sleep 1
screencapture -x -o -l "$(swift tests/screens/window.swift "$pid")" "$dir/app.png"
seen app 20 0
kill "$pid"
defaults delete com.matuyuhi.upaa 2> /dev/null || true
exit 0
