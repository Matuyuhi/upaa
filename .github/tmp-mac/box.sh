#!/bin/bash
# The question box over a pane, with VoiceOver: whether it still gets to the field and the buttons.
. .github/tmp-mac/setup-vo.sh
mkdir -p build/box
line="$(grep -n "^reached field || stop 'no box for the passphrase'" tests/screens/ssh-question.sh | cut -d: -f1)"
head -n "$line" tests/screens/ssh-question.sh | sed 's/^\. .*keys.sh"$/. tests\/screens\/keys.sh/; s/set -euo pipefail//' > .github/tmp-mac/box-part.sh
cat >> .github/tmp-mac/box-part.sh <<'SH'
. .github/tmp-mac/functions.sh
echo "== the box is up"; heard; under; walk 8
echo "== back"; for _ in 1 2 3 4 5 6 7 8 9 10; do vo 'tell vo cursor to move left' > /dev/null; under; done
SH
sed -n '/^vo()/p; /^one()/p; /^heard()/p; /^under()/p; /^walk()/p' .github/tmp-mac/setup-vo.sh > .github/tmp-mac/functions.sh
for trial in released new; do
  echo "######## $trial"; export UPAA_AX=$trial
  if [ $trial = released ]; then mv build/upaa.app build/new.app; gh release download v1.21.0 -R "$GITHUB_REPOSITORY" -p '*.zip' -D build/zip; ditto -x -k build/zip/*.zip build/rel; ditto build/rel/upaa.app build/upaa.app; fi
  bash .github/tmp-mac/box-part.sh build/box
  if [ $trial = released ]; then rm -rf build/upaa.app; mv build/new.app build/upaa.app; fi
done
exit 0
