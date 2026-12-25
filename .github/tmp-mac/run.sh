set -x
s=tests/screens/open-file-at-line.sh
sed -i '' 's|^stop() { |stop() { swift .github/tmp-mac/diag.swift; swift tests/screens/bounds.swift "$pid"; ls -la "$editor/.."; open -a "$editor" "zed://file/direct:1"; sleep 3; echo "opened: $(cat "$work/opened")"; "$app/Contents/Resources/bin/upaa" --version; screencapture -x /tmp/failed.png; sips -Z 900 -s format jpeg -s formatOptions 45 /tmp/failed.png --out /tmp/failed.jpg >/dev/null; echo "JPG-BEGIN"; base64 -i /tmp/failed.jpg \| fold -w 1000; echo "JPG-END"; |' $s
bash tests/screens/prepare.sh build/screenshots screens
bash $s build/screenshots
