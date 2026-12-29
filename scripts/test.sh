#!/bin/sh
# Run the same tests locally and in CI.
#   0. THIRD_PARTY_LICENSES.md lists the libghostty-vt that is fetched
#      Every text of the app has its Japanese (tests/localized-strings.py)
#      The scripts of tests/screens/ stop away from CI (tests/screens-only-on-ci.sh)
#      A limit that the release notes leave out is found (tests/release-limits.py)
#      A slow download of Zig is cut and goes on (tests/fetch-zig.sh)
#   1. Zig tests (tests/zig)
#   2. App build, and the Swift tests (tests/swift)
#   3. The upaa command against a stand-in for the app's socket (tests/remote-answer.py), and its update (tests/update.sh)
#      install.sh, with a release of its own (tests/install.sh)
#      The same for upaa-askpass, which ssh runs (tests/askpass-answer.py)
#      Where macOS and other apps find the app as a terminal (tests/launch-services.sh)
#      That no other program's code loads into the app (tests/hardened-runtime.sh)
#   4. Compare exported screens with the baseline images (tests/snapshots/)
#   5. Whether speed is outside the lower or upper bound
# With UPDATE_SNAPSHOTS=1, the baseline images are replaced with the current rendering.
set -eu
cd "$(dirname "$0")/.."

# The app's Licenses window shows THIRD_PARTY_LICENSES.md, so a new libghostty-vt must come with its list
# (upstream-check.yml says how to make it).
ghostty="$(sed -n 's/^VERSION=//p' scripts/fetch-ghostty-vt.sh)"
grep -q "^| libghostty-vt | $ghostty |" THIRD_PARTY_LICENSES.md ||
  { echo "THIRD_PARTY_LICENSES.md does not list libghostty-vt $ghostty (scripts/fetch-ghostty-vt.sh)" >&2; exit 1; }

python3 -I tests/localized-strings.py

# zig build test runs the files that tests/zig/all.zig lists, so one left out would never run and nothing would say so.
for file in $(grep -l '^test ' tests/zig/*.zig); do
  grep -qF "@import(\"$(basename "$file")\")" tests/zig/all.zig ||
    { echo "$file is not in tests/zig/all.zig" >&2; exit 1; }
done
sh tests/screens-only-on-ci.sh
python3 -I tests/release-limits.py
sh tests/fetch-zig.sh
zig build test --summary all

CONFIG=release sh scripts/build-app.sh
BIN=build/upaa.app/Contents/MacOS/upaa
# After the app build, which leaves the Zig core in zig-out/lib for the tests to link. In a folder of its own: in the app's,
# the next app build compiles all of UpaaKit again, though no source changed.
swift test --scratch-path .build/tests

python3 -I tests/remote-answer.py "$BIN"
python3 -I tests/askpass-answer.py build/upaa.app/Contents/Resources/bin/upaa-askpass
sh tests/update.sh
sh tests/install.sh
sh tests/launch-services.sh
sh tests/hardened-runtime.sh

mkdir -p build/snapshots tests/snapshots
for vt in tests/fixtures/*.vt; do
  name="$(basename "$vt" .vt)"
  "$BIN" --snapshot "build/snapshots/$name.png" --command "cat '$PWD/$vt'"
  if [ "${UPDATE_SNAPSHOTS:-0}" = 1 ]; then
    cp "build/snapshots/$name.png" "tests/snapshots/$name.png"
    echo "Updated baseline: tests/snapshots/$name.png"
  else
    printf '%s: ' "$name"
    "$BIN" --compare-png "tests/snapshots/$name.png" "build/snapshots/$name.png"
  fi
done

# Shared CI timing is noisy, so fail only when it is slower by an order of magnitude.
if [ ! -f build/bench.txt ]; then
  # Limit the amount read first. If base64 is cut with head, it does not terminate in environments that ignore SIGPIPE (GitHub Actions runners).
  head -c 15000000 /dev/urandom | base64 -b 100 > build/bench.txt
fi
"$BIN" --bench-headless "$PWD/build/bench.txt" --max-frame-ms 5 --min-mb-per-s 10

echo "All passed"
