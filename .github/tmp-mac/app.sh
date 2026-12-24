# TEMPORARY: how upaa shows what macOS's Japanese input composes, at an input drawn like Claude Code's and at Claude Code's (#626).
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/w"; mkdir -p "$W/bin" "$W/upaa" "$W/cc" "$W/repo"
swiftc -O -o "$W/bin/windows" "$T/windows.swift" 2>&1 | grep error
swiftc -O -o "$W/bin/input" tests/screens/input-source.swift
eval "$(sed -n '/^code()/p; /^romaji()/p' "$T/ime.sh")"
app="$1" as="$2"; echo "##### $as: $("$app/Contents/MacOS/upaa" --version)"
settings() { printf '%s\n' 'mascot = false' 'window-width = 50' "appearance = $1" > "$W/upaa/config"; }
settings light
japanese() { "$W/bin/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese; }
letters() { "$W/bin/input" com.apple.keylayout.US; }
cat > "$W/box" <<SH
clear
line="\$(printf '─%.0s' \$(seq "\$(tput cols)"))"
printf '%s\n' '● 保存の処理を直しました。' "\$line" '❯ ログイン画面で、保存したあとに一覧へ' "\$line" '  ? for shortcuts'
printf '\033[3;39H\033[?25l'
read -r text
printf '\033[?25h'
printf '%s' "\$text" > "$W/typed"
SH
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W"
. tests/screens/keys.sh
stop() { echo "$1"; exit 1; }
defaults delete com.matuyuhi.upaa 2>/dev/null
letters
start -ApplePersistenceIgnoreState YES
frame="$(events "get {position, size} of window 1 of $process")"; frame="${frame// /}"; frame="${frame%,*},640"; echo "frame $frame"
look() {
  sleep 1.2
  echo "=== $1"; "$W/bin/windows" | grep -vE "^(Window Server|Dock|Control Center|Notification|SystemUIServer|Finder|Spotlight)"
  screencapture -x -R "$frame" "$W/$1.png"; echo "PNG $as-$1 $(base64 -i "$W/$1.png" | tr -d '\n')"
}
type_line "sh $W/box"; sleep 1; japanese
romaji modoranaifuguaiwonaoshite; look typed
events 'key code 49'; look space
events 'key code 49'; look space2
events 'key code 123'; look left
events 'key code 124'; look right
events 'key code 49'; look candidates
settings dark; look dark; settings light
events 'key code 36'; events 'key code 36'; sleep 1; events 'key code 36'; sleep 1; echo "typed: $(cat "$W/typed")"
letters; type_line 'clear; seq 40'; sleep 1; japanese
romaji modoranaifuguaiwonaoshitekudasai; look bottom-typed
events 'key code 49'; look bottom-converted
for n in 1 2 3 4 5; do events 'key code 53'; done
letters; sleep 1; events 'key code 36'
command -v claude || npm install -g @anthropic-ai/claude-code 2>&1 | tail -2
claude --version
key=sk-ant-api03-mock-key-for-localhost-only-000000000000
W="$W" key="$key" python3 - <<'P'
import json, os
w, key = os.environ["W"], os.environ["key"]
work = os.path.realpath(w + "/repo")
json.dump({"hasCompletedOnboarding": True, "theme": "light", "customApiKeyResponses": {"approved": [key[-20:]], "rejected": []},
           "projects": {p: {"hasTrustDialogAccepted": True, "allowedTools": []} for p in (work, w + "/repo")}}, open(w + "/cc/.claude.json", "w"))
P
printf '%s\n' "export CLAUDE_CONFIG_DIR='$W/cc' ANTHROPIC_API_KEY=$key ANTHROPIC_BASE_URL=http://127.0.0.1:9 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1" "cd '$W/repo'" clear 'claude --permission-mode default' > "$W/cl"
type_line ". $W/cl"; sleep 10; japanese
look claude
romaji nihongowoutsu; look claude-typed
events 'key code 49'; look claude-converted
events 'key code 36'; look claude-done
letters
kill "$pid"
