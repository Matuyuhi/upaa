#!/bin/sh
# Fetch the Zig that CI and releases build with, verify its signature, then extract it into vendor/zig.
# The version is written only here. upstream-check.yml opens an issue when a newer Zig is out.
set -eu
cd "$(dirname "$0")/.."

VERSION=0.17.1
FILE="zig-aarch64-macos-$VERSION.tar.xz"
# Public key listed on ziglang.org/download
PUBKEY=RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U
DEST=vendor/zig
# In 52 of 56 releases this took 10 to 34 seconds, with unpacking, but 46, 88, 329 and 459 in the others. So a download that
# is not done in time is cut, and a new connection goes on from where it stopped. All tries together last longer than the
# slowest took.
SECONDS_PER_TRY=30
TRIES=20

command -v minisign >/dev/null || { echo "minisign is required (brew install minisign)" >&2; exit 1; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/zig.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cut_by_time=28 # curl's exit code
for f in "$FILE" "$FILE.minisig"; do
  try=1
  until curl -fsSL --proto =https --max-time "$SECONDS_PER_TRY" -C - -o "$TMP/$f" "https://ziglang.org/download/$VERSION/$f"; do
    code=$?
    if [ "$code" != "$cut_by_time" ] || [ "$try" = "$TRIES" ]; then echo "$f was not downloaded in $try tries" >&2; exit "$code"; fi
    try=$((try + 1))
    echo "$f: try $try of $TRIES, from where it stopped" >&2
  done
done
minisign -V -q -P "$PUBKEY" -m "$TMP/$FILE"

rm -rf "$DEST"
mkdir -p "$DEST"
tar -xJf "$TMP/$FILE" -C "$DEST" --strip-components 1
# A signed file of another version would also pass the signature check.
built="$("$DEST/zig" version)"
[ "$built" = "$VERSION" ] || { echo "The fetched Zig is $built, not $VERSION" >&2; exit 1; }
echo "$DEST"
