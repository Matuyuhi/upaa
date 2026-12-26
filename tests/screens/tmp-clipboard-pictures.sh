#!/bin/bash
# Temporary: pictures of the question for #690, in Japanese, light and dark, printed for a look at them.
set -euo pipefail
. "$(dirname "$0")/keys.sh"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
stop() { echo "$1"; exit 1; }
mkdir -p "$work/upaa"
printf '%s\n' "printf '\\033]52;c;?\\007'" 'sleep 1' > "$work/nvim"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
folder="$HOME/site"
mkdir -p "$folder"
names=('top banner.png' 'release plan.md' 'estimate.pdf')
for name in "${names[@]}"; do touch "$folder/$name"; done
finder() { process='process "Finder"' press "$@"; }
copied() { finder 'keystroke "a" using command down' 'delay 0.3' 'keystroke "c" using command down'; sleep 0.3; [[ "$(pbpaste | tr '\r' '\n')" = *estimate.pdf*$'\n'*$'\n'* ]]; }
files() {
  : | pbcopy
  open -R "$folder/${names[0]}" "$folder/${names[1]}" "$folder/${names[2]}"
  reached copied || pbpaste | cat -v
  finder 'keystroke "w" using command down'
}
show() { sips -Z "$2" "$1" > /dev/null; echo "BEGIN $(basename "$1" .png)"; base64 -i "$1" | fold -w 1000; echo "END $(basename "$1" .png)"; }
long() {
  printf '%s' '{"name":"site","env":"production","api":"https://api.example.com/v2","region":"ap-northeast-1","cache":{"ttl":3600,"size":512},"features":["search","export","billing"],"db":{"host":"db.example.com","port":5432,"user":"site","password":"********"},"mail":{"host":"smtp.example.com","port":587,"from":"info@example.com"},"log":{"level":"info","keep":30},"jobs":{"nightly":"0 3 * * *","weekly":"0 4 * * 1"},"owners":["web","infra"],"regions":["tokyo","osaka"],"flags":{"beta":false,"trace":true}}' | pbcopy
}
no_sheet() { ! has_sheet; }
for style in light dark; do
  printf '%s\n' 'mascot = false' 'notifications = false' "appearance = $style" > "$work/upaa/config"
  defaults delete "$domain" 2>/dev/null || true
  follow_shells
  "$app/Contents/MacOS/upaa" -AppleLanguages '(ja)' -ApplePersistenceIgnoreState YES &
  pid=$!
  process="(first process whose unix id is $pid)"
  reached has_window || stop 'upaa showed no window'
  reached prompted 1 || stop 'the shell showed no prompt'
  for what in files; do
    "$what"
    type_line "sh $work/nvim"
    osascript -e 'clipboard info'
    if ! reached has_sheet; then
      echo "no question: $style $what"
      screencapture -x "$work/none-$style-$what.png"
      show "$work/none-$style-$what.png" 1000
      continue
    fi
    frame="$(events "get {position, size} of sheet 1 of window 1 of $process")"
    sleep 1
    screencapture -x -R "${frame// /}" "$work/$style-$what.png"
    events "get value of static texts of sheet 1 of window 1 of $process"
    reached no_sheet || true
    show "$work/$style-$what.png" 1200
  done
  kill "$pid"; wait "$pid" || true
done
