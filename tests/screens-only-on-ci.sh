#!/bin/sh
# The scripts of tests/screens/ change the Mac they run on, among others the settings and closed tabs of its upaa and the
# login shell. keys.sh stops them away from CI, so each one that test.yml runs has to read it before its first command (#646).
set -eu
cd "$(dirname "$0")/.."

if env -u GITHUB_ACTIONS bash tests/screens/keys.sh 2> /dev/null; then
  echo "tests/screens/keys.sh does not stop away from CI" >&2
  exit 1
fi
for script in $(grep -oE 'tests/screens/[a-z-]+\.sh' .github/workflows/test.yml | sort -u); do
  first="$(grep -vE '^(#.*|set -[a-z o]+|export UPAA_NO_UPDATE_CHECK=1)?$' "$script" | head -n 1)"
  [ "$first" = '. "$(dirname "$0")/keys.sh"' ] || { echo "$script does this before it reads keys.sh: $first" >&2; exit 1; }
done
echo "tests/screens-only-on-ci.sh: passed"
