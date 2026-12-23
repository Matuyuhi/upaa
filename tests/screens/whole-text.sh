#!/bin/bash
# The header's path, too long for the window, shows whole over the header while the pointer is on it, and goes once the
# pointer has left (#444). So does a tab's name that has just become too long, which AppKit does not see by itself. Also
# takes the picture of the path.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has bounds.swift, from the step Launch screenshots).
set -euo pipefail

pictures="$PWD/$1"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
# The same on every run, since the picture shows it.
work=/private/tmp/whole-text
folder="$work/client-portal/packages/apps/web/login"
name="Fix the login of the client portal on the web and in the app, and then its tests"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
. "$here/keys.sh"
stop() { echo "wrong: $1"; screencapture -x "$pictures/whole-text-failed.png"; exit 1; }

mkdir -p "$work/config/upaa" "$folder"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config"
# Compiled first, so that its time does not count as the pointer's on the path.
swiftc -o "$work/whole-text" "$here/whole-text.swift"
whole() { "$work/whole-text" "$pid" "$@"; }

defaults delete "$domain" 2>/dev/null || true
"$PWD/build/upaa.app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
# Typing hides the pointer, and moving it from here does not show it again as moving the mouse does; the app coming to the
# front does. While it is hidden, nothing shows under it.
show_pointer() { events "set frontmost of $process to true"; }
type_line "cd $folder && clear"
show_pointer
whole "$folder" || stop 'the path'
screencapture -x -R "$(swift "$pictures/bounds.swift" "$pid")" "$pictures/whole-path.png"
whole "$folder" leave || stop 'the path, once the pointer has left'
type_line "clear && printf '\\\\033]2;$name\\\\a' && sleep 60"
show_pointer
whole "$name" || stop 'the name'
echo 'ok: the path and the name show whole under the pointer'
