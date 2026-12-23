#!/bin/bash
# A folder opened with upaa as Finder's Open With and the Dock icon open it (open -a) goes to the running upaa, as a
# new tab in that folder (#252), photographed. Fails if a second upaa starts for it or the window goes.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for its
# pictures and what else it writes, which has the config files of prepare.sh.
set -e
export UPAA_NO_UPDATE_CHECK=1
. "$(dirname "$0")/keys.sh"

dir="$1"
defaults delete com.matuyuhi.upaa 2>/dev/null || true
follow_shells
XDG_CONFIG_HOME="$PWD/$dir/default" build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' &
pid=$!
swift tests/screens/window.swift "$pid" wait > /dev/null
reached prompted 1
open -a "$PWD/build/upaa.app" /usr/share
reached prompted 2 || { echo "open -a opened no tab in the running upaa"; pkill -x upaa; exit 1; }
pgrep -x upaa
[ "$(pgrep -x upaa | wc -l)" -eq 1 ] || { echo "open -a started another upaa"; pkill -x upaa; exit 1; }
id="$(swift tests/screens/window.swift "$pid")"
[ -n "$id" ] || { echo "upaa has no window after open -a"; kill "$pid"; exit 1; }
# The tab list reads the new tab's folder every 3 seconds (TabbedWindow.readInterval).
bash tests/screens/shoot.sh "$dir/open-folder.png" 3 -x -o -l "$id"
kill "$pid"
wait "$pid" || true
