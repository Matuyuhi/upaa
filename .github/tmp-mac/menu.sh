cd "$RUNNER_TEMP" || exit 1
swiftc -O -o probe "$GITHUB_WORKSPACE/.github/tmp-mac/menu.swift" || exit 1
eval "$(sed -n '/^place() {/,/^}/p' "$GITHUB_WORKSPACE/tests/screens/keys.sh")"
./probe & pid=$!
process="(first process whose unix id is $pid)"
echo "before: $(place AXMenuItem title 'Corner title')"
for what in title name; do for item in 'Corner title' 'Corner both' 'Below title' 'Below label'; do
  for i in 1 2 3; do at="$(place AXMenuItem "$what" "$item")" && break; sleep 1; done; echo "$what $item: $at"
done; done
osascript -e "tell application \"System Events\" to get title of UI elements of (first UI element of window 1 of $process whose role is \"AXMenu\")" 2>&1
osascript -e 'tell application "System Events" to key code 53'; sleep 1; echo "after: $(place AXMenuItem title 'Corner title')"; kill $pid 2>/dev/null; true
