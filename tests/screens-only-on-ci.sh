#!/bin/sh
# The scripts of tests/screens/ change the Mac they run on: upaa's settings and closed tabs, the login shell, the host name.
# Away from CI, each says so and stops before anything else (#646). They find no command here but dirname, which they need
# to read keys.sh, so one that goes on can change nothing on this Mac.
set -eu
cd "$(dirname "$0")/.."

bin="$(mktemp -d)"
trap 'rm -rf "$bin"' EXIT
ln -s "$(command -v dirname)" "$bin/dirname"
away_from_ci() { env -u GITHUB_ACTIONS PATH="$bin" /bin/bash "$@" 2>&1; }

reason="$(away_from_ci tests/screens/keys.sh)" && { echo "tests/screens/keys.sh does not stop away from CI" >&2; exit 1; }
for script in $(grep -oE 'tests/screens/[a-z-]+\.sh' .github/workflows/test.yml | sort -u); do
  said="$(away_from_ci "$script" build/none)" && said="$said (and it ended well)"
  [ "$said" = "$reason" ] || { printf '%s goes on away from CI: %s\n' "$script" "$said" >&2; exit 1; }
done
echo "tests/screens-only-on-ci.sh: passed"
