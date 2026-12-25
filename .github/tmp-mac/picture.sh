#!/bin/bash
# TEMPORARY: the picture of the run that failed beside the one that passed (#687).
for id in 17826531658 17827905009; do
  mkdir -p "a$id"; curl -fsSL -H "Authorization: Bearer $GH_TOKEN" -o a.zip "https://api.github.com/repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip"
  unzip -q -o a.zip -d "a$id"
done
swift .github/tmp-mac/differ.swift "$(find a17826531658 -name composing.png)" "$(find a17827905009 -name composing.png)" | sed 's/^/PICTURE /'
