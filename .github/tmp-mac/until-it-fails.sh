#!/bin/bash
# TEMPORARY: composing.sh without its picture, until it failed twice or 9 minutes are over.
sed 's/^bash tests\/screens\/shoot.sh .*/:/' tests/screens/composing.sh > tests/screens/composing-tmp.sh
mkdir -p shots
failed=0 n=0
while [ "$SECONDS" -lt 540 ] && [ "$failed" -lt 2 ]; do
  n=$((n + 1)); echo "##### $n"
  if bash tests/screens/composing-tmp.sh shots; then echo "PASSED $n"; else failed=$((failed + 1)); echo "FAILED $n"; fi
done
echo "TOTAL failed $failed of $n"
