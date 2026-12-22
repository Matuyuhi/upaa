TOOLS="ax ocr art tap tis"; . .github/tmp-mac/lib.sh
login /bin/bash
"$W/bin/tis" list
defaults delete com.matuyuhi.upaa 2>/dev/null
"$W/bin/tap" > "$W/keys" & tap=$!
start; cat "$W/keys"
keys() { echo "keys read by the other app: $(grep -c 'tap key' "$W/keys") by the tap, $(grep -c 'monitor key' "$W/keys") by the monitor"; : > "$W/keys"; }
holder() { ioreg -d 1 -k IOConsoleUsers -w 0 | sed -n 's/.*"kCGSSessionSecureInputPID"=\([0-9]*\).*/\1/p'; }
shot() { screencapture -x -o -l "$id" "$W/$1.png"; echo "-- picture: $1 (secure input: $(holder), source: $("$W/bin/tis" now))"; "$W/bin/ocr" "$W/$1.png"; "$W/bin/art" "$W/$1.png" 230 54 170 40; }
kana() { for k in 40 0 45 0; do ev "key code $k"; done; sleep 1; }   # k a n a
type_ "clear"; enter; sleep 1; keys
echo "=== plain, at the prompt"; type_ "abc"; sleep 1; keys; shot plain
ev 'key code 32 using control down'
for s in com.apple.inputmethod.Kotoeri.RomajiTyping com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese; do "$W/bin/tis" select $s; done
sleep 2; ev "set frontmost of (first process whose unix id is $pid) to true"
echo "=== Japanese, at the prompt"; kana; keys; shot kana-prompt
ev 'key code 53'; ev 'key code 53'; sleep 1; ev 'key code 32 using control down'
"$W/bin/tis" select com.apple.keylayout.ABC; "$W/bin/tis" select com.apple.keylayout.US
ev "set frontmost of (first process whose unix id is $pid) to true"
type_ "clear; su root -c true"; enter; sleep 2
echo "=== su asks, plain keys"; keys; type_ "abc"; sleep 1; keys; shot plain-password
for s in com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese; do "$W/bin/tis" select $s; done; sleep 2
ev "set frontmost of (first process whose unix id is $pid) to true"; sleep 1; shot japanese-chosen
echo "=== su asks, Japanese"; keys; kana; keys; shot kana-password
ev 'key code 49'; sleep 1; shot kana-password-space
ev 'key code 36'; sleep 1; ev 'key code 36'; sleep 6; shot after-return
"$W/bin/tis" select com.apple.keylayout.ABC; "$W/bin/tis" select com.apple.keylayout.US; ev "set frontmost of (first process whose unix id is $pid) to true"
keys; echo "=== back at the prompt, plain keys"; type_ "abc"; sleep 1; keys; echo "secure input: '$(holder)'"
kill $tap; stop
