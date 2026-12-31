#!/bin/bash
# TEMPORARY: what a program gets from the keys while something is composed, and from accents and other languages, old and new.
set -uo pipefail
for kind in accents bytes; do
  for app in old new; do bash ".github/tmp-mac/$kind.sh" "$app" 2>&1 | grep -E '^ACCENT|^BYTES|^NOT|^not so' > "/tmp/$kind-$app.txt"; done
  echo "SAME $kind: $(wc -l < "/tmp/$kind-old.txt") and $(wc -l < "/tmp/$kind-new.txt") lines, differences:"
  diff "/tmp/$kind-old.txt" "/tmp/$kind-new.txt" | sed 's/^/SAME   /'
  sed "s/^/GOT /" "/tmp/$kind-new.txt"
done
