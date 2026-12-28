#!/bin/bash
# The unit tests of the parts that need no Zig core, as a small package of their own.
set -e
P="$RUNNER_TEMP/part"; mkdir -p "$P/Sources/UpaaKit" "$P/tests"
cp $(cat .github/tmp-mac/sources.txt) .github/tmp-mac/Chrome.swift "$P/Sources/UpaaKit/"
for t in FileLinesTests ConversationLineTests ToolReplyTests HiddenKeysTests FoundPlaceTests TranscriptFolder ConversationSearchTests ListSheetConversationsTests ListSheetTests XCTestCase+WaitUntil NSView+Words; do cp "tests/swift/$t.swift" "$P/tests/"; done
cat > "$P/Package.swift" <<'S'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "part", platforms: [.macOS(.v13)], targets: [
    .target(name: "UpaaKit", path: "Sources/UpaaKit"), .testTarget(name: "UpaaKitTests", dependencies: ["UpaaKit"], path: "tests"),
])
S
cd "$P"; swift test 2>&1 | grep -vE "^\[|started\.$|passed \(" | tail -150; exit "${PIPESTATUS[0]}"
