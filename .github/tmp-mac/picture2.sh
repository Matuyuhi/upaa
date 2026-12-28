#!/bin/bash
# TEMPORARY: the picture of the second run that failed beside its second try, which passed (#687).
for id in 18027553348 18028950567; do
  mkdir -p "a$id"; curl -fsSL -H "Authorization: Bearer $GH_TOKEN" -o a.zip "https://api.github.com/repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip"
  unzip -q -o a.zip -d "a$id"
done
bad="$(find a18027553348 -name composing.png)" good="$(find a18028950567 -name composing.png)"
for f in "$bad" "$good"; do echo "PICTURE == $f"; swift .github/tmp-mac/ocr.swift "$f" | sed 's/^/PICTURE /'; done
swift .github/tmp-mac/differ.swift "$bad" "$good" | sed 's/^/PICTURE /' | head -120
