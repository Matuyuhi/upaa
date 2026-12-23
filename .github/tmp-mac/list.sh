#!/bin/bash
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/list"; mkdir -p "$W"; A=Sources/UpaaKit/App
swiftc -O -swift-version 5 -o "$W/app" "$T/main.swift" $A/ListSheet.swift $A/BlueRow.swift $A/NSTableView+MoveSelection.swift "$A/NSButton+EscapeKey.swift" 2>&1 | grep -E "error|warning: var" ; [ -x "$W/app" ] || exit 1
for t in tis click; do swiftc -O -o "$W/$t" "$T/$t.swift" 2>&1 | grep error; done
ev() { osascript -e "tell application \"System Events\" to $1" > /dev/null || echo "could not: $1"; sleep "${2:-0.4}"; }
start() { "$W/app" "$1" & pid=$!; p="(first process whose unix id is $pid)"; sleep 2; ev "set frontmost of $p to true"; }
stop() { kill $pid; wait $pid 2>/dev/null; }
say() { echo "== $*"; }
down='key code 125'; up='key code 126'
again() { ev 'keystroke "t" using command down' 1; }
start none
say "type zsh, then clear with Cmd-Delete"; ev 'keystroke "zsh"'; ev 'key code 51 using command down'
say "Down, Shift-Down twice, Shift-Up, Up"; ev "$down"; ev "$down using shift down"; ev "$down using shift down"; ev "$up using shift down"; ev "$up"
say "Down past the end with Shift, then Page Up and Home"; for _ in 1 2 3 4 5 6 7 8 9; do ev "$down using shift down" 0.1; done; ev 'key code 116'; ev 'key code 115'
say "Cmd-A with an empty field"; ev 'keystroke "a" using command down'
say "type web, Cmd-A, Return"; ev 'keystroke "web"'; ev 'keystroke "a" using command down'; ev 'key code 36'
again; say "type web, Shift-Down, Return"; ev 'keystroke "web"'; ev "$down using shift down"; ev 'key code 36'
again; say "Escape"; ev 'key code 53'
again; say "type web, Escape"; ev 'keystroke "web"'; ev 'key code 53'
again; say "Cmd-period"; ev 'keystroke "." using command down'
again; say "type web, Cmd-period"; ev 'keystroke "web"'; ev 'keystroke "." using command down'
again; say "a click on a row, Shift-click, Cmd-click, then type upaa"
at="$(osascript -e "tell application \"System Events\" to get position of row 2 of table 1 of scroll area 1 of sheet 1 of window 1 of $p")"; echo "row 2 at $at"
IFS=', ' read -r x y <<< "$at"; x=$((x + 60)); y=$((y + 11))
"$W/click" $x $y; sleep 1; "$W/click" $x $((y + 44)) shift; sleep 1; "$W/click" $x $((y + 88)) command; sleep 1
id="$(swift -e 'import CoreGraphics; import Foundation; let w = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]; for i in w where i["kCGWindowOwnerPID"] as? Int == Int(CommandLine.arguments.last!)! && i["kCGWindowLayer"] as? Int == 0 { print(i["kCGWindowNumber"]!) }' "$pid" | head -1)"
screencapture -x -o -l "$id" "$W/chosen.png"
ev 'keystroke "upaa"'
say "Tab, then type x"; ev 'key code 48'; ev 'keystroke "x"'; ev 'key code 53'
say "Japanese"
for s in com.apple.inputmethod.Kotoeri.RomajiTyping com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese; do "$W/tis" select $s; done; sleep 2
ev "set frontmost of $p to true" 1; again
kana() { for k in 40 0 45 0; do ev "key code $k" 0.3; done; sleep 1; }
say "kana, Escape (the words typed go or stay, the sheet stays)"; kana; ev 'key code 53' 1; ev 'key code 53' 1
osascript -e "tell application \"System Events\" to exists sheet 1 of window 1 of $p"; again
say "kana, Down (the candidates), Return, Return"; kana; ev "$down" 1; ev 'key code 36' 1; ev 'key code 36' 1
again; say "kana, Return, Shift-Down, Return"; kana; ev 'key code 36' 1; ev "$down using shift down" 1; ev 'key code 36' 1
"$W/tis" select com.apple.keylayout.ABC; "$W/tis" select com.apple.keylayout.US; stop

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
heard() { for _ in 1 2 3 4 5 6; do vo 'get content of last phrase'; sleep 0.3; done | uniq | sed 's/^/      said: /'; }
for variant in table none shared announce; do
  say "VoiceOver, $variant"; start "$variant"; heard; echo "      at: $(vo 'get text under cursor of vo cursor')"
  say "Down"; ev "$down" 0.1; heard
  say "Shift-Down"; ev "$down using shift down" 0.1; heard
  say "type w"; ev 'keystroke "w"' 0.1; heard
  say "Down"; ev "$down" 0.1; heard; stop
done
say picture; sips -Z 1100 -s format jpeg -s formatOptions 60 "$W/chosen.png" --out "$W/chosen.jpg" > /dev/null; echo "BASE64 $(base64 -i "$W/chosen.jpg" | tr -d '\n')"
