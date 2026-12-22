# The header while Claude Code waits, in the released app and in this branch's: how wide each part is, and its picture.
TOOLS="ax art"; . .github/tmp-mac/lib.sh
login /bin/bash
xcrun -sdk macosx metal --version > /dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain | tail -1
brew install minisign > /dev/null 2>&1; sh scripts/fetch-ghostty-vt.sh | tail -1; sh scripts/fetch-zig.sh | tail -1
PATH="$PWD/vendor/zig:$PATH" CONFIG=release sh scripts/build-app.sh > "$W/build.log" 2>&1 || { tail -30 "$W/build.log"; exit 1; }
repo="$HOME/work/upaa-check"; git init -q -b main "$repo"; git -C "$repo" -c user.name=ci -c user.email=ci@localhost commit -q --allow-empty -m base
msg="$(printf 'approve Bash: zig build test --summary all && sh scripts/build-app.sh && open build/upaa.app' | base64)"
released="$APP"
for app in "$released" "$PWD/build/upaa.app"; do
  APP="$app"; defaults delete com.matuyuhi.upaa 2>/dev/null
  echo "=== $app"; start
  printf '%s\n' "cd $repo; clear; printf '\\033]0;Claude Code\\a'" 'sleep 4' "printf '\\033]7501;state=blocked:kind=permission:app=claude-code:msg=$msg\\a'" 'sleep 600' > "$W/ask.sh"
  type_ "cd $repo"; enter; sleep 4; type_ "sh $W/ask.sh"; enter; sleep 3
  for step in "not waiting" "waiting"; do
    echo "--- $step"; "$W/bin/ax" dump "$pid" | grep -E "AXWindow|^[0-9] AXToolbar" ; "$W/bin/ax" dump "$pid" | sed -n '/AXToolbar/,$p' | grep StaticText
    screencapture -x -o -l "$id" "$W/h.png"; "$W/bin/art" "$W/h.png" 232 12 440 30
    sleep 4
  done
  stop
done
