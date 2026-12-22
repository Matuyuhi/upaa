TOOLS="ax"; . .github/tmp-mac/lib.sh
login /bin/zsh; stand_in
csrutil status
seed() { python3 - "$W" "$1" <<'P'
import plistlib, sys
w = sys.argv[1]
panes = [{"session": "%s-%s-4%s-8%s-%s" % (c * 8, c * 4, c * 3, c * 3, c * 12), "cwd": w + "/repo"} for c in "123456"]
plistlib.dump({"claude-sessions": panes}, open(w + "/seed.plist", "wb"))
P
defaults delete com.matuyuhi.upaa 2>/dev/null; defaults import com.matuyuhi.upaa "$W/seed.plist"; }
# What lets AppleScript ask VoiceOver what it said.
sudo sh -c 'mkdir -p /private/var/db/Accessibility; printf a > /private/var/db/Accessibility/.VoiceOverAppleScriptEnabled'
for d in com.apple.VoiceOver4/default "$HOME/Library/Group Containers/group.com.apple.VoiceOver/Library/Preferences/com.apple.VoiceOver4/default"; do
  defaults write "$d" SCREnableAppleScript -bool true; defaults write "$d" SCRCategories_SCRCategorySystemWide_SCRSpeechComponentSettings_SCRDisableSpeech -bool true
done
defaults write com.apple.VoiceOverTraining doNotShowSplashScreen -bool true
/System/Library/CoreServices/VoiceOver.app/Contents/MacOS/VoiceOverStarter & sleep 12
pgrep -lf VoiceOver
vo() { perl -e 'alarm 15; exec @ARGV' osascript -e "tell application \"VoiceOver\" to $1" 2>&1; }
echo "last phrase: $(vo 'get content of last phrase')"
LANGUAGE_CODE=ja; seed; start
sleep 3; ev 'keystroke "b" using command down'; sleep 1
echo "with the sessions not yet opened: $(vo 'get content of last phrase')"
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get name of menu items of menu 1 of menu bar item 3 of menu bar 1"
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e 'repeat with m in menu items of menu 1 of menu bar item 3 of menu bar 1' -e 'if name of m contains "Claude" and name of m contains "前回" then click m' -e 'end repeat' -e 'end tell'
say reopened; sleep 1; "$W/bin/ax" dump "$pid" | grep -E "RadioButton|TabGroup"
read_tabs() {
  say "$1"
  # The VoiceOver cursor goes to each tab in turn.
  for n in 1 2 3 4 5 6 7; do
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e "repeat with g in (get entire contents of window 1)" -e "if role of g is \"AXTabGroup\" then" -e "set focused of (radio button $n of g) to true" -e "exit repeat" -e "end if" -e "end repeat" -e "end tell" 2>&1 | head -1
    echo "$n: under the cursor: $(vo 'get text under cursor of vo cursor') / last phrase: $(vo 'get content of last phrase')"
  done
}
vo 'tell vo cursor to move to beginning' ; echo "first: $(vo 'get text under cursor of vo cursor')"
for i in $(seq 30); do vo 'tell vo cursor to move right' >/dev/null; echo "$(now) move $i: $(vo 'get text under cursor of vo cursor') / $(vo 'get content of last phrase')"; done
"$W/bin/ax" dump "$pid" | grep -E "RadioButton"
stop
