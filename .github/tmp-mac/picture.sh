#!/bin/bash
# TEMPORARY: the picture of the run that failed beside the one that passed (#687).
for id in 17826531658 17827905009; do
  mkdir -p "a$id"; curl -fsSL -H "Authorization: Bearer $GH_TOKEN" -o a.zip "https://api.github.com/repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip"
  unzip -q -o a.zip -d "a$id"; f="$(find "a$id" -name composing.png)"
  echo "PICTURE $id $(md5 -q "$f")"; swift .github/tmp-mac/ocr.swift "$f" | sed "s/^/PICTURE $id /"
done
