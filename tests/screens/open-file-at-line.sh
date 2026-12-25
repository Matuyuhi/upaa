#!/bin/bash
# Cmd-click on a path with a line that Claude Code printed opens the file at that line in the editor chosen in the config
# (#682), from the folder Claude Code works in, which is not the shell's. Claude Code and the editor are stand-ins; the
# editor keeps the address it is told to open. Also takes the picture of the path under the pointer.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
work="$(cd "$(mktemp -d)" && pwd -P)"
# At the same place on every run, since the header shows it.
repo="$pictures/file-line"
# Not in the temporary folder, whose apps macOS does not find by their identifier.
editor="$pictures/Editor.app"
file=Sources/Sample/SampleViewController.swift
pid=
trap 'events "key up command" || true; [ -z "$pid" ] || kill "$pid" 2>/dev/null || true; "$lsregister" -u "$editor" || true
  defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$repo" "$editor"' EXIT

mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions" "$repo/$(dirname "$file")"
# A repository of its own, or the header shows the branch of the checkout.
git init -q -b main "$repo"
echo 'let inset = 10' > "$repo/$file"
printf '%s\n' 'mascot = false' 'notifications = false' 'editor = dev.zed.Zed' > "$work/config/upaa/config"
# The path is in every row, so that the pointer need not find it.
cat > "$work/bin/claude" <<SH
#!/bin/sh
echo '{"status":"idle","cwd":"$repo"}' > "$work/claude/sessions/\$\$.json"
for _ in \$(seq 60); do echo "$file:12:9: error: cannot find gap"; done
touch "$work/printed"
exec cat
SH
chmod +x "$work/bin/claude"
# Zed's identifier and the scheme of its addresses, as upaa opens a file at a line there.
osacompile -o "$editor" -e 'on open location address' \
  -e "do shell script \"echo \" & quoted form of address & \" >> '$work/opened'\"" -e 'end open location'
plutil -replace CFBundleIdentifier -string dev.zed.Zed "$editor/Contents/Info.plist"
plutil -replace LSUIElement -bool true "$editor/Contents/Info.plist"
plutil -replace CFBundleURLTypes -json '[{"CFBundleURLName": "Zed", "CFBundleURLSchemes": ["zed"]}]' "$editor/Contents/Info.plist"
codesign --force --sign - "$editor"
"$lsregister" -f "$editor"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" PATH="$work/bin:$PATH"

stop() { echo "wrong: $1"; screencapture -x "$pictures/file-line-failed.png"; exit 1; }
# The pointer goes to the middle of the window's height, and there a bit into the pane, which the tab list
# (Chrome.tabPanelWidth) is beside.
into_pane=360
pointer() {
  local x y w h
  IFS=, read -r x y w h <<< "$(swift "$here/bounds.swift" "$pid")"
  swift "$here/pointer.swift" $((x + into_pane)) $((y + h / 2)) "$@"
}
# upaa reads which Claude Code runs every few seconds, and until then the path is in no folder it knows.
clicked() { pointer click; [ -s "$work/opened" ]; }

defaults delete "$domain" 2>/dev/null || true
app="$PWD/build/upaa.app"
start -ApplePersistenceIgnoreState YES
type_line claude
reached test -e "$work/printed" || stop 'the stand-in did not start'
reached in_front || stop 'upaa is not in front'
events 'key down command'
reached clicked || stop 'the editor was told to open nothing'
[ "$(sort -u "$work/opened")" = "zed://file$repo/$file:12" ] || stop "the editor was told to open: $(cat "$work/opened")"

# Opening the editor took the keyboard from upaa's window.
events 'key up command'
events "set frontmost of $process to true"
reached in_front || stop 'upaa did not come back to the front'
events 'key down command'
pointer
bash tests/screens/shoot.sh "$pictures/file-line.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"
echo 'ok: the file opened at its line'
