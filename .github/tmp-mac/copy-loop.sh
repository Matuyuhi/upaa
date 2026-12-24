#!/bin/bash
# TEMPORARY: without upaa, whether a file that a script copies is on the clipboard once the script has ended.
work="$(mktemp -d)"
swiftc -O -o "$work/kinds" .github/tmp-mac/kinds.swift
file="$work/two words.png"
cp tests/snapshots/styles.png "$file"
now() { osascript -e "set the clipboard to POSIX file \"$file\""; }
appkit() {
  osascript -e 'use framework "AppKit"' -e "set board to current application's NSPasteboard's generalPasteboard()" -e "board's clearContents()" \
    -e "board's writeObjects:{current application's NSURL's fileURLWithPath:\"$file\"}" > /dev/null
}
image() { osascript -e "set the clipboard to (read POSIX file \"$file\" as «class PNGf»)"; }
appkit; echo "KINDS appkit $("$work/kinds")"
now; echo "KINDS now $("$work/kinds")"
for round in $(seq 400); do
  for way in now appkit image; do
    printf 'words %s' "$round" | pbcopy
    "$way"
    seen="$("$work/kinds")"
    wanted='two words.png'; [ "$way" != image ] || wanted=public.png
    if [[ "$seen" = *"$wanted"* ]]; then echo "COPY $way there"; else echo "COPY $way MISSING $seen"; sleep 1; echo "LATER $way $("$work/kinds")"; fi
  done
  [ "$SECONDS" -lt 780 ] || break
done
