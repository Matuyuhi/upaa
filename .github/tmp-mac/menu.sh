cd "$RUNNER_TEMP" || exit 1
swiftc -O -o probe "$GITHUB_WORKSPACE/.github/tmp-mac/menu.swift" || exit 1
sudo sh -c 'mkdir -p /private/var/db/Accessibility; printf a > /private/var/db/Accessibility/.VoiceOverAppleScriptEnabled'
for d in com.apple.VoiceOver4/default "$HOME/Library/Group Containers/group.com.apple.VoiceOver/Library/Preferences/com.apple.VoiceOver4/default"; do
  defaults write "$d" SCREnableAppleScript -bool true; defaults write "$d" SCRCategories_SCRCategorySystemWide_SCRSpeechComponentSettings_SCRDisableSpeech -bool true
done
defaults write com.apple.VoiceOverTraining doNotShowSplashScreen -bool true
open -a /System/Library/CoreServices/VoiceOver.app; sleep 8
vo() { perl -e 'alarm 15; exec @ARGV' osascript -e "tell application \"VoiceOver\" to $1" 2>&1; }
ev() { perl -e 'alarm 15; exec @ARGV' osascript -e "tell application \"System Events\" to $1" 2>&1; }
vo 'get content of last phrase' > /dev/null & asked=$!
sleep 3
# The runner's system asks whether the check may talk to VoiceOver; it is a throwaway machine, so yes.
for _ in 1 2 3 4; do ev 'tell process "UserNotificationCenter" to click (first button of window 1 whose name is "Allow")' | cut -c1-120; sleep 1; done
wait $asked; echo "last phrase: $(vo 'get content of last phrase')"
./probe & pid=$!
sleep 5
p="(first process whose unix id is $pid)"
echo "children: $(ev "get role of UI elements of $p")"
echo "window's: $(ev "get role of UI elements of window 1 of $p")"
for i in 1 2 3 4; do
  ev 'key code 125' > /dev/null; sleep 1.5
  echo "item $i said: $(vo 'get content of last phrase') / cursor: $(vo 'get text under cursor of vo cursor')"
  echo "item $i focused: $(ev "get {name, description, title} of (value of attribute \"AXFocusedUIElement\" of $p)")"
done
for m in "menu 1 of $p" "menu 1 of window 1 of $p"; do
  echo "$m: names $(ev "get name of menu items of $m") / descriptions $(ev "get description of menu items of $m") / titles $(ev "get title of menu items of $m")"
done
ev 'key code 53' > /dev/null; sleep 1; kill $pid 2>/dev/null; true
