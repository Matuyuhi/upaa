TOOLS="ax"; . .github/tmp-mac/lib.sh
command -v claude || npm install -g @anthropic-ai/claude-code 2>&1 | tail -2
claude --version
"$W/bin/ax" trusted $$
mkdir -p "$W/cc" "$W/repo"
key=sk-ant-api03-mock-key-for-localhost-only-000000000000
W="$W" key="$key" python3 - <<'P'
import json, os
w, key = os.environ["W"], os.environ["key"]
work = os.path.realpath(w + "/repo")
json.dump({"hasCompletedOnboarding": True, "theme": "dark", "customApiKeyResponses": {"approved": [key[-20:]], "rejected": []},
           "projects": {p: {"hasTrustDialogAccepted": True, "allowedTools": []} for p in (work, w + "/repo")}}, open(w + "/cc/.claude.json", "w"))
P
python3 "$T/mock.py" 8931 "$W/req.log" & mock=$!
export CLAUDE_CONFIG_DIR="$W/cc" ANTHROPIC_API_KEY="$key" ANTHROPIC_BASE_URL=http://127.0.0.1:8931 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1
for shell in /bin/zsh /bin/bash; do
  login $shell
  say "=== shell $shell"
  start
  "$W/bin/ax" texts "$pid" 100 > "$W/texts-$(basename $shell)" & watch=$!
  type_ "cd $W/repo && clear"; enter; sleep 1
  say "type claude"; type_ "claude --permission-mode default"; enter; sleep 7
  say "send"; type_ "please go"; sleep 0.5; enter
  sleep 16; say "should wait for permission"; "$W/bin/ax" dump "$pid" | grep -iE "wait|perm|claude|toolbar" | head -30
  type_ 1; say "allowed"; sleep 5
  say "should ask a question"; "$W/bin/ax" dump "$pid" | grep -E "AXWindow|Question|question|answer" | head
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set position of window 1 to {0, 30}" -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {1900, 900}"
  sleep 1.5; echo "wide:"; "$W/bin/ax" dump "$pid" | grep -E "AXWindow|Question|question|answer|AXToolbar|AXButton" | head -20
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {700, 500}"
  sleep 1.5; echo "narrow:"; "$W/bin/ax" dump "$pid" | grep -E "AXWindow|Question|question|answer" | head
  type_ 1; sleep 0.5; enter; say "answered"; sleep 6
  say "exit"; type_ "/exit"; sleep 0.5; enter; sleep 5
  say "again, then killed while it works"; type_ "claude --permission-mode default"; enter; sleep 6; type_ "please go"; sleep 0.5; enter; sleep 5
  pkill -9 -f 'permission-mode default' ; say killed; sleep 6
  kill $watch 2>/dev/null; echo "--- texts ($shell)"; cat "$W/texts-$(basename $shell)" | cut -c1-900
  stop
done
kill $mock; tail -3 "$W/req.log" | cut -c1-200
