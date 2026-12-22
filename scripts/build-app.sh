#!/bin/sh
# Assemble build/upaa.app: zig build → swift build → pack into the bundle.
# CONFIG=release for an optimized build (default is debug).
set -eu
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-debug}"
case "$CONFIG" in
  debug) ZIG_OPT=Debug ;;
  # Safe: a mistake with memory or a number stops upaa, instead of leaving it to go on with broken data.
  release) ZIG_OPT=ReleaseSafe ;;
  *) echo "CONFIG must be debug or release: $CONFIG" >&2; exit 1 ;;
esac

zig build -Doptimize="$ZIG_OPT"
# The Swift driver gives clang the SDK as --sysroot, but clang reads the SDK version only from -isysroot or
# SDKROOT. xcrun sets SDKROOT; SwiftPM runs the toolchain directly without it, so the executable would record
# the SDK version as the minimum OS (13.0). AppKit changes behavior based on that value, so pass -isysroot.
SDK="$(xcrun --sdk macosx --show-sdk-path)"
# The actions for the Shortcuts app and Siri (Sources/UpaaKit/Shortcuts, #363): macOS finds them only in
# Metadata.appintents in the app, which Xcode writes and SwiftPM does not. The compiler writes the literal values of the
# types that conform to these protocols (.swiftconstvalues), and appintentsmetadataprocessor below makes the metadata
# from them.
INTENTS=build/app-intents
mkdir -p "$INTENTS"
printf '%s\n' '["AppIntent", "EntityQuery", "AppEntity", "TransientEntity", "AppEnum", "AppShortcutProviding",' \
  '"AppShortcutsProvider", "AnyResolverProviding", "AppIntentsPackage", "DynamicOptionsProvider",' \
  '"_IntentValueRepresentable", "_AssistantIntentsProvider", "_GenerativeFunctionExtractable"]' > "$INTENTS/protocols.json"
set -- -c "$CONFIG" --arch arm64 \
  -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$SDK" \
  -Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file \
  -Xswiftc -Xfrontend -Xswiftc "$PWD/$INTENTS/protocols.json"
BIN_DIR="$(swift build "$@" --show-bin-path)"
# libupaacore.a reaches the linker only through flags, so SwiftPM does not see it change. Remove the executable so a new
# Zig core is always linked in.
rm -f "$BIN_DIR/upaa"
swift build "$@"

APP=build/upaa.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/upaa" "$APP/Contents/MacOS/upaa"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# The version is written only in build.zig.zon. Ask the built executable and put it into Info.plist.
VERSION="$("$APP/Contents/MacOS/upaa" --version)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
# The build, shown in parentheses after the version in About upaa: the date of the commit it was built from, as macOS
# takes only numbers there, and the commit's short hash under a key of upaa's own. Both come from the commit, not the
# clock, so building the same commit again gives the same app. The date is in the committer's own time zone. A build
# with changes not yet committed gets "-dirty" after the hash. --exclude='*' keeps a tag's name out of it. Outside a git
# checkout (a source archive) the build stays the 1 of Resources/Info.plist.
BUILD_DATE_FORMAT=%Y%m%d
if COMMIT="$(git describe --always --dirty --exclude='*' 2>/dev/null)"; then
  BUILD="$(git log -1 --format=%cd --date=format:"$BUILD_DATE_FORMAT")"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" -c "Add :UpaaCommit string $COMMIT" "$APP/Contents/Info.plist"
fi

mkdir -p "$APP/Contents/Resources/bin"
cp LICENSE THIRD_PARTY_LICENSES.md Resources/upaa.icns "$APP/Contents/Resources/"
# The Japanese text. English is the text in the code, so it needs no file (Info.plist lists both languages).
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# The startup files for zsh and fish, read before the user's when the login shell is one of them (Pty.spawn).
cp -R Resources/shell-integration "$APP/Contents/Resources/"
# The Claude Code plugin with the skill for the upaa command, which the startup files pass to claude (#255).
cp -R Resources/claude-plugin "$APP/Contents/Resources/"
cp scripts/upaa-launcher.sh "$APP/Contents/Resources/bin/upaa"
chmod +x "$APP/Contents/Resources/bin/upaa"

# Shaders go into default.metallib in Resources (the Swift side reads it with makeDefaultLibrary).
mkdir -p "$APP/Contents/Resources" build/shaders
xcrun -sdk macosx metal -c Shaders/terminal.metal -mmacosx-version-min=13.0 -o build/shaders/terminal.air
xcrun -sdk macosx metallib build/shaders/terminal.air -o "$APP/Contents/Resources/default.metallib"
# The actions' metadata, from the sources and the values the compiler wrote. --force: the app is made anew each time, so
# what the processor wrote before is gone. The build stops without it, as the actions would be missing without a word.
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
find "$PWD/Sources/UpaaKit" -name '*.swift' > "$INTENTS/sources"
# Swift Build writes them under the configuration's name, capitalized (Release/UpaaKit-t.build/...): one for the module
# (-primary) or one per source file. .build is kept between builds, so a file left from a source since removed is skipped.
CONFIG_DIR="$(printf '%s' "$CONFIG" | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }')"
find "$PWD/.build" -name '*.swiftconstvalues' -path "*/$CONFIG_DIR/UpaaKit*" | while read -r file; do
  name="$(basename "$file" .swiftconstvalues)"
  case "$name" in
    *-primary) echo "$file" ;;
    *) if grep -q "/$name\.swift\$" "$INTENTS/sources"; then echo "$file"; fi ;;
  esac
done > "$INTENTS/constvalues"
: > "$INTENTS/metadata"
xcrun appintentsmetadataprocessor \
  --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swift)")")")" \
  --module-name UpaaKit --sdk-root "$SDK" --xcode-version "$(xcodebuild -version | awk 'NR == 2 { print $3 }')" \
  --platform-family macOS --deployment-target "$MIN_OS" --target-triple "arm64-apple-macos$MIN_OS" \
  --output "$APP/Contents/Resources" --force \
  --dependency-file "$INTENTS/dependencies" --stringsdata-file "$INTENTS/stringsdata" \
  --source-file-list "$INTENTS/sources" --swift-const-vals-list "$INTENTS/constvalues" \
  --metadata-file-list "$INTENTS/metadata" --static-metadata-file-list "$INTENTS/metadata" \
  --deployment-aware-processing
[ -f "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata" ] || {
  echo "appintentsmetadataprocessor wrote no Metadata.appintents" >&2
  exit 1
}

# A release binary leaves out its local symbols, which makes it about a quarter smaller (#97). A crash report then shows
# fewer function names. The linker's -x leaves much more in, so strip it here, before it is signed.
[ "$CONFIG" = debug ] || strip -x "$APP/Contents/MacOS/upaa"
# The hardened runtime keeps other programs from loading code into upaa, which would then have what the user allowed upaa.
# It also keeps a debugger out, so a debug build goes without. macOS takes a program in a pane for a part of upaa, so the
# entitlements let it ask the user to control other apps, as osascript does. (The file has no comments, since codesign
# does not read them.) Without one of its own, what such a program asks for is refused: for the microphone and the like it
# is anyway, since Info.plist does not say what for.
# library (library validation) is a part of runtime, but on a Mac without System Integrity Protection, such as GitHub's
# runners, macOS keeps to it only when it is named, and the tests there would otherwise run an app without it.
set --
[ "$CONFIG" = debug ] || set -- --options runtime,library --entitlements Resources/upaa.entitlements
codesign --force "$@" --sign - "$APP"

echo "$APP"
