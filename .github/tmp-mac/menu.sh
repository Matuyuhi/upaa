cd "$GITHUB_WORKSPACE" || exit 1
mkdir -p build/shots "$RUNNER_TEMP/zip"; export WINDOW_PLACE='60, 60'
swiftc -O -o "$RUNNER_TEMP/ax" .github/tmp-mac/ax.swift 2>&1 | grep error
curl -fsSL -o "$RUNNER_TEMP/u.zip" "$(curl -fsSL https://api.github.com/repos/Matuyuhi/upaa/releases/tags/v1.26.0 | sed -n 's/.*"browser_download_url": "\(.*\.zip\)"/\1/p' | head -1)" || echo 'no download'
ditto -x -k "$RUNNER_TEMP/u.zip" "$RUNNER_TEMP/zip"; ditto "$(find "$RUNNER_TEMP/zip" -maxdepth 2 -name upaa.app)" build/upaa.app
bash tests/screens/prepare.sh build/shots unit > /dev/null 2>&1
python3 - <<'P'
p='tests/screens/give-output-to-claude.sh'
s=open(p).read()
s=s.replace('picture() {','picture() { return 0; ',1)
i=s.index('shoot "$pictures/output-menu.png"'); j=s.index('\n',i)
s=s[:i]+'''sleep 2
echo "PROBE script: $(events "get title of UI elements of (first UI element of window 1 of $process whose role is \\"AXMenu\\")" 2>&1)"
"$RUNNER_TEMP/ax" dump "$pid" | grep -n "AXMenu\\|AXSplitGroup\\|AXTextArea" | cut -c1-200 | sed 's/^/PROBE /\''''+s[j:]
open('tests/screens/probe.sh','w').write(s)
P
bash -n tests/screens/probe.sh; bash tests/screens/probe.sh build/shots 2>&1 | tail -30
