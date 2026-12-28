#!/bin/bash
# Typing hides the pointer over the pane (#316), and hides it again where it was once a click or moving has shown it (#752).
# When upaa asks macOS to hide it is in HiddenPointerTests.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

here="$PWD/$(dirname "$0")"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT

mkdir -p "$work/upaa"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/upaa/config"
defaults delete "$domain" 2>/dev/null || true
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"

stop() { echo "wrong: $1"; exit 1; }
placed() {
  events "set position of window 1 of $process to {40, 40}" > /dev/null &&
    events "set size of window 1 of $process to {560, 400}" > /dev/null
}
# In the pane, below the lines it has. Pictures of the place with the pointer and without it are the same while it is hidden.
at='440 300' beside='430 300' around='420,280,40,40'
picture() { screencapture -x "$@" -R "$around" "$work/one.png" && sips -s format bmp "$work/one.png" --out "$work/$name.bmp" > /dev/null; }
hidden() { name=with picture -C && name=without picture && cmp -s "$work/with.bmp" "$work/without.bmp"; }
shown() { ! hidden; }

start -ApplePersistenceIgnoreState YES
reached placed || stop 'the window did not move'
swift "$here/pointer.swift" $at
reached shown || stop 'the pointer moved into the pane does not show'
press 'keystroke "a"'
reached hidden || stop 'typing did not hide the pointer'
swift "$here/pointer.swift" $beside && swift "$here/pointer.swift" $at
reached shown || stop 'the pointer moved and back does not show'
press 'keystroke "a"'
reached hidden || stop 'typing after the pointer moved and back did not hide it'
swift "$here/pointer.swift" $at click
reached shown || stop 'a click did not show the pointer'
press 'keystroke "a"'
reached hidden || stop 'typing after a click did not hide the pointer'
echo 'ok: typing hid the pointer, also after it moved and back, and after a click'
