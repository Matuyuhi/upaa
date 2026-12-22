# Shared by the checks: builds the tools, fetches the released app, starts it.
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/w"; mkdir -p "$W/bin" "$W/config/upaa" "$W/zsh"; export T W
for tool in $TOOLS window; do swiftc -O -o "$W/bin/$tool" "$T/$tool.swift" 2>&1 | grep -E "error" || true; done
gh release download v1.12.0 -R Matuyuhi/upaa --skip-existing -p '*.zip' -D "$W/zip"
ditto -x -k "$W"/zip/*.zip "$W/app"
APP="$(find "$W/app" -maxdepth 2 -name upaa.app)"; echo "app: $APP"
: > "$W/zsh/.zshrc"; : > "$W/config/upaa/config"
export UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$W/config" ZDOTDIR="$W/zsh"
login() { sudo dscl . -create "/Users/$USER" UserShell "$1"; export SHELL="$1"; }
now() { python3 -c 'import time;print("%.2f"%(time.time()%1000))'; }
ev() { osascript -e "tell application \"System Events\" to $1" > /dev/null || echo "could not: $1"; }
start() { "$APP/Contents/MacOS/upaa" -AppleLanguages "(${LANGUAGE_CODE:-en})" & pid=$!; id="$("$W/bin/window" "$pid")" || { echo "no window"; exit 1; }; sleep 1; ev "set frontmost of (first process whose unix id is $pid) to true"; }
menu() { ev "tell (first process whose unix id is $pid) to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1"; }
type_() { ev "keystroke \"$1\""; }
enter() { ev 'key code 36'; }
say() { echo "$(now) == $*"; }
stop() { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null || true; }
# A stand-in Claude Code that idles, and sessions from last time to open again.
stand_in() {
  mkdir -p "$W/claude/sessions" "$W/repo"
  printf '%s\n' '#!/bin/sh' 'for id; do :; done' "echo \"{\\\"status\\\":\\\"idle\\\",\\\"sessionId\\\":\\\"\$id\\\",\\\"cwd\\\":\\\"\$PWD\\\"}\" > \"$W/claude/sessions/\$\$.json\"" 'clear' 'echo "stand-in $id"' 'exec sleep 600' > "$W/bin/claude"
  chmod +x "$W/bin/claude"; export PATH="$W/bin:$PATH" CLAUDE_CONFIG_DIR="$W/claude"
}
