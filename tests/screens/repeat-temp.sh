#!/bin/bash
# Only for a look at #717, to be taken out: the drag of tabs-by-project.sh again and again in one launch.
set -euo pipefail
. "$(dirname "$0")/keys.sh"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work=/private/tmp/projects
pid=
load=()
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; [ ${#load[@]} = 0 ] || kill "${load[@]}" 2>/dev/null || true; defaults delete "$domain" 2>/dev/null || true; rm -rf "$work"' EXIT
stop() { echo "$1"; exit 1; }
rm -rf "$work"
mkdir -p "$work/config/upaa" "$work/plain"
printf '%s\n' 'remote-control = true' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
for name in app site; do
  git init -q -b main "$work/$name"
  git -C "$work/$name" -c user.name=ci -c user.email=ci@localhost commit -q --allow-empty -m first
done
git -C "$work/app" worktree add -q -b fix-login "$work/tree"
cat > "$work/open" <<SH
u="$app/Contents/Resources/bin/upaa"
cd "$work/app"
for name in tree site plain; do
  seen=\$(wc -l < "\$shells/prompts")
  tab=\$("\$u" new-tab --in "$work/\$name")
  until [ "\$(wc -l < "\$shells/prompts")" -gt "\$seen" ]; do sleep 0.1; done
  "\$u" focus --pane "\$tab"
done
clear
"\$u" focus
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude"
swiftc -O tests/screens/heading-temp.swift -o "$work/heading"
tabs() { upaa list | awk -F '\t' '{ sub(".*/", "", $5); printf "%s%s%s", sep, $5, ($4 == "*" ? "*" : ""); sep = " " }'; }
tabs_are() { [ "$(tabs)" = "$1" ]; }
soon() { for _ in $(seq 25); do tabs_are "$1" && return; sleep 0.05; done; return 1; }
log="$work/app.log"
defaults delete "$domain" 2>/dev/null || true
start -ApplePersistenceIgnoreState YES 2> "$log"
type_line ". $work/open"
first='app* tree site plain' second='site app* tree plain'
reached tabs_are "$first" || stop "the tabs are $(tabs)"
"$work/heading" "$pid" site
sleep 1
# $1 is what this is, $2 how many times, $3 for how many moves upaa stands still.
again() {
  local up=0 down=0 lost=0 lines=0 i
  : > "$work/lifts"
  for i in $(seq "$2"); do
    lines=$(wc -l < "$log")
    HELD=$3 "$work/heading" "$pid" site app
    if soon "$second"; then
      up=$((up + 1))
      tail -n +$((lines + 1)) "$log" | grep '#717 lift' | sed 's/.*#717 lift/ok/' >> "$work/lifts" || true
      "$work/heading" "$pid" site Other
      soon "$first" || { down=$((down + 1)); "$work/heading" "$pid" site Other; soon "$first" || stop "stuck: $(tabs)"; }
    else
      lost=$((lost + 1))
      echo "$1 $i lost: $(tabs)"
      tail -n +$((lines + 1)) "$log" | grep '#717' | sed 's/.*#717/    /' || true
    fi
  done
  echo "== $1: $2 times, $up went, $lost did not; back again $down did not. How far the pointer was at the lift, the farthest ones:"
  sort -k2 -n -r "$work/lifts" | head -5 || true
}
date
again 'as in the test' 150 0
date
for _ in $(seq $((2 * $(sysctl -n hw.ncpu)))); do yes > /dev/null & load+=($!); done
again 'on a busy Mac' 120 0
kill "${load[@]}"; wait "${load[@]}" 2>/dev/null || true; load=()
date
for held in 2 5 8 12 20; do again "standing still for $held moves" 6 "$held"; done
date
