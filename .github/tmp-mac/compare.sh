#!/bin/bash
# The search before and after #733, on the same made-up transcripts (1 GB, one tool in five allowed by the user).
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/compare"; mkdir -p "$W"; sysctl -n machdep.cpu.brand_string
cp "$T/ConversationLine.before.txt" "$W/ConversationLine.swift"
before=$(grep -v -e ToolReply -e /ConversationLine.swift "$T/sources.txt")
swiftc -O -swift-version 5 -o "$W/before" "$T/main.swift" "$T/Chrome.swift" "$W/ConversationLine.swift" $before 2>&1 | grep error: &
swiftc -O -swift-version 5 -o "$W/after" "$T/main.swift" "$T/Chrome.swift" $(cat "$T/sources.txt") 2>&1 | grep error: &
python3 "$T/make.py" "$W/t" 200 5 60; wait
[ -x "$W/before" ] && [ -x "$W/after" ] || exit 1
"$W/after" bench "$W/t" 200 > /dev/null
for n in 1 2; do for b in before after; do echo "== $b"; "$W/$b" bench "$W/t" 200 | grep -e decoded -e "at a time"; done; done
for b in before after; do echo "== $b, in the list"; "$W/$b" measure "$W/t" 200 | grep -v "without conv"; done
