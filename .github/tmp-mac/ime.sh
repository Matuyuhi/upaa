# TEMPORARY: what macOS's Japanese input gives an app while it converts, and how upaa shows it (#626).
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/w"; mkdir -p "$W/bin" "$W/config/upaa"
swiftc -O -o "$W/bin/ime-log" "$T/ime-log.swift" 2>&1 | grep error
swiftc -O -o "$W/bin/input" tests/screens/input-source.swift
sw_vers | tr '\n' ' '; echo
ev() { osascript -e "tell application \"System Events\" to $1" > /dev/null || echo "could not: $1"; }
code() { case $1 in a) echo 0;; s) echo 1;; d) echo 2;; f) echo 3;; h) echo 4;; g) echo 5;; z) echo 6;; b) echo 11;; c) echo 8;; j) echo 38;; w) echo 13;; e) echo 14;; r) echo 15;; y) echo 16;; t) echo 17;; o) echo 31;; u) echo 32;; i) echo 34;; k) echo 40;; n) echo 45;; m) echo 46;; esac; }
romaji() { local all=(); for ((n = 0; n < ${#1}; n++)); do all+=(-e "key code $(code "${1:n:1}")" -e 'delay 0.03'); done; osascript -e 'tell application "System Events"' "${all[@]}" -e 'end tell'; }
for valid in underline none; do
  echo "=== log, valid attributes: $valid"
  "$W/bin/input" com.apple.keylayout.US
  "$W/bin/ime-log" $valid > "$W/log-$valid" & log=$!
  sleep 2; ev "set frontmost of (first process whose unix id is $log) to true"
  "$W/bin/input" com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
  romaji hozonshitaatoniichiranhemodoranaifuguaiwonaoshite; sleep 1
  for k in 49 49 124 124 123 49 36; do ev "key code $k"; sleep 1; done
  romaji kana; ev 'key code 49'; sleep 1; ev 'key code 123'; sleep 1; ev 'key code 53'; sleep 1; ev 'key code 123'; sleep 1; ev 'key code 36'; sleep 1
  kill $log; tail -c 9000 "$W/log-$valid"
done
