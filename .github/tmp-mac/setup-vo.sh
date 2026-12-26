sudo sh -c 'mkdir -p /private/var/db/Accessibility; printf a > /private/var/db/Accessibility/.VoiceOverAppleScriptEnabled'
for d in com.apple.VoiceOver4/default "$HOME/Library/Group Containers/group.com.apple.VoiceOver/Library/Preferences/com.apple.VoiceOver4/default"; do
  defaults write "$d" SCREnableAppleScript -bool true; defaults write "$d" SCRCategories_SCRCategorySystemWide_SCRSpeechComponentSettings_SCRDisableSpeech -bool true
done
defaults write com.apple.VoiceOverTraining doNotShowSplashScreen -bool true
open -a /System/Library/CoreServices/VoiceOver.app; sleep 8
vo() { perl -e 'alarm 15; exec @ARGV' osascript -e "tell application \"VoiceOver\" to $1" 2>&1; }
vo 'get content of last phrase' > /dev/null & asked=$!
sleep 3
for _ in 1 2 3 4; do
  osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click (first button of window 1 whose name is "Allow")' 2>&1 | cut -c1-120; sleep 1
done
wait $asked
# What it says from now on, each change once, and what its cursor is at.
one() { vo "$1" | tr '\n' ' '; echo; }
heard() { for _ in $(seq "${1:-4}"); do one 'get content of last phrase'; sleep 0.25; done | uniq | sed 's/^/      said: /'; }
under() { echo "      at: $(one 'get text under cursor of vo cursor')"; }
walk() { for _ in $(seq "$1"); do vo 'tell vo cursor to move right' > /dev/null; under; done; }
