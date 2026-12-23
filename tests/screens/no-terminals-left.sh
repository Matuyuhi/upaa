#!/bin/bash
# While another program has every terminal that the Mac allows, Cmd-T says so on a sheet and upaa new-tab in its answer, and
# with one left, a launch says it of the second window that the system would bring back (#586). Fails if a tab opens or the
# reason is another, or if none opens again once that program has ended.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has window.swift and shoot.sh, from the steps Prepare the launches and Launch screenshots).
set -euo pipefail

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
holder=
trap 'for one in $holder $pid; do kill "$one" 2>/dev/null || true; done; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
stop() { echo "$1"; exit 1; }

mkdir -p "$work/upaa"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. "$(dirname "$0")/keys.sh"
tabs_are() { [ "$(upaa list | wc -l | tr -d ' ')" = "$1" ]; }
sheet_says() { events "get value of static texts of sheet 1 of window 1 of $process"; }
quit() {
  press 'keystroke "q" using command down'
  reached ended || stop 'upaa did not quit'
  wait "$pid" || true
  pid=
}
give_back() {
  kill "$holder"
  wait "$holder" || true
  holder=
}
# Takes every terminal but as many as $1.
take_all_but() {
  rm -f "$work/held"
  python3 -I "$work/take.py" "$work/held" "$1" &
  holder=$!
  reached test -e "$work/held" || stop 'the terminals were not all taken'
}
# macOS turns one away now and then with room left (#527), so not at the first.
cat > "$work/take.py" <<'PY'
import os, resource, signal, sys
resource.setrlimit(resource.RLIMIT_NOFILE, (2048, resource.getrlimit(resource.RLIMIT_NOFILE)[1]))
held, refused = [], 0
while refused < 10:
    try:
        held.append(os.open("/dev/ptmx", os.O_RDWR))
    except OSError:
        refused += 1
for terminal in held[:int(sys.argv[2])]:
    os.close(terminal)
open(sys.argv[1], "w").close()
signal.pause()
PY

defaults delete "$domain" 2>/dev/null || true
defaults write "$domain" NSQuitAlwaysKeepsWindows -bool false
# Without a window that macOS kept from an earlier step, whose size the picture would have (#594).
start -ApplePersistenceIgnoreState YES
pane="$(upaa list | cut -f 1)"
take_all_but 0
reason="This Mac has no terminals left: $(sysctl -n kern.tty.ptmx_max) can be open at once, and upaa has 1 of them."
if said="$(upaa new-tab --pane "$pane" 2>&1)"; then stop 'upaa new-tab opened a tab'; fi
[[ "$said" = "upaa: Could not open a new tab. $reason"* ]] || stop "upaa new-tab said: $said"
has_sheet && stop 'upaa new-tab showed a sheet'
press 'keystroke "t" using command down'
reached has_sheet || stop 'Cmd-T showed no sheet'
[[ "$(sheet_says)" = *"Could not open a new tab"* && "$(sheet_says)" = *"$reason"* ]] || stop "the sheet says: $(sheet_says)"
buttons="$(events "get name of buttons of sheet 1 of window 1 of $process")"
[ "$buttons" = OK ] || stop "the sheet's buttons: $buttons"
bash "$pictures/shoot.sh" "$pictures/no-terminals-left.png" 2 -x -o -l "$(swift "$pictures/window.swift" "$pid" wait)"
give_back
events 'key code 36'
press 'keystroke "t" using command down'
reached tabs_are 2 || stop 'no tab opened after the terminals were left'
quit

defaults write "$domain" NSQuitAlwaysKeepsWindows -bool true
start
press 'keystroke "n" using command down'
reached tabs_are 2 || stop 'no second window'
quit
take_all_but 1
start
reached has_sheet || stop 'the launch did not say why a window is not back'
[[ "$(sheet_says)" = *"Could not reopen a window"* && "$(sheet_says)" = *"$reason"* ]] || stop "the launch says: $(sheet_says)"
tabs_are 1 || stop 'the launch opened another number of windows'
give_back
events 'key code 36'
quit
# And a quit that keeps no window for the next step.
defaults write "$domain" NSQuitAlwaysKeepsWindows -bool false
start
quit
echo 'ok: upaa said that no terminals were left, and opened a tab once some were'
