#!/bin/bash
set -e; echo building
xcrun -sdk macosx metal --version > /dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain > /dev/null
brew install -q minisign > /dev/null 2>&1; sh scripts/fetch-ghostty-vt.sh > /dev/null; sh scripts/fetch-zig.sh > /dev/null; export PATH="$PWD/vendor/zig:$PATH"
CONFIG=release sh scripts/build-app.sh 2>&1 | grep -E "error|warning: (var|unused|result)|Sources/UpaaKit/(App/(List|Found|Past|Nothing)|Terminal/(Conv|File|Found|Hidden|Search|Unsafe))" || true
bash tests/screens/prepare.sh build/screenshots screens
sed -i '' 's/^for name in default .*; do$/for name in past; do/' tests/screens/launch-screenshots.sh; grep -n '^for name in' tests/screens/launch-screenshots.sh
bash tests/screens/launch-screenshots.sh build/screenshots || true
for f in past past-words past-open; do sips -s format jpeg -s formatOptions 70 build/screenshots/$f.png --out /tmp/$f.jpg > /dev/null; echo "PICTURE $f $(base64 -i /tmp/$f.jpg | tr -d '\n')"; done
