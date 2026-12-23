#!/bin/bash
# The button on a line of the changes puts that line into the input of the tab's Claude Code, and the keyboard with it
# (#491), also from the shell beside it, and does nothing while Claude Code waits for an answer. Claude Code is a stand-in
# that keeps what is typed into it. Also takes the picture of the button.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has window.swift and shoot.sh, from the steps Prepare the launches and Launch screenshots).
set -euo pipefail

pictures="$PWD/$1"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
work="$(cd "$(mktemp -d)" && pwd -P)"
# At the same place on every run, since the header shows it.
repo="$pictures/ask"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work" "$repo"' EXIT
. "$here/keys.sh"

mkdir -p "$work/config/upaa" "$work/bin" "$work/claude/sessions"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
git init -q -b main "$repo"
printf '%s\n' 'func heading() {' '    let inset = 10' '    row.pin(to: self)' '}' > "$repo/Sample.swift"
# A fixed date keeps the commit's hash and age the same on every run.
export GIT_AUTHOR_DATE=2020-01-01T00:00:00Z GIT_COMMITTER_DATE=2020-01-01T00:00:00Z
git -C "$repo" add . && git -C "$repo" -c user.name=ci -c user.email=ci@localhost commit -qm base
printf '%s\n' 'func heading() {' '    let inset = 12' '    let gap = 4' '    row.pin(to: self)' '}' > "$repo/Sample.swift"
# The stand-in asks for pastes to be marked, reads the keys as they come and shows them, as Claude Code does.
cat > "$work/bin/claude" <<SH
#!/bin/sh
clear
echo "$work/claude/sessions/\$\$.json" > "$work/status"
echo '{"status":"idle","cwd":"$repo"}' > "$work/claude/sessions/\$\$.json"
printf '\\033[?2004h> '
stty -icanon -echo
exec tee "$work/typed"
SH
chmod +x "$work/bin/claude"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" PATH="$work/bin:$PATH"

# The middle of the first element of the window with the role ($1) whose value or description ($2) is $3, as "x y".
place() {
  osascript -e "tell application \"System Events\" to tell $process" \
    -e 'repeat with candidate in (get entire contents of window 1)' \
    -e "if role of candidate is \"$1\" and $2 of candidate is \"$3\" then" \
    -e 'set {x, y} to position of candidate' -e 'set {w, h} to size of candidate' \
    -e 'return ((x + w div 2) as text) & " " & ((y + h div 2) as text)' \
    -e 'end if' -e 'end repeat' -e 'error "none"' -e 'end tell' 2>/dev/null
}
line() { at="$(place AXStaticText value 'let gap = 4')"; }
button() { at="$(place AXButton description 'Ask Claude About This Line')"; }
# $at is the place found last.
pointer() { swift "$here/pointer.swift" $at "$@"; }
typed() { [ "$(cat "$work/typed" 2>/dev/null)" = "$1" ]; }
stop() { echo "wrong: $1"; screencapture -x "$pictures/ask-failed.png"; exit 1; }

defaults delete "$domain" 2>/dev/null || true
"$PWD/build/upaa.app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
type_line "cd $repo && claude"
reached test -e "$work/typed" || stop 'the stand-in did not start'
press 'keystroke "j" using command down'
reached line || stop 'the changes do not show the line'
pointer
reached button || stop 'no button on the line under the pointer'
bash "$pictures/shoot.sh" "$pictures/ask.png" 1 -x -o -l "$(swift "$pictures/window.swift" "$pid")"

# TEMPORARY: the pictures in the log.
show() {
  screencapture -x -o -l "$(swift "$pictures/window.swift" "$pid")" "$work/$1.png"
  w=$(sips -g pixelWidth "$work/$1.png" | awk '/pixelWidth/{print $2}'); h=$(sips -g pixelHeight "$work/$1.png" | awk '/pixelHeight/{print $2}')
  python3 - "$work/$1.png" "$w" "$h" <<'PY'
import subprocess,sys
f,w,h=sys.argv[1],int(sys.argv[2]),int(sys.argv[3])
scale=2 if w>1500 else 1
cw,ch=380*scale,min(h,420*scale)
subprocess.run(["sips","-c",str(ch),str(cw),"--cropOffset","0",str(w-cw),f],stdout=subprocess.DEVNULL)
PY
  echo "PICTURE $1 $w $h"; base64 -b 4000 -i "$work/$1.png"; echo "END $1"
}
show light
sum() { at="$(place AXStaticText value 'let inset = 10')"; }
sum; pointer; sleep 1; show removed
line; pointer
file="$(cat "$work/status")"; before="$(cat "$file")"
echo '{"status":"waiting","cwd":"'"$repo"'"}' > "$file"; sleep 5; show waiting
echo "$before" > "$file"
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'; sleep 5; show dark
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'; sleep 1

# From the shell beside it, which has the keyboard then.
press 'keystroke "d" using command down'
reached line || stop 'the changes do not show the line beside a shell'
pointer
reached button || stop 'no button beside a shell'
pointer click
mention=$'\e[200~ @Sample.swift#L3 \e[201~'
reached typed "$mention" || stop "Claude Code got: $(cat -v "$work/typed")"
events 'keystroke "why"'
reached typed "${mention}why" || stop "the keyboard is not in Claude Code: $(cat -v "$work/typed")"

echo '{"status":"waiting","cwd":"'"$repo"'"}' > "$(cat "$work/status")"
reached button || stop 'no button while Claude Code waits'
pointer click
events 'keystroke "1"'
reached typed "${mention}why1" || stop "Claude Code got while it waited: $(cat -v "$work/typed")"
[ "$(events "frontmost of $process")" = true ] || stop 'another app came to the front'
echo 'ok: the line went into Claude Code'

# TEMPORARY: other ways to draw the shadow.
for TMP_SHADOW in 2 3; do
  export TMP_SHADOW
  kill "$pid"; wait "$pid" || true; rm -f "$work/typed"
  "$PWD/build/upaa.app/Contents/MacOS/upaa" -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window; type_line "cd $repo && claude"; reached test -e "$work/typed"
  press 'keystroke "j" using command down'; reached line; pointer; reached button; sleep 1; show "v$TMP_SHADOW"
done
