#!/bin/bash
# TEMPORARY: the first half of composing.sh with a Japanese input that just started and nothing of it in memory, $1 seconds
# long; with load, while all processors are busy.
n=0 failed=0
if [ "${2:-}" = load ]; then for _ in $(seq "$(sysctl -n hw.ncpu)"); do (while :; do :; done) & done; fi
while [ "$SECONDS" -lt "$1" ]; do
  n=$((n + 1))
  pkill -KILL JapaneseIM; sudo purge
  if FIRST_ONLY=1 bash .github/tmp-mac/with-key.sh shots > /tmp/round.txt 2>&1; then result=passed; else result=FAILED; failed=$((failed + 1)); fi
  own="$(awk '/EV .* marked/{m = 1} m && /insert " "/' /tmp/round.txt | wc -l | tr -d ' ')"
  key="$(awk '/## before Control-J/{m = 1} m && /key 38/' /tmp/round.txt | wc -l | tr -d ' ')"
  echo "COLD $n $result, Spaces from macOS: $own, Control-J in keyDown: $key, $(grep -E '^ok:|STOPPED' /tmp/round.txt | head -1)"
  if [ "$result" = FAILED ] || [ "$own" != 0 ] || [ "$n" = 1 ]; then grep -E '^EV|^ok:|not so|STOPPED|FILE' /tmp/round.txt | awk '/EV .* marked/{m = 1} m' | head -120 | sed "s/^/LOG $n /"; fi
done
echo "COLD failed $failed of $n"
kill $(jobs -p) 2>/dev/null
