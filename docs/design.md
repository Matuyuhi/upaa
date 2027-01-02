# Design

What upaa looks like, and where each choice is recorded. The owner decides the look. This file is the one place that says what was decided, so that code, reviews and CI's pictures are held against the same thing.

## How to use this file

- A look is decided when it has a record: an issue or pull request where the owner chose it, named here. The newest record wins.
- The base is the A3 spec, issue #22 (`gh issue view 22`), approved on 2026-11-27. "What replaced A3" below lists the parts of it that no longer hold.
- The M5 mockup (tabs, splits and search) is approved too (#188). It is not in the repository, so its values are under "M5" below.
- The two mockups were drawn before the app, and #22 says its numbers are to be adjusted on the real Mac. A new part takes its sizes from them. Where they differ from each other, or the app differs from them, and no record says why, nothing is decided: it goes to #818 for the owner, and neither the app nor this file is changed to match.
- A pull request that adds a part people see, or changes a look decided here (a size, color, place, wording or how a state shows), changes this file in the same pull request, and names the record. A fix that brings the app back to this file changes nothing here. A look this file does not cover follows "Principles", and is built after the owner chose from pictures (PNG).
- A difference between the app and "Principles", "Colors", "What replaced A3" or "Choices" with no record is drift. Fix the app or ask the owner. Do not change this file to match the app.
- When a pull request changes a screen on CI's Mac, Claude holds the changed pictures against this file (`.github/design-review.md`).
- The values are named constants in the code (`Chrome` for shared ones). This file gives a constant's name where there is one; the number is written in one place, the code, except for the tables below that a mockup gave.
- What is not settled is not written here: it is in #818.
- The lists were made on 2027-01-02 from the issues and pull requests that record a choice. A choice found missing is added with its record.

## Principles

| Rule | Record |
|---|---|
| Liquid Glass is for the control layer only: buttons, toolbars and bars that float over the terminal. No glass inside glass. | `.github/review.md`, #157 |
| No buttons with text on Liquid Glass. Symbols there, with the name in the tooltip; a count goes in a heading, not on the button. | #90, #138, #187, #350 |
| The tab panel is not a glass layer, so a row of tool buttons is allowed on it, symbols only, as in Xcode's navigator. | #157 |
| Where neither mockup covers a screen, follow what macOS does as standard, and make a design first. | #119 |
| The window's ground is a base color with three soft spots (`Backdrop`). `background-opacity` fades the whole window and `background-gradient` the spots; the default opacity is 0.99. | #143 |

## Colors

A3, section 7, and M5 use the same tokens. The values are the mockups'.

| Token | Light | Dark | In the code | Use |
|---|---|---|---|---|
| `glass` | rgba(255,255,255,0.50) | rgba(60,60,67,0.45) | `TabList.glass` | The tab panel's card |
| `spec` | rgba(255,255,255,0.95) | rgba(255,255,255,0.35) | `TabList.spec` | The light along a card's top edge |
| `pill` | black 7% (#188; the mockups' white 85% is lost on the light card) | rgba(255,255,255,0.14) | `Chrome.pill` | The selected tab, file and row |
| `line` | rgba(0,0,0,0.12) | rgba(255,255,255,0.14) | `Chrome.line`, `Chrome.lineWidth` (0.5) | Lines between parts, and the card's rim (#192) |
| `sub` | rgba(60,60,67,0.72) | rgba(235,235,245,0.6) | | Notes and labels |
| `accent` | #0a64d6 | #0a84ff | `Chrome.running` | CI that is running |
| `orange` | #c45500 | #ff9f0a | `Chrome.warning` | Claude Code waiting for the user, a bell, a problem in the config |
| `green`, `red` | #1a7f1a, #b31d28 | #7ccf7c, #ff7b72 | `Chrome.added`, `Chrome.removed` | The + and - of a diff line (#74) |
| `add`, `del` | rgba(46,160,67,0.14), rgba(248,81,73,0.13) | rgba(46,160,67,0.22), rgba(248,81,73,0.20) | `Chrome.addedLine`, `Chrome.removedLine` | The ground of a diff line (#74) |
| `text` | #1d1d1f | #f2f2f7 | `core/src/config/Theme.zig` | The terminal's text |
| terminal palette (green, yellow, blue, magenta) | #1a7f1a, #8a6a00, #0a49c9, #9b2393 | #7ccf7c, #e5c07b, #6aa8ff, #d79be0 | `core/src/config/Theme.zig` | The default theme (M5) |
| window's spots | #a5c8ff, #d0bfff, #99e9f2 on #eef1f6 | #3b5bdb, #7048e8, #0b7285 on #111827 | `Backdrop` | The ground behind everything |

Text outside the terminal is 11 (labels and notes), 12 (buttons and file names) and 13 (tab names): `Chrome.smallText`, `Chrome.text`, `Chrome.largeText` (A3, section 1).

## M5

The mockup's own values, in points. Like A3's, they were drawn before the app and are adjusted by the records below. A row marked "not decided" differs from A3 with no record of which to follow: it decides nothing, and #818 has it.

| Part | Values |
|---|---|
| Tab panel | A card 224 wide, radius 16, `glass`, with `spec` along its top, a 0.5 rim and a shadow (0 6 20, black 10%) |
| Its heading | "Tabs" 11 / weight 600 / `sub`, padding 6 14 4, and a + button 22 square |
| A tab's row | Padding 7 and 10, radius 10, rows 2 apart. The name 13 (600 when selected), under it a line in mono 11 `sub`. A dot 6 wide in `accent` for output not seen yet (its color is not decided: the app uses the Mac's accent color) |
| Its row of tools | A 0.5 `line` above, padding 8, buttons 32 square with radius 9 and symbols 16; the open one on `pill` |
| Header | 44 high: the name 13 / 600, "›", the path in mono 12 `sub`, the branch in a capsule (mono 11, padding 1 and 8) |
| Toolbar | One glass capsule, padding 3, buttons 2 apart: symbol buttons 30 square; the one that is on has `pill` |
| Terminal | Padding 6 and 12 (not decided: A3 has 6 and 10, and the app keeps more room at the window's round corners) |
| Split | A line 1 wide in `line`, 6 short of the top and bottom. The pane not typed into is faded (how much is not decided) |
| Find bar | A glass capsule at the bottom center, 14 from the bottom, padding 5: a field 220 by 30 on `pill` with text 13 and the count in 11 `sub`, then previous, next and close, 30 square each. A hit has a yellow ground (rgba(255,214,10,0.45), dark 0.35), the current one #ffd60a with black text; both radius 3 |
| Right panel | A card 340 wide (not decided: A3 has 316 beside the terminal), radius 16: a heading in 11 / 600 / `sub` with a close button 22 square, the files as capsule chips (mono 11, padding 3 and 10), and the diff in a box (radius 10, mono 11.5 on lines 17 high) |
| Footer | 26 high, padding 0 and 12 (not decided: A3 has 6, and the app lines it up with the terminal's text), text 11 `sub`, parts 14 apart |

## What replaced A3

| A3 (#22) | Now | Record |
|---|---|---|
| Section 2: tab panel 212 wide; the selected tab on a white pill with a highlight and a shadow | M5's card, 8 in from the window's edges (232 in all, `Chrome.tabPanelWidth`), rows 44 high; the selected tab on the gray `pill`, with no highlight or shadow | #188 (option 1), #190 |
| Section 2: "⌘1〜4 で切り替え" at the panel's bottom | M5's row of tools: the usage gauge and Settings. With usage off, the row is gone | #156, #157 (option 3), #168, #327 |
| Section 4: "Changes N", "Links N" and "Shell" as text buttons | Symbols in one glass capsule, the shown view's filled, the counts in the panel's headings | #90, #92 |
| Section 4: both buttons shown while the panel is hidden | One button with a menu while it is hidden | #149, #150 |
| Section 5: files as rows with +N and −N | Files as chips that wrap, with no counts, and a close button in the heading | #120, #87 |
| Section 5: the heading "Claude が変えたファイル" | "Changes · <branch>", with the count | #83, #92 |
| Section 5: links grouped by service, "repository · time" on the second line | Grouped by host, with a sheet before a host is first opened; a pull request's second line is its number, CI and review | #254, #490, #532 |
| Section 7: the cursor in `cursor` (#7f7f7f, dark #a0a0a8) | The cursor follows the program's shape and color, and is drawn in the text's color otherwise | #313 |
| Section 9: whether the choice between tabs at the side and along the top becomes a setting | ⌘B switches, and the layout is remembered with no setting; the header is one line, "name › place" and the branch | #13 (option 1), #183 (option A), #213 |

## Choices

Each was chosen by the owner from options, most of them from pictures. The issue or pull request has the details.

Tab panel and tabs
- Tool buttons on the tab panel: a new Claude tab beside +, Settings beside the usage gauge, symbols only (#157, #185). The row of tools stays 48 high with buttons of 32 (#168).
- The card's rim stays black 12% at 0.5 in light mode (#192).
- A tab's color: a light tint behind the tab, stronger on the selected one, from Finder's seven colors (#302, #303).
- Tabs along the top narrow to about four letters, then scroll with faded ends and the selected one in view (#293, #322). Through a resize they follow the selected tab only if it was in view (#330).
- A dragged row lifts as an opaque pill with a shadow and follows the pointer (#46, #322).
- A bell: an orange bell where the dot goes, not on the tab in view (#270, #285).
- A program's notification: the mascot says it for the tab in view; other tabs get the mark and its words. With the mascot off, the tab in view keeps the mark and the words until a key is pressed. Progress is a thin line along the tab's bottom, red when it failed (#314, #338).
- A session being opened again: its tab is listed at once, faded, with a spinner (#382, #385).
- While Claude Code waits for the user: an orange dot beside the tab's name, on the selected tab too, told from the blue dot of output not seen by its color; along the top as well (#233, option 3; newer than #154, which had taken the state dots away).
- The number of tabs waiting for the user beside the list's heading, hidden at 0 (#488, #494).
- A blue dot for a Claude Code that finished, also on the selected tab of a window behind (#514).
- Tabs in two or more repositories get a heading for each, and a thin line between them along the top (#489, #499).
- A tab shows its program's name as it was typed (#443, #503).

Header
- While Claude Code waits, the header says so beside the branch, with the orange dot (#233). Why it waits, and its one line in gray, are in that capsule; no button on the glass (#350, #358).
- When it is short of room: the tab's name ends in "…" and the path keeps a few letters; while Claude waits, the path goes first, then the name, then Claude's line. The branch and the reason always show whole (#543, #552).
- Text that is cut shows whole in place under the pointer (#444, #531).

Right panel
- A click on a diff line opens it in the chosen editor; "Whole Diff" is a switch beside "Open in Editor" (#15, #177). Long lines wrap, and a wrapped line starts with text (#113).
- The working tree and the latest commits are rows above the files, five at a time (#217). A repository inside another is chosen from the heading's menu (#259).
- A button on a diff line's right end asks Claude about the line: 26 by 22, radius 7 (#491).

Settings, sheets and questions
- Settings: a list on the left, with the selected page on the gray pill (#119 option A, #186). The language and light or dark are in a "Display" group at the top of General (#200, option 1). The font menus have a search field on top (#257).
- The update notice is an opaque sheet, opened from its toolbar button only, with its buttons stacked (#187, #189). "Later" takes the button away until the next launch (#584). An update started from the menu brings the button back and says "Updating…" in the bottom row; the notice does not open by itself (#550). When only the restart is left, the notice and the menu say so (#593).
- A text to be sent or pasted is shown in a box, line by line with numbers, up to 10 rows before it scrolls (#506, #525, #556, #561, #690).
- A question from ssh is a box over the pane (#540, #544; chosen in chat on 2026-12-23), and the Dock icon bounces when upaa is behind (#563).
- The list of past Claude Code sessions: the selected row is blue (#580); a sentence that matched shows on one line under its row (#701); a session that is open says so (#734).
- "Cannot open a terminal" is a macOS sheet (#586, #592).
- Choosing from the closed tabs is a sheet like the past sessions': a row has the kind of tab, its name, its panes, folder and when it was closed, and the button says how many are chosen (#512).

Terminal
- The cursor is a block that does not blink, follows the program's shape and color, and is a hollow box where typing does not go (#313).
- The scroller is macOS's overlay one, shown while scrolling (#315, #338).
- The mascot in light mode is drawn with its lightness inverted (#132). It says the hour in a bubble to its left (#262, #291) and "Copied." for a program's copy (#320).
- Japanese being composed goes on to the next row, with a thick line under the clause being converted and a dotted one under the rest (#626, #643).
- A warning about an old ssh key is one orange line under the command (#806).
- The last command's output under the pointer shows its number of lines and a bubble button at its top right; over the button, the rows that would go to Claude turn blue. An output longer than the pane is shown in a box first, with "Give" and "Don't Give". A setting takes the button and the blue away (#702, option 1). A command that still runs has neither the button nor the blue; ⇧⌘E and the menu give what it printed so far, under "(still running)" (#809, #812).
- The ⇧⌘E menu has a small map of the panes before each item (#804).
- A folded pane leaves the tab and takes no width: a chip at the right of the bottom row has the ⇧⌘E menu's small map, a mark (part of a ring while something runs, a check, a cross, a prompt, or an orange dot while Claude waits) and the command in mono 11, on `pill` with a `line` rim. The keys' names give way to the chips. A command that ends while its pane is folded colors its chip `add` or `del`, with "succeeded" or "failed (1)", and nothing blinks, until the pane opens or the next command starts. Panes fold by hand only (#815, option 2 and the pictures after it).
- A path under the pointer with ⌘ held, with or without a line number, looks as a web address does there, underlined and with the hand, and only when the file exists. Without a line number, only a name with a `/` or an extension counts (#682, #811). The underline takes in what follows the name: a line number (`:12`, `#L12`) or a heading (`#install`) (#816, #826).
