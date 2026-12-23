# TEMPORARY, taken out before the review: Shift-Cmd-A and the list of waiting tabs in the built app.
set -u
T="$PWD/.github/tmp-mac"; out="$PWD/build/screenshots"; W="$RUNNER_TEMP/w"; mkdir -p "$W/config/upaa" "$W/cc" "$W/repo"
swiftc -O -o "$W/ax" "$T/ax.swift" 2>&1 | grep error
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config"
printf '%s\n' 'notifications = false' 'mascot-chime = false' > "$W/config/upaa/config"
ev() { osascript -e "tell application \"System Events\" to $1" || echo "could not: $1"; }
type_() { ev "keystroke \"$1\""; ev 'key code 36'; }
key() { ev 'keystroke "a" using {command down, shift down}'; sleep 1; }
title() { osascript -e "tell application \"System Events\" to get name of window 1 of (first process whose unix id is $pid)"; }
is() { got="$(title)"; [ "$got" = "$2" ] && echo "ok: $1 ($got)" || echo "WRONG: $1 (got '$got', expected '$2')"; }
terminal() { pgrep -x Terminal > /dev/null && echo "Terminal runs: $1" || echo "Terminal does not run: $1"; pkill -x Terminal; true; }
say() { printf "printf '\\\\033]7501;state=%s:app=claude-code%s\\\\a'\n" "$1" "${2:-}"; }
ask() { { echo "printf '\\033]0;$2\\a'"; say blocked ":kind=$3:msg=$(printf '%s' "$4" | base64)"; echo 'exec sleep 600'; } > "$W/$1.sh"; }
ask a 'API のレビュー' permission 'zig build test を実行してよいですか？'
ask b '説明文を書く' answer '英語の README も直しますか？ それとも日本語だけ直して、英語はあとでまとめて別の PR にしますか？ どちらでも進められます。'
{ echo "printf '\\033]0;終わったタブ\\a'"; say working; echo 'sleep 4'; say idle; echo 'exec sleep 600'; } > "$W/c.sh"
cat "$W/a.sh"
defaults delete com.matuyuhi.upaa 2>/dev/null
build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(ja)' & pid=$!
swift "$out/window.swift" "$pid" wait > /dev/null; sleep 1
ev "set frontmost of (first process whose unix id is $pid) to true"
ev "set position of window 1 of (first process whose unix id is $pid) to {60, 60}"
SECONDS=0
type_ "sh $W/a.sh"; sleep 2; ev 'keystroke "t" using command down'; sleep 1; type_ "sh $W/b.sh"; sleep 1
ev 'keystroke "t" using command down'; sleep 1; type_ "printf '\\\\033]0;shell\\\\a'; echo some text"; sleep 1
key; is "the longest wait" 'API のレビュー'
key; is "then the next" '説明文を書く'
key; is "and around" 'API のレビュー'
ev 'keystroke "n" using command down'; sleep 2; echo "new window: $(title)"
key; is "from another window" 'API のレビュー'
ev 'keystroke "3" using command down'; sleep 1; ev 'keystroke "a" using command down'; sleep 0.5
key; is "with text selected" 'API のレビュー'; sleep 4; terminal "after the key with text selected"
while [ "$SECONDS" -lt 66 ]; do sleep 1; done
region="$(swift "$T/bounds.swift" "$pid")"; echo "window at $region"
ev 'keystroke "3" using command down'; sleep 1
screencapture -x -R "$region" "$out/tmp-badge.png"
"$W/ax" dump "$pid" | grep -E "MenuButton|返事待ち"
"$W/ax" click "$pid" 返事待ちのタブ 1 AXMenuButton; sleep 1; ev 'key code 125'; sleep 1
screencapture -x -R "$region" "$out/tmp-list.png"
ev 'key code 125'; sleep 0.5; ev 'key code 36'; sleep 1; is "the second in the list" '説明文を書く'
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'; sleep 2
"$W/ax" click "$pid" 返事待ちのタブ 1 AXMenuButton; sleep 1; ev 'key code 125'; sleep 1
screencapture -x -R "$region" "$out/tmp-list-dark.png"
ev 'key code 53'; sleep 0.5
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'
item() { osascript -e "tell application \"System Events\" to get enabled of menu item \"次の返事待ちのタブを表示\" of menu 1 of menu bar item \"ウインドウ\" of menu bar 1 of (first process whose unix id is $pid)" -e 'result'; }
echo "enabled with two waiting: $(item)"
echo "--- one that finished"
ev 'keystroke "3" using command down'; sleep 1; ev 'keystroke "t" using command down'; sleep 1; type_ "sh $W/c.sh"; sleep 1
ev 'keystroke "3" using command down'; sleep 1; pkill -fx 'sleep 600'; sleep 10
screencapture -x -R "$region" "$out/tmp-finished.png"
key; is "none waiting, one finished" '終わったタブ'
ev 'keystroke "3" using command down'; sleep 4
echo "enabled with none: $(item)"
ev 'keystroke "a" using command down'; sleep 0.5; before="$(title)"
key; is "none to go to" "$before"; sleep 5; terminal "after the key with the item off and text selected"
echo 'keybind = cmd+shift+a=unbind' >> "$W/config/upaa/config"; sleep 2
ev "set frontmost of (first process whose unix id is $pid) to true"; ev 'keystroke "a" using command down'; sleep 0.5
key; sleep 6; terminal "after the key with no command on it and text selected (the service works here)"
kill "$pid"; wait "$pid" 2>/dev/null
echo "--- what the real Claude Code says between two permissions, against a local stand-in for its API"
npm install -g @anthropic-ai/claude-code 2>&1 | tail -1; claude --version
key=sk-ant-api03-mock-key-for-localhost-only-000000000000 W="$W" python3 - <<'P'
import json, os
w, key = os.environ["W"], os.environ["key"]
work = os.path.realpath(w + "/repo")
json.dump({"hasCompletedOnboarding": True, "theme": "dark", "customApiKeyResponses": {"approved": [key[-20:]], "rejected": []},
           "projects": {p: {"hasTrustDialogAccepted": True, "allowedTools": []} for p in (work, w + "/repo")}}, open(w + "/cc/.claude.json", "w"))
P
python3 "$T/mock.py" 8931 "$W/req.log" & mock=$!
export CLAUDE_CONFIG_DIR="$W/cc" ANTHROPIC_API_KEY=sk-ant-api03-mock-key-for-localhost-only-000000000000 ANTHROPIC_BASE_URL=http://127.0.0.1:8931 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1
build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' & pid=$!
swift "$out/window.swift" "$pid" wait > /dev/null; sleep 1
ev "set frontmost of (first process whose unix id is $pid) to true"
type_ "cd $W/repo && script -q $W/said claude --permission-mode default"; sleep 7
ev 'keystroke "please go"'; sleep 0.5; ev 'key code 36'; sleep 8
for _ in 1 2; do ev 'keystroke "1"'; sleep 4; done; sleep 3
for _ in 1 2 3; do ev 'keystroke "1"'; sleep 2; done; sleep 3
kill "$pid" "$mock"
python3 - "$W/said" <<'P'
import base64, re, sys
for m in re.findall(rb"\x1b\]7501;([^\x07\x1b]*)", open(sys.argv[1], "rb").read()):
    line = re.search(rb"msg=([^:]*)", m)
    print(m.decode(), "|", base64.b64decode(line[1] + b"==").decode() if line else "")
P
