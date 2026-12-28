#!/bin/bash
# TEMPORARY: the first text of composing.sh again and again, with the input method started cold, and what it says of its own
# exception, in rounds that pass too (#687). $1 seconds.
set -uo pipefail
csrutil status
sudo mkdir -p /Library/Preferences/Logging
sudo defaults write /Library/Preferences/Logging/com.apple.system.logging Enable-Private-Data -bool true
sudo pkill -KILL logd; sleep 2
UPAA_VERSION=v1.25.0 UPAA_APP_DIR="$PWD/build" UPAA_BIN_DIR="$PWD/build/bin" sh install.sh | tail -1
mkdir -p build/screenshots logs /tmp/bin
swiftc -o /tmp/bin/input tests/screens/input-source.swift
swiftc -o /tmp/bin/frames tests/screens/window-frames.swift
sed -e 's|^swiftc -o "$work/input".*|cp /tmp/bin/input "$work/input"|' -e 's|^swiftc -o "$work/frames".*|cp /tmp/bin/frames "$work/frames"|' \
  -e 's|^bash tests/screens/shoot.sh.*|sleep 1|' -e "s|^press 'key code 104'|eval \"\${COLD:-}\"; &|" \
  -e 's#^reached entered entered || .*#reached entered entered || stop "LOST"#' \
  -e 's|^echo "ok: composed $(cat "$work/entered")"|&; exit 0|' tests/screens/composing.sh > tests/screens/exc-cut.sh
diff tests/screens/composing.sh tests/screens/exc-cut.sh
n=0
one() {
  n=$((n + 1)); local kind="$1" busy=() began=$SECONDS from; from="$(date '+%Y-%m-%d %H:%M:%S')"
  case "$kind" in
    first) COLD= ;;
    warm) COLD='pkill -KILL JapaneseIM || true' ;;
    cold) COLD='pkill -KILL JapaneseIM || true; sudo purge' ;;
    busy) COLD='pkill -KILL JapaneseIM || true; sudo purge'; for _ in $(seq "$(sysctl -n hw.ncpu)"); do yes > /dev/null & busy+=($!); done ;;
  esac
  export COLD
  bash tests/screens/exc-cut.sh build/screenshots > "logs/$n.out" 2>&1
  [ "${#busy[@]}" = 0 ] || kill "${busy[@]}"
  sudo log show --start "$from" --style compact --predicate 'process BEGINSWITH "JapaneseIM"' > "logs/$n.log" 2> /dev/null
  echo "EXC $n $kind $((SECONDS - began))s $(grep -E '^ok|LOST|^the |^a |^Japanese|^not' "logs/$n.out" | cut -c1-80 | tr '\n' ';') exceptions=$(grep -c 'exception in' "logs/$n.log") times=$(grep -o 'with time [0-9.]*' "logs/$n.log" | cut -c11- | tr '\n' ' ')"
  if grep -q 'exception in' "logs/$n.log"; then
    shown=$((${shown:-0} + 1))
    [ "$shown" -gt 4 ] || grep -A60 'exception in' "logs/$n.log" | cut -c1-300 | head -80 | sed "s/^/MSG $n /"
  fi
}
one first
while [ "$SECONDS" -lt "$1" ]; do for kind in cold busy warm; do one "$kind"; done; done
echo 'EXC end'
