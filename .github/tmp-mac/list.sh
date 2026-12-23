#!/bin/bash
T="$PWD/.github/tmp-mac"; W="$RUNNER_TEMP/list"; mkdir -p "$W"; A=Sources/UpaaKit/App
swiftc -O -swift-version 5 -o "$W/app" "$T/main.swift" $A/ListSheet.swift $A/BlueRow.swift $A/NSTableView+MoveSelection.swift "$A/NSButton+EscapeKey.swift" 2>&1 | grep -E "error" ; [ -x "$W/app" ] || exit 1
swiftc -O -o "$W/click" "$T/click.swift"
ev() { osascript -e "tell application \"System Events\" to $1" > /dev/null || echo "could not: $1"; sleep "${2:-0.8}"; }
say() { echo "== $*"; }
for variant in none single table; do
  say "######## $variant"; "$W/app" $variant & pid=$!; p="(first process whose unix id is $pid)"; sleep 2; ev "set frontmost of $p to true"
  say "Page Down twice"; ev 'key code 121'; ev 'key code 121'
  say "Page Up"; ev 'key code 116'
  say "End"; ev 'key code 119'
  say "Home"; ev 'key code 115'
  if [ $variant != table ]; then
    say "scrollView.pageDown"; ev 'keystroke "1" using command down'; ev 'key code 115'
    say "table.tryToPerform(scrollPageDown)"; ev 'keystroke "2" using command down'; ev 'key code 115'
    say "scrollView.scrollPageDown"; ev 'keystroke "3" using command down'; ev 'key code 115'
  fi
  say "a click on row 4, Page Down, Home, Down, then type web"
  at="$(osascript -e "tell application \"System Events\" to get position of row 4 of table 1 of scroll area 1 of sheet 1 of window 1 of $p")"; echo "row 4 at $at"
  IFS=', ' read -r x y <<< "$at"; "$W/click" $((x + 60)) $((y + 11)); sleep 1
  ev 'key code 121'; ev 'key code 115'; ev 'key code 125'; ev 'keystroke "web"'
  say "a double click on row 2"; IFS=', ' read -r x y <<< "$(osascript -e "tell application \"System Events\" to get position of row 2 of table 1 of scroll area 1 of sheet 1 of window 1 of $p")"
  swift -e "import CoreGraphics; import Foundation; let p = CGPoint(x: $((x + 60)), y: $((y + 11))); for n in 1...2 { for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!; e.setIntegerValueField(.mouseEventClickState, value: Int64(n)); e.post(tap: .cghidEventTap); usleep(40000) } }"; sleep 1
  kill $pid; wait $pid 2>/dev/null
done
