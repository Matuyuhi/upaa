#!/bin/bash
# TEMPORARY: composing.sh until it failed twice or $1 seconds are over.
mkdir -p shots
failed=0 n=0
while [ "$SECONDS" -lt "$1" ] && [ "$failed" -lt 2 ]; do
  n=$((n + 1)); echo "##### $n"
  if bash tests/screens/composing.sh shots; then echo "PASSED $n"; else failed=$((failed + 1)); echo "FAILED $n"; fi
done
echo "TOTAL failed $failed of $n"
