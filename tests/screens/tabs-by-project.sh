#!/bin/bash
# Tabs in two repositories, a worktree of one and a folder outside (#489): they come together by repository, a click on a
# heading puts its tabs away and Cmd-1 to Cmd-9 pass over them, a heading dragged takes its tabs along, and with the tabs
# along the top there is a line between the repositories. Fails if the tabs are not in the order that says so.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures (which has window.swift and shoot.sh, from the steps Prepare the launches and Launch screenshots).
set -euo pipefail

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
# The same on every run, since the pictures show it.
work=/private/tmp/projects
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
stop() { echo "$1"; exit 1; }

rm -rf "$work"
mkdir -p "$work/config/upaa" "$work/plain"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
for name in app site; do
  git init -q -b main "$work/$name"
  git -C "$work/$name" -c user.name=ci -c user.email=ci@localhost commit -q --allow-empty -m first
done
git -C "$work/app" worktree add -q -b fix-login "$work/tree"
# A new tab opens right after this one, so the last opened comes first. Showing each of them once its shell has started
# takes off the dot for what that printed.
cat > "$work/open" <<SH
u="$app/Contents/Resources/bin/upaa"
cd "$work/app"
for name in tree site plain; do
  tab=\$("\$u" new-tab --in "$work/\$name")
  until [ -e "$work/\$name.started" ]; do sleep 0.1; done
  "\$u" focus --pane "\$tab"
done
clear
"\$u" focus
SH
# What Claude Code says when it wants a permission (OSC 7501), and then stays in the foreground.
cat > "$work/waiting" <<'SH'
clear
printf '\033]7501;state=blocked:kind=permission:app=claude-code:msg=UnVuIHppZyBidWlsZCB0ZXN0Pw==\a'
exec sleep 600
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude"
# The login shell here is bash, which runs this before each prompt.
export PROMPT_COMMAND=": > \"$work/\${PWD##*/}.started\""
. "$(dirname "$0")/keys.sh"

# The tabs' folders by name in order, with * after the one that has the keyboard.
tabs() { upaa list | awk -F '\t' '{ sub(".*/", "", $5); printf "%s%s%s", sep, $5, ($4 == "*" ? "*" : ""); sep = " " }'; }
tabs_are() { [ "$(tabs)" = "$1" ]; }
expect() { reached tabs_are "$1" || stop "$2: the tabs are $(tabs), not $1"; echo "ok: $2"; }
pane_in() { upaa list | awk -F '\t' -v folder="$work/$1" '$5 == folder { print $1 }'; }
heading() { swift tests/screens/heading.swift "$pid" "$@"; }
picture() { bash "$pictures/shoot.sh" "$pictures/$1.png" 1 -x -o -l "$id"; }

defaults delete "$domain" 2>/dev/null || true
# Without a window that macOS kept from an earlier step, whose size the pictures would have (#594).
start -ApplePersistenceIgnoreState YES
id="$(swift "$pictures/window.swift" "$pid" wait)"
type_line ". $work/open"
expect 'app* tree site plain' 'the worktree is with its repository, and the folder outside last'
upaa focus --pane "$(pane_in site)"
expect 'app tree site* plain' 'the tab in site is shown'
type_line "sh $work/waiting"
press 'keystroke "1" using command down'
expect 'app* tree site plain' 'Cmd-1 shows the first tab'
picture projects

heading site
press 'keystroke "3" using command down'
expect 'app tree site plain*' 'Cmd-3 passes over the tab put away'
press 'keystroke "1" using command down'
expect 'app* tree site plain' 'Cmd-1 shows the first tab again'
picture projects-folded

heading site app
expect 'site app* tree plain' 'site dragged to the first place takes its tab along'
press 'keystroke "b" using command down'
picture projects-top
press 'keystroke "1" using command down'
expect 'site* app tree plain' 'no tab is put away along the top'
kill "$pid"
wait "$pid" || true
pid=
