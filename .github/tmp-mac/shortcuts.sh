TOOLS="ax ocr"; . .github/tmp-mac/lib.sh
login /bin/zsh
defaults write -g AppleLanguages '(ja-JP, en-US)'; defaults write -g AppleLocale ja_JP
mkdir -p ~/Applications; ditto "$APP" ~/Applications/upaa.app; APP=~/Applications/upaa.app
codesign -dv "$APP" 2>&1 | grep -E "Signature|Identifier"
LANGUAGE_CODE=ja; open "$APP"; sleep 5; pid=$(pgrep -x upaa); echo "upaa $pid"
which shortcuts; shortcuts list; shortcuts help | head -20
open -a Shortcuts; sleep 12; sc=$(pgrep -x Shortcuts); "$W/bin/ax" dump "$sc" | cut -c1-220 | head -150
screencapture -x "$W/s.png"; "$W/bin/ocr" "$W/s.png"
ls ~/Library/Shortcuts
