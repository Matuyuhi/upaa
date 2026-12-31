#!/bin/sh
# Temporary: runs probe.swift as an English and a Japanese app, and has macOS clean up its temporary folder.
[ -n "$CI" ] || exit 1
app="$RUNNER_TEMP/Probe.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources/ja.lproj" "$app/Resources/en.lproj"
printf '"a" = "b";\n' | tee "$app/Resources/ja.lproj/Localizable.strings" > "$app/Resources/en.lproj/Localizable.strings"
plutil -create xml1 "$app/Info.plist"
for pair in CFBundleIdentifier=test.probe CFBundleExecutable=Probe CFBundlePackageType=APPL CFBundleDevelopmentRegion=en; do
  plutil -insert "${pair%%=*}" -string "${pair#*=}" "$app/Info.plist"
done
swiftc tests/probe.swift -o "$app/MacOS/Probe"
"$app/MacOS/Probe" views -AppleLanguages '(en)'
"$app/MacOS/Probe" -AppleLanguages '(ja)'

python3 - "$TMPDIR" <<'PY'
import socket, sys, os
os.chdir(sys.argv[1])
s = socket.socket(socket.AF_UNIX); s.bind("probe.sock"); s.close(); open("probe.txt", "w").close()
PY
touch -t 202601010000 "$TMPDIR/probe.sock" "$TMPDIR/probe.txt"
echo "$TMPDIR"; ls -lU "$TMPDIR"/probe.*
perl -e 'alarm 30; exec @ARGV' sudo CLEAN_FILES_OLDER_THAN_DAYS=3 /usr/libexec/dirhelper -cleanTemporaryItems
echo "dirhelper: $?"; sleep 3; ls -lU "$TMPDIR"/probe.*
