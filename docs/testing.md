# Testing

How upaa's tests are designed. The reasons and the order in which missing tests are added are in #407.

## Layers

Check a thing in the lowest layer that can catch it, and do not check it again in a higher one.

| Layer | Checks | Does not check |
|---|---|---|
| 1. Zig unit tests (`tests/zig/`) | Terminal state, reading and writing the config, key mapping, building cells, starting and ending the shell | How it looks, how Swift calls it |
| 2. C boundary (`tests/zig/`, through `upaa_core.h`) | Layout and size of the structs, enum values, functions given empty, largest and cut-off input | What layer 1 already checked |
| 3. Swift unit tests (`tests/swift/`) | Decisions and conversions: reading text and JSON, the order and selection of tabs, choosing a state, permissions, VoiceOver text | AppKit itself, how it looks, the middle of an animation |
| 4. Screens (`tests/fixtures/*.vt`) | One drawn frame: text, colors, cursor, underlines | Operating the app, window parts |
| 5. The app on the CI Mac (`tests/screens/`, run by `screens` and the end of `unit` in `.github/workflows/test.yml`) | That the parts are connected: launch, menus and keys, windows opening and closing, the state macOS was told | Each case of a decision (layer 3) |
| `tests/*.py`, `tests/*.sh` | What no build catches between files (`localized-strings.py`), and the scripts and commands around the app | What a unit test can reach |

## What one test covers

- One behavior seen from outside, not one function or one screen: "a closed tab opens again at its old place" is one test.
- Its name alone says what broke. Several assertions about the same behavior are one test.
- Many inputs to the same rule are one test with a table, not one test each.
- Try both ends of a range and one past each, empty, one, and the limit. For anything from outside (the config, escape sequences, files, sockets, JSON, git's output), also try broken input and input that is cut off.
- A function only used inside is not tested directly. When it is too involved to reach from outside, move it into a type of its own, away from the screen or the network, and test that.
- In layer 5, one test for each feature: the path used most.
- No tests for constants, lines that only pass a value on, AppKit's or libghostty-vt's own behavior, spacing and color values, or wording.
- There is no coverage target.

## Files and names

- Tests are in files of their own, one for each type: `tests/swift/<Type>Tests.swift` and `tests/zig/<Type>Tests.zig`. When a type has too many for one file, split by what they check: `<Type><What>Tests`.
- `zig build test` runs the files listed in `tests/zig/all.zig`; `scripts/test.sh` fails when one is not listed. SwiftPM finds the Swift ones by itself.
- Zig tests see the core as the module `core`, through what is `pub` in `core/src/root.zig`. None are beside the code in `core/src/`, where they would not run.
- The name is a sentence about the behavior, in English (in Swift, a camel-case one), with the issue number for a bug: `test "a new tab's command ends (#387)"`.
- A helper more than one test file needs has a file of its own named after what it does, in the same folder. Look for an existing one first. A helper for one file stays in it.
- Short sample input goes in the test, long input in a folder of its own in `tests/fixtures/`, whose `*.vt` files are layer 4's screens.
- Nothing is added to the app only for a test: no launch option, branch or function. Letting the tests see what is already there is fine (removing `private` in Swift, adding `pub` in the Zig core): `pub` there is seen only inside the core, while what the app calls is `export fn`.

## Keeping tests stable

- What the code takes from outside (the time, a folder): pass it in as an argument, which the app passes too, without a default that only the app uses. Wait until something is true, with a limit, through one shared helper; do not sleep for a fixed time. In `tests/screens/` the helper is `reached` in `keys.sh`, with `absent` for something that must not be there, and a fixed wait that stays has a comment on why nothing can be asked. What asks macOS about the screen (`osascript`, `screencapture`, a Swift file) has a limit there through `limited`, past which the log says where it was and what it waited for.
- Animation: check only the state after it ends.
- Focus: before sending a key, check that the right window is in front. Failing to send it fails the test, except in the motion clips, where nothing is checked.
- Processes: run `/bin/sh` with a fixed script, and end it when the test ends. The real zsh and fish are only for the shell integration tests.
- The user's own data: never touch the real config, `~/.claude`, history or clipboard. Use a temporary folder for each test, and defaults and a pasteboard with their own names. The scripts in `tests/screens/` change the Mac they run on, so each that `test.yml` runs reads `keys.sh` first, which stops it away from CI.
- A test that sometimes fails is a bug: open an issue and fix the cause. Passing on a second run does not settle it.

## What a change needs

| Change | Tests |
|---|---|
| New feature | Layer 1 or 3 for each behavior. When it is on screen, one path or one picture in layer 5, the picture with a caption in the list of `screenshots-comment` (`test.yml`) |
| Bug fix | A test that fails first. Push the test alone, see it fail in CI (a draft runs no `screens`, so mark it ready for a test there), then push the fix, and link the failed run in the pull request. When there cannot be one, the pull request says why |
| Fix of a weakness that someone could use against the user | The test and the fix in the same push. The pull request says that it is one and not how to reproduce it, so that it is not public before the fix |
| Anything between Zig and Swift | Layer 2 |
| Drawing | Layer 4 |
| Reading something from outside | Layer 1 or 3, with broken and cut-off input |
| Tidying with the same behavior | None; the tests that are there pass unchanged. When none cover the code, add them first |

## Before asking for a check on the Mac

Go through these in order, and ask only when none can do it. The issue that asks says in a line why.

1. Take out the part that decides, and test it in layer 1 or 3.
2. Read the state on the CI Mac: accessibility values, `pmset`, `ioreg`.
3. Use a stand-in: a fake Claude Code, a temporary git repository, a local server.
4. A picture or a short clip from CI.

What is expected to remain: how VoiceOver sounds, what Ask Siri does with the selected text, sleeping on battery, and how something feels to use.
