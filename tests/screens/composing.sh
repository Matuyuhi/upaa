#!/bin/bash
# Japanese composed with macOS's own input method at an input drawn like Claude Code's, which hides the cursor (#626).
# Fails if the candidates do not show over the window, or if the text does not reach the program. Takes the picture of a
# text that goes on in the next row while its first clause is converted.
# Run by the screens job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail

pictures="$PWD/$1"
app="$PWD/build/upaa.app"
domain=com.matuyuhi.upaa
work="$(mktemp -d)"
pid=
clean() {
  [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  "$work/input" com.apple.keylayout.US || true
  defaults delete "$domain" 2>/dev/null || true
  rm -rf "$work"
}
trap clean EXIT
stop() { echo "$1"; exit 1; }

mkdir "$work/upaa"
printf '%s\n' 'mascot = false' 'window-width = 50' > "$work/upaa/config"
# The cursor goes after the third row's text.
cat > "$work/claude" <<SH
clear
line="\$(printf '─%.0s' \$(seq "\$(tput cols)"))"
printf '%s\n' '● 保存の処理を直しました。' "\$line" '❯ ログイン画面で、保存したあとに一覧へ' "\$line" '  ? for shortcuts'
printf '\033[3;39H\033[?25l'
touch "$work/drawn"
read -r text
printf '%s' "\$text" > "$work/entered"
SH
swiftc -o "$work/input" tests/screens/input-source.swift
swiftc -o "$work/frames" tests/screens/window-frames.swift
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work"
. "$(dirname "$0")/keys.sh"
# The input method's own windows, which are over upaa's: the candidates, and the dictionary beside them.
candidates() { "$work/frames" "$pid" above; }
over_window() {
  { "$work/frames" "$pid"; candidates; } | awk '
    NR == 1 { left = $1; top = $2; right = left + $3; bottom = top + $4 }
    NR == 2 { over = $1 > left && $1 < right && $2 > top && $2 < bottom }
    END { exit !over }'
}
no_candidates() { [ -z "$(candidates)" ]; }
in_japanese() { [[ "$("$work/input")" = *Kotoeri* ]]; }
entered() { events 'key code 36' && [ -s "$work/entered" ]; }

defaults delete "$domain" 2>/dev/null || true
# Puts Japanese input among the ones to choose from.
"$work/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
"$work/input" com.apple.keylayout.US
# Without a window that macOS kept from an earlier step, whose size the picture would have (#594).
start -ApplePersistenceIgnoreState YES
type_line "sh $work/claude"
reached test -e "$work/drawn" || stop 'the stand-in did not start'
# The key a Japanese keyboard has for it. Chosen from outside, macOS can say that it is on without the pane having it.
press 'key code 104'
reached in_japanese || stop 'Japanese input did not come on'
# "modoranaifuguaiwonaoshite" and Space twice, for the list of candidates.
keys=()
for key in 46 31 2 31 15 0 45 0 34 3 32 5 32 0 34 13 31 45 0 31 1 4 34 17 14 49 49; do keys+=("key code $key"); done
press "${keys[@]}"
reached over_window || stop "the candidates are not over the window: $("$work/frames" "$pid"), $(candidates)"
# Back to the first clause, which closes the list.
events 'key code 123'
reached no_candidates || stop 'the list of candidates stayed'
bash tests/screens/shoot.sh "$pictures/composing.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"
reached entered || stop 'the text did not reach the program'
echo "ok: composed $(cat "$work/entered")"
