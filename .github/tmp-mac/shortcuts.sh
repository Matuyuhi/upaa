TOOLS="ax"; . .github/tmp-mac/lib.sh
login /bin/zsh
defaults write -g AppleLanguages '(ja-JP, en-US)'; defaults write -g AppleLocale ja_JP
mkdir -p ~/Applications; ditto "$APP" ~/Applications/upaa.app; APP=~/Applications/upaa.app
defaults delete com.matuyuhi.upaa 2>/dev/null
LANGUAGE_CODE=ja; open "$APP"; sleep 5; pid=$(pgrep -x upaa); echo "upaa $pid"
upaa() { "$W/bin/ax" "$1" "$pid" "${@:2}"; }
front() { ev "set frontmost of (first process whose unix id is $1) to true"; sleep 0.5; }
# Two tabs: one at a prompt in /usr, one whose Claude Code waits for a permission.
front $pid; type_ "cd /usr; clear"; enter; sleep 1; ev 'keystroke "t" using command down'; sleep 2
printf '%s\n' "cd /etc; clear" "printf '\\033]7501;state=blocked:kind=permission:app=claude-code:msg=UnVuPw==\\a'; exec sleep 900" > "$W/wait.sh"
type_ "sh $W/wait.sh"; enter; sleep 1; ev 'keystroke "1" using command down'; sleep 3
upaa dump | grep -E "StaticText|AXWindow" | head -20
echo "=== the index of actions"
open -a Shortcuts; sleep 10; sc=$(pgrep -x Shortcuts)
S() { "$W/bin/ax" "$1" "$sc" "${@:2}"; }
S click "続ける" 1 AXButton; sleep 2
ls -la ~/Library/Shortcuts/ToolKit
python3 - <<'P'
import glob, os, sqlite3
for f in glob.glob(os.path.expanduser("~/Library/Shortcuts/ToolKit/*.sqlite")):
    d = sqlite3.connect("file:%s?mode=ro" % f, uri=True); d.text_factory = lambda b: b.decode("utf8", "replace")
    print(f)
    for (t,) in d.execute("select name from sqlite_master where type='table'").fetchall():
        cols = [c[1] for c in d.execute('pragma table_info("%s")' % t)]
        try: rows = [r for r in d.execute('select * from "%s"' % t) if any("upaa" in str(v) for v in r)]
        except Exception as e: print(t, e); continue
        if rows: print(" ", t, cols, len(rows))
        for r in rows[:14]: print("    ", str([v if len(str(v)) < 90 else str(v)[:90] + "…" for v in r])[:420])
P
echo "=== sidebar"; S dump | grep -E "StaticText|AXWindow|AXSheet|Button" | cut -c1-200 | head -50
new() { # new <action's name>: a new shortcut with the one action
  front $sc; ev 'keystroke "n" using command down'; sleep 3
  echo "--- the editor"; S dump | grep -vE "ScrollBar|Splitter|Arrow|Page|AXCell|AXColumn" | cut -c1-200 | head -${2:-70}
  S click "検索" 1 AXTextField || S click "" 1 AXSearchField; sleep 0.5; type_ upaa; sleep 3
  echo "--- the actions found"; S dump | grep -E "StaticText|AXRow|AXOutline" | cut -c1-200 | head -60
  S click "$1" 2 AXStaticText; sleep 3
  echo "--- with the action"; S dump | grep -E "StaticText|AXWindow|Button|PopUp|TextArea" | cut -c1-220 | head -70
}
echo "=== list the tabs"; new "タブの一覧"
front $sc; ev 'keystroke "r" using command down'; sleep 6
echo "--- after it ran"; S dump all | grep -E "StaticText|AXWindow|AXSheet|TextArea|Button" | cut -c1-260 | head -90
echo "=== Spotlight"
ev 'key code 49 using command down'; sleep 2; type_ upaa; sleep 4
sp=$(pgrep -x Spotlight); "$W/bin/ax" dump "$sp" all | grep -E "StaticText|TextField|AXWindow|AXRow" | cut -c1-220 | head -60
screencapture -x "$W/x.png"; ls -l "$W/x.png"
ev 'key code 53'; ev 'key code 53'
osascript -e 'tell application "System Events" to get name of every process whose visible is true'
