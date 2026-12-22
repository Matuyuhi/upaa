TOOLS="ax"; . .github/tmp-mac/lib.sh
login /bin/zsh; stand_in
csrutil status
seed() { python3 - "$W" "$1" <<'P'
import plistlib, sys
w = sys.argv[1]
panes = [{"session": "%s-%s-4%s-8%s-%s" % (c * 8, c * 4, c * 3, c * 3, c * 12), "cwd": w + "/repo"} for c in "123456789abcdef"]
plistlib.dump({"claude-sessions": panes}, open(w + "/seed.plist", "wb"))
P
defaults delete com.matuyuhi.upaa 2>/dev/null; defaults import com.matuyuhi.upaa "$W/seed.plist"; }
# What lets AppleScript ask VoiceOver what it said.
sudo sh -c 'mkdir -p /private/var/db/Accessibility; printf a > /private/var/db/Accessibility/.VoiceOverAppleScriptEnabled'
for d in com.apple.VoiceOver4/default "$HOME/Library/Group Containers/group.com.apple.VoiceOver/Library/Preferences/com.apple.VoiceOver4/default"; do
  defaults write "$d" SCREnableAppleScript -bool true; defaults write "$d" SCRCategories_SCRCategorySystemWide_SCRSpeechComponentSettings_SCRDisableSpeech -bool true
done
defaults write com.apple.VoiceOverTraining doNotShowSplashScreen -bool true
open -a /System/Library/CoreServices/VoiceOver.app; sleep 8
pgrep -lf VoiceOver
vo() { perl -e 'alarm 15; exec @ARGV' osascript -e "tell application \"VoiceOver\" to $1" 2>&1; }
# The runner's system asks whether the check may talk to VoiceOver; it is a throwaway machine, so yes.
vo 'get content of last phrase' > /dev/null & asked=$!
sleep 3
for _ in 1 2 3 4; do
  osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click (first button of window 1 whose name is "Allow")' 2>&1 | cut -c1-120; sleep 1
done
wait $asked
echo "last phrase: $(vo 'get content of last phrase')"
LANGUAGE_CODE=ja; seed; start
sleep 3; ev 'keystroke "b" using command down'; sleep 1
echo "with the sessions not yet opened: $(vo 'get content of last phrase')"
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get name of menu items of menu 1 of menu bar item 3 of menu bar 1"
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e 'repeat with m in menu items of menu 1 of menu bar item 3 of menu bar 1' -e 'if name of m contains "Claude" and name of m contains "前回" then click m' -e 'end repeat' -e 'end tell'
say reopened; sleep 1; "$W/bin/ax" dump "$pid" | grep -E "RadioButton|TabGroup"
phrase() { echo "$(vo 'get text under cursor of vo cursor') / said: $(vo 'get content of last phrase')"; }
walk() {
  say "$1"
  ev "set frontmost of (first process whose unix id is $pid) to true"
  for i in $(seq 12); do t="$(vo 'get text under cursor of vo cursor')"; echo "at: $t"; case "$t" in *タブ*tab*group*|*タブ*グループ*|"タブ"*) break ;; *ツールバー*|*toolbar*) vo 'tell vo cursor to move into item' > /dev/null ;; *) vo 'tell vo cursor to move right' > /dev/null ;; esac; done
  vo 'tell vo cursor to move into item' > /dev/null
  for i in 1 2 3 4 5 6; do echo "$(now) tab $i: $(phrase)"; vo 'tell vo cursor to move right' > /dev/null; done
  vo 'tell vo cursor to move out of item' > /dev/null; vo 'tell vo cursor to move out of item' > /dev/null
  "$W/bin/ax" dump "$pid" | grep -E "RadioButton"
}
walk "some tabs still wait"
for i in $(seq 40); do "$W/bin/ax" dump "$pid" | grep -q "あとで開きます" || break; sleep 3; done
walk "every tab has started"
stop
