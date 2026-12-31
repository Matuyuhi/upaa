# Whether so many open tabs have their screens on the disk, one of them with this text. They are written every 30 seconds,
# so it takes more than one wait. A file has another name than its tab's ID until it is whole and in its place: upaa killed
# before that has not kept it, and the next launch deletes it (#798).
screens_kept() {
  local files
  files="$(cd "$closed" 2>/dev/null && for file in *; do ! grep -qsF "\"id\":\"$file\"" "$file" || echo "$file"; done)"
  [ "$(grep -c . <<< "$files")" = "$1" ] && (cd "$closed" && grep -qF "$2" $files)
}
