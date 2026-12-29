#!/bin/bash
# TEMPORARY: whether composing.sh shows an exception of the input method whole (#687).
set -uo pipefail
awk --version
mkdir -p /tmp/f build/screenshots
clang -fobjc-arc -framework Foundation -dynamiclib -install_name /tmp/f/InputMethodKit -o /tmp/f/InputMethodKit .github/tmp-mac/say.m
clang -o /tmp/f/JapaneseIM-made .github/tmp-mac/main.c /tmp/f/InputMethodKit
work=/tmp/f
eval "$(sed -n '/^lines_shown=/,/^# Sends the process/p' tests/screens/composing.sh)"
try() {
  SECONDS=1; sleep 1; /tmp/f/JapaneseIM-made; sleep 4
  what_the_input_method_did > "/tmp/f/$1.out" 2>&1; echo "TRY $1: exit $?, $(wc -l < "/tmp/f/$1.out") lines of $(wc -l < /tmp/f/input-method.log), exception $(grep -c 'exception in' "/tmp/f/$1.out") reason $(grep -c 'attempt to insert nil' "/tmp/f/$1.out") private $(grep -c '<private>' "/tmp/f/$1.out") calls $(grep -cE '^\s+"?[0-9]+ ' "/tmp/f/$1.out") cut $(grep -c '<…>' "/tmp/f/$1.out")"
  sed "s/^/$1| /" "/tmp/f/$1.out" | cut -c1-200 | head -130
}
log_private_text; sleep 2
try private
sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Oversize-Messages -bool true
sudo pkill -KILL -x logd; sleep 2
try oversize
# The real thing: the text lost because the input method is ended while it composes.
UPAA_VERSION=v1.25.1 UPAA_APP_DIR="$PWD/build" UPAA_BIN_DIR="$PWD/build/bin" sh install.sh | tail -1
awk '{ print } /^compose$/ && !n { n = 1; print "sudo pkill -KILL JapaneseIM" }' tests/screens/composing.sh > tests/screens/lost.sh
bash tests/screens/lost.sh build/screenshots > /tmp/f/lost.out 2>&1; echo "LOST exit $?, $(wc -l < /tmp/f/lost.out) lines"
cut -c1-170 /tmp/f/lost.out | sed 's/^/L| /'
wc /tmp/f/lost.out
