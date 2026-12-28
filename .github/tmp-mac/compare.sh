#!/bin/bash
# The search before and after #733, on the same made-up transcripts (1 GB, one tool in five allowed by the user).
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/compare"; mkdir -p "$W"; sysctl -n machdep.cpu.brand_string
cp "$T/ConversationLine.before.txt" "$W/ConversationLine.swift"
before=$(grep -v -e ToolReply -e /ConversationLine.swift "$T/sources.txt")
swiftc -O -swift-version 5 -o "$W/before" "$T/main.swift" "$T/Chrome.swift" "$W/ConversationLine.swift" $before 2>&1 | grep error: &
swiftc -O -swift-version 5 -o "$W/after" "$T/main.swift" "$T/Chrome.swift" $(cat "$T/sources.txt") 2>&1 | grep error: &
for s in 0.02 0.2; do python3 "$T/make.py" "$W/t$s" 200 5 60 $s & done; wait
[ -x "$W/before" ] && [ -x "$W/after" ] || exit 1
for s in 0.02 0.2; do cat "$W/t$s"/* > /dev/null; for n in 1 2; do for b in before after; do echo "== $b, $s allowed by the user"; "$W/$b" bench "$W/t$s" 200 | grep bench; done; done; done
for b in before after; do echo "== $b, in the list"; "$W/$b" measure "$W/t0.02" 200 | grep -v "without conv"; done
