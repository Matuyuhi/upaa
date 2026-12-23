#!/bin/sh
# The release app takes no code from outside: a library that DYLD_INSERT_LIBRARIES names is not loaded into it, while the
# same executable signed without the hardened runtime loads it. And a program in a pane, such as osascript, may still ask
# the user to control another app, which macOS refuses without the entitlement.
# Run by scripts/test.sh from the repository's root, after the build.
set -eu

app="$PWD/build/upaa.app/Contents/MacOS/upaa"
dir="$(mktemp -d "${TMPDIR:-/tmp}/upaa-runtime.XXXXXX")"
trap 'rm -rf "$dir"' EXIT

cat > "$dir/library.c" << 'C'
#include <stdio.h>
__attribute__((constructor)) static void loaded(void) { puts("loaded"); }
C
cc -dynamiclib -o "$dir/library.dylib" "$dir/library.c"
cp "$app" "$dir/upaa"
codesign --force --sign - "$dir/upaa"

# Whether the executable loads the library.
loads() {
  DYLD_INSERT_LIBRARIES="$dir/library.dylib" "$1" --version | grep -qx loaded
}
loads "$dir/upaa" || { echo "The library does not load without the hardened runtime either, so this tests nothing" >&2; exit 1; }
if loads "$app"; then echo "The app loads a library from outside" >&2; exit 1; fi
echo "The app takes no library from outside"

# GitHub's Macs keep to library validation, but not to the rest of the hardened runtime, so for that only the signature tells.
codesign -dv build/upaa.app 2>&1 | grep -q 'flags=[^ ]*runtime' ||
  { echo "The app is not signed with the hardened runtime" >&2; exit 1; }
codesign -d --entitlements - --xml build/upaa.app 2> /dev/null | grep -qF com.apple.security.automation.apple-events ||
  { echo "The app has no entitlement to control other apps, so macOS refuses that to the programs in its panes" >&2; exit 1; }
