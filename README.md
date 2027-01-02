<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">upaa</h1>

<p align="center">A terminal emulator for macOS</p>

<p align="center">
  <a href="https://github.com/Matuyuhi/upaa/releases/latest"><img src="https://img.shields.io/github/v/release/Matuyuhi/upaa" alt="release"></a>
  <a href="https://github.com/Matuyuhi/upaa/actions/workflows/test.yml"><img src="https://github.com/Matuyuhi/upaa/actions/workflows/test.yml/badge.svg" alt="test"></a>
</p>

The UI and rendering are written in Swift (AppKit, Metal), the core in Zig, and terminal emulation is handled by [libghostty-vt](https://lib.ghostty.org/vt/).

![The changes panel and the links panel opening beside a session](docs/images/panels.gif)

![Opening tabs, switching between them, and moving them to the top](docs/images/tabs.gif)

## Requirements

- macOS 13 or later
- Apple Silicon (arm64)

## Features

- Windows (Cmd-N, Cmd-Shift-W to close) and tabs named after the title the program sets, in a panel down the left side or a row at the top (Cmd-B); Cmd-T, Cmd-Shift-T to reopen a closed tab with its splits and screens (or one from File > Recent Tabs), Cmd-Option-Shift-T to choose several from a list, narrowed as you type, and open them together; after a launch, a button in the toolbar opens again every tab that was open when upaa ended, in windows as they were (of several upaas run at once, those of each that has ended); Cmd-Shift-[ and Cmd-Shift-], Cmd-1 to Cmd-9; Cmd-Shift-A to go through the tabs, in every window, where Claude Code waits for you, the longest wait first, and then those where it has finished (the number beside the tab list's heading lists what each asks); a color for a tab's name and background from its right-click menu
- Tabs in two git repositories or more are grouped by repository, worktrees with it: a heading for each in the left panel, which a click folds and a drag moves with its tabs, and the branch under each tab's name; at the top, a line between them. Cmd-1 to Cmd-9 count the tabs that are not folded
- From another app, the menu of upaa's icon in the Dock has New Window and the tabs, in every window, where Claude Code waits for you, each with what it waits for; picking one goes to it
- Split panes (Cmd-D to the right, Cmd-Shift-D below, Cmd-[ and Cmd-] to move, Cmd-W to close); a new pane or tab starts in the current shell's directory
- Folding a split pane to have its room back while what runs in it goes on (Shift-Cmd-M, Fold Pane in the Window and right-click menus, or its divider pulled to the edge): a chip at the bottom right has a small map of its place, whether it runs, succeeded or failed, and its command. Shift-Cmd-M again, or a click on the chip, opens it. When its command ends meanwhile, the chip turns green or red and says how, with the exit code, until the pane opens or runs another. The program is not told of a new size, except on the way while a divider is dragged. Of two panes, one of them Claude Code's, Shift-Cmd-M folds the other, whichever has the keyboard; a tab's only open pane does not fold, and a question of ssh's opens its pane. How a command ended is known in zsh and fish only
- A changes panel with the changed files of the current shell's git repository and their diffs (Cmd-J); a button on a line of a diff puts the line into the input of the tab's Claude Code, for you to say what to do with it
- What a command printed, for a Claude Code in another pane of the tab: a button at the top right of the last command's output, while the pointer is over it, puts the output into Claude Code's input under the command's line and exit code, for you to say what to do with it and send. The rows that go are marked while the pointer is on the button. Shift-Cmd-E and the right-click menu do the same, or give the selected text when there is one; in Claude Code's own pane, they bring it the output of the pane beside it. A command that still runs, such as a dev server, gives what it has printed so far with Shift-Cmd-E and the menu, and is not stopped. Output that is not all in view shows in a box first, and of a long one only the last 200 lines go (at most 20,000 characters). In zsh and fish: in bash and over ssh, upaa cannot tell where a command's output starts, so there only selected text can go, or all of an ssh session so far
- The Claude Code sessions used before (Open Past Claude Session in the File menu), the newest 200, to go on with one in a new tab. Words typed there are looked for in the titles and folders, and in what you and Claude said, where the line they are in shows under the title. A session still open in a tab is found too, and picking it goes to its tab. What a command printed and the files Claude read are not looked through, nor sessions whose transcript Claude Code has deleted. What looks like a key in such a line is hidden, though not every key can be told
- A links panel with the web addresses the current tab printed, under a heading for each host, to open with a click (Shift-Cmd-J); Cmd-click opens one in the terminal. Cmd-click on a file link (`file://`, as `ls --hyperlink` prints) opens a folder in Finder and a file in the editor chosen in Settings, and Cmd-click on the path of a file that is there, as in Claude Code's answer (`docs/testing.md`, or `@docs/testing.md`), opens the file, at the line when one follows, as in a compiler's error (`src/main.swift:12:5`) or as GitHub writes it (`docs/testing.md#L12`); a heading after the name (`README.md#install`) is left off, and the file opens at its top. A name alone needs an extension: `README.md`, or `./Makefile`. The first link to a domain asks whether to trust it, and an address that may not go where it seems to (text before `@`, an international domain name, a name like a trusted domain's) is marked and warned about
- In the links panel, a pull request on github.com shows its title, its CI, its reviews and whether it is merged, read with the login of the [GitHub CLI](https://cli.github.com) (`gh`) while the panel is open. While its CI fails, a click opens the failed check's page
- Control of other tabs and panes from a pane with the `upaa` command (see Usage)
- 16-color, 256-color and 24-bit color, full-width characters, and input methods
- Selecting text with the mouse (double-click for a word, triple-click for a line, Option-drag for a rectangle, Shift-click to extend the selection, which moves its nearer end as in macOS's text fields, where Ghostty keeps the place you first pressed), Cmd-C, Cmd-A, and Cmd-V that asks first when the text could run a command; files dropped from Finder, or copied there and pasted with Cmd-V, go in as their escaped paths, a text or a link dragged from another app onto a pane goes in as Cmd-V pastes a text, the link as its address, and Cmd-V with an image alone, such as a screenshot, has Claude Code take it from the clipboard (not over ssh, where Claude Code cannot reach the Mac's)
- Copies and pastes from programs that cannot reach the Mac's clipboard, such as tmux and Neovim on the far side of ssh (OSC 52): a copy goes onto the clipboard without asking, and the axolotl says "Copied." in a bubble. When such a program asks to read the clipboard, upaa asks each time, showing the text in a box that scrolls when it is long (each copied file's escaped path on a line of its own, though the program gets them in one line with spaces between, as with Cmd-V): only Let It Read gives it the text, while Return and Escape give it an empty clipboard. The question closes by itself after 8 seconds with an empty clipboard for an answer, since a program stops waiting and a later answer would be typed into whatever runs in the pane by then; while it shows, its tab has the bell's mark and counts in the Dock. Neovim 0.10 or later copies this way with `"+y` by itself when the host has no clipboard tool and `clipboard` is not set (`:help clipboard-osc52`), and `"*y` reaches the same clipboard; when it pastes this way (`"+p`), it stops waiting for the answer after about 10 seconds
- Notifications from programs (OSC 9 and OSC 777): the axolotl says one that comes from the tab you are looking at, another tab shows it with the bell's mark until you look at it, and while upaa is behind other apps it is also one of macOS's notifications, which opens its tab. A program's progress (OSC 9;4) is a line along the bottom of its tab
- How a long command ended, once you turn it on in Settings: when a command that ran for more than 10 seconds ends in a tab you are not looking at, the tab list says whether it succeeded, with its exit code when not, and how long it took, until you look at it (`zig failed (1) · 48s`); a tab along the top has only its dot. While upaa is behind other apps it is also one of macOS's notifications. In zsh and fish, not in bash or over ssh, and not in a tab with Claude Code, which shows its own state
- A line under an `ssh` you type that is set up to log in with an ed25519 or P-256 key, once a day for each destination, since [NIST asks to move off both](https://csrc.nist.gov/News/2026/accelerating-cryptographic-algorithm-transition) by the end of 2027 (see [Old ssh keys](#old-ssh-keys))
- The cursor's shape and color as the program sets them (a bar in Neovim's insert mode), hollow in a pane or window that is not the focused one; a scroll bar at a pane's right edge while you scroll
- Light and dark mode for programs that follow it: upaa answers which one it shows, and tells a program that asked to hear of a switch (DEC mode 2031, as Neovim 0.11 or later sets), so its colors can change with the app's. A program that asks which terminal it runs in (XTVERSION) learns `upaa` and the version
- Find through the screen and the scrollback (Cmd-F, Cmd-G, Cmd-Shift-G), with 10 MB of scrollback
- VoiceOver reads a pane: the text in view, the selected text, the cursor and the pane's name. As in other terminals, any app allowed in System Settings > Privacy & Security > Accessibility can read it too; what is scrolled out of view cannot be read
- The selected text in the Mac's own ways: Services in the upaa menu, Look Up with a force click or a three-finger tap (on the word under the pointer, or the selection), and Cmd-E to find it
- The keys of other macOS terminals: Option-Left and Option-Right by word, Cmd-Left and Cmd-Right to the start and end of the line, Cmd-Backspace to delete it, Cmd-K to clear the screen and the scrollback, Cmd-Up and Cmd-Down (with or without Shift) between prompts, Cmd-Home, Cmd-End, Cmd-Page Up and Cmd-Page Down through the scrollback, Ctrl-Tab and Ctrl-Shift-Tab between tabs, Cmd-Option-arrows between panes, Cmd-Control-arrows to resize them and Cmd-Control-= to make them equal, Shift-Cmd-Return to zoom one to the whole tab and back, Cmd-Option-W to close a tab, Shift-Cmd-V to paste the last selection, Cmd-Return for full screen; a right-click menu, and Secure Keyboard Entry in the upaa menu
- Mouse input for programs that ask for it (vim with `mouse=a`, htop); hold Shift to select instead. One that asks for every movement gets it too, so the rows of a list in full-screen Claude Code light up under the pointer. Two fingers moving sideways, or Shift with a mouse's wheel, reach them too, so a wide code block or table in Claude Code scrolls sideways. In a full-screen program that does not ask for the mouse, such as less or man, the wheel moves it by lines (it sends the up and down keys)
- Programs that ask are told when their pane takes the keyboard and gives it up (focus events): Vim and Neovim read again the files changed outside them (`autoread`), and tmux passes it on with `focus-events on`
- Settings (Cmd-,) and a config file for the font, colors and window size (see Configuration)
- A notice in the toolbar when a new release is out, with Update and Restart, which is in the upaa menu too

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Matuyuhi/upaa/main/install.sh | sh
```

- Installs `~/Applications/upaa.app` and `~/.local/bin/upaa`. No administrator rights are needed.
- The download is verified against its SHA-256 checksum before it is unpacked.
- To install a specific version, set `UPAA_VERSION=v0.1.0`. To install somewhere else, set `UPAA_APP_DIR` (default `~/Applications`) and `UPAA_BIN_DIR` (default `~/.local/bin`).

## Usage

```sh
upaa            # open the app
upaa update     # update to the latest release, where the app is (nothing to do when it is already installed)
upaa update --force  # install the latest release again
upaa -v         # or --version
upaa -h         # or --help: every command
```

### Claude Code over ssh

When Claude Code on the far side of ssh is killed or its connection is cut, upaa stops showing it at work after 5 minutes without any output. To have ssh itself end soon after its connection is cut, about 19 seconds in a test, add this to `~/.ssh/config`:

```
Host my-server
    ServerAliveInterval 5
    ServerAliveCountMax 3
```

Larger numbers suit a connection that drops out for a while and comes back.

### Passphrases while Claude Code runs

When an ssh that Claude Code runs (a `git fetch`, a tool of a plugin) asks for a key's passphrase, a password or whether to trust a new host, upaa asks you in a box over the pane, and you go on typing to Claude Code meanwhile. Click the field to answer. When ssh asks again after a wrong answer, you go on typing in the field, unless you used the terminal meanwhile. If the question goes away while you type in it, your keys go nowhere until you click a pane. When upaa is behind other apps, its icon in the Dock bounces for each question. What you type there goes back to that ssh: upaa keeps it in no file or log, and Claude Code does not see it. As in the terminal, answer only what you expect: the box says what runs the ssh. Cancel makes only that ssh fail. git over https has no box: it uses your credential helper, and fails without one. `ssh-add`, and git signing a commit with an SSH key, do not ask either: add the key to the agent first.

This is for `claude` started in a zsh or fish pane; an ssh you type yourself asks in the terminal as before. upaa sets `SSH_ASKPASS`, `SSH_ASKPASS_REQUIRE` and `GIT_TERMINAL_PROMPT` for Claude Code only. If you have set one of the first two, or have a `claude` function or alias of your own, it changes nothing.

To be asked less often, keep the passphrase in the keychain: `ssh-add --apple-use-keychain ~/.ssh/id_ed25519`, and `UseKeychain yes` under the host in `~/.ssh/config`.

### Old ssh keys

When you type `ssh` in a zsh or fish pane and every key it can log in with is ed25519 or P-256, upaa writes a line under the command, before ssh prints anything: `⚠ Set up to use ed25519 keys. P-384 is recommended.` No attack on these keys is known, but NIST asks to replace them by the end of 2027. It comes once a day for each destination, and Settings > General, or `ssh-key-warning = false`, turns it off.

`ssh-keygen -t ecdsa -b 384` makes a P-384 key, whose `.pub` goes into `~/.ssh/authorized_keys` on the server. NIST plans to deprecate P-384 in turn after 2028. With OpenSSH 10.6 or later on both sides, `ssh-keygen -t mldsa44-ed25519` makes a post-quantum key that lasts longer; upaa says nothing about one.

To know the keys, upaa reads what your ssh would use (`ssh -G`, `ssh-add -l` and `ssh-keygen -l`, which connect to no server), and changes nothing about your ssh. It knows which keys can be used, not which one the server took, so the line also shows when you then log in with a password, and not at all when a key of another kind could be used too. Only the first ssh of a command line gets one, not the second of `ssh a; ssh b`, and only when it starts within about half a second, not after `sleep 1 &&`. upaa says nothing about an ssh that prints before upaa knows the keys, the server's own key, an ssh that git or Claude Code runs, or one whose settings it cannot tell for sure, such as with `Match exec`, a certificate or a PKCS#11 module.

### From a pane

With `remote-control = true` in the config, a shell, a script or Claude Code in a pane can act on the other tabs and panes:

```sh
upaa list                          # one line per pane: ID, window, tab, focus, directory, program, title, size,
                                   # and Claude Code there: idle, working or asking
upaa focus --pane 4321             # a pane's ID is its shell's process ID
upaa focus --waiting               # the pane where Claude Code has waited for you longest
upaa new-tab --in ~/src/app        # in that folder, or else this pane's; prints the new pane's ID
upaa split --down --run "npm run dev"  # and runs that in the new shell
upaa split --folded --run "npm run dev"  # the same in a folded pane, which takes no room
upaa fold --pane 4321              # folds the pane (prints folded), or opens it when it is folded (prints open)
upaa new-tab --claude              # and starts Claude Code
upaa color --background blue       # the tab's background; --text for its name, none to take a color off
upaa notify "The build is done"    # shown as a program's notification (see Features), from the tab it runs in
upaa wait --pane 4321              # until its command ends (prints done), its Claude Code finishes (idle) or waits
                                   # for you (asking; with claude = false, until it quits), or it is closed (closed);
                                   # --timeout 60 gives up after a minute
upaa wait --pane 4321 --result     # and prints succeeded, or failed 1 with the exit code, in place of done;
                                   # still done in bash, which does not report it
upaa read --pane 4321              # the screen's text, without the scrollback; a line that the screen wrapped is one
                                   # line, so there can be fewer lines than rows on the screen
upaa read --last --pane 4321       # what the last command there printed, or has printed so far, after a line with the
                                   # command and its exit code, or still running: its last 200 lines, also those scrolled out of
                                   # view; of a longer one, the first line says so (last 200 of 1840 lines)
upaa send --pane 4321 --enter ls   # types the text and presses Return; without --enter, only the text
upaa close --pane 4321
```

Without `--pane`, a command acts on the pane it runs in; `wait` and `read --last` need it, since they are for other panes. `read`, `send` and `close` follow the tab's setting in its menu (right-click the tab): Allow, Ask Each Time (the default, a sheet in the window) or Deny. `--run` follows the setting of the tab it is called from. The setting is not kept after the tab closes or upaa quits. In a tab set to Allow, `read --last` gives what is out of view too without asking. Of a command that still runs, such as a dev server, it gives what was printed so far, with `still running` in place of the exit code; of an ssh session, that is all of it, not the last command there. It gives nothing of a full-screen program or a Claude Code. It works in zsh and fish only. Remote control is off by default; it only guards against typing into the wrong pane by mistake, not against another program of yours, which could turn it on in the config.

Claude Code started in a zsh or fish pane, by hand or from File > New Claude Tab, knows these commands: upaa passes it a plugin with a skill for them (`claude --plugin-dir`). It also turns off Claude Code's scroll acceleration (`--settings`), as Claude Code does by itself in Ghostty and Terminal.app, unless your `~/.claude/settings.json` sets `wheelScrollAccelerationEnabled` (a project's settings do not count for this) or you pass a `--settings` of your own. Nothing in `~/.claude` changes, and your own `claude` function or alias, if you have one, is left as it is. Set `claude-plugin = false` in the config to turn both off.

On launch, every hour while it runs, and when you open About upaa, upaa asks GitHub whether a newer release exists. It only tells you; it never updates on its own. Set `auto-update = off` in the config, or `UPAA_NO_UPDATE_CHECK=1` in the environment, to turn the check off. Escape closes its notice; Later also takes the button off the toolbar until the next launch. After `upaa update` in a terminal, the notice of an open upaa says that only a restart is left.

## Configuration

upaa reads `~/.config/upaa/config` (or `$XDG_CONFIG_HOME/upaa/config`) at launch. Each line is `key = value`; lines starting with `#` are comments (a `#` later in a line is part of the value). The keys that Ghostty also has, and the color syntax, are Ghostty's, so those lines can be copied from a Ghostty config; only `auto-update = download`, as upaa only checks, and `notify-on-command-finish = always` are lines that cannot be read.

```
font-family = JetBrains Mono
font-size = 14
# window size in cells
window-width = 100
window-height = 30
foreground = #cdd6f4
background = #1e1e2e
# how much the window's background, gradient included, covers what is behind it, 0 to 1 (default 0.99);
# at 1 the background is one plain color, without the gradient
background-opacity = 0.9
# how much of the gradient shows through the background color, 0 (plain color) to 1 (default 0.2)
background-gradient = 0.2
# one of the 256 colors; repeat the line for others
palette = 1=#f38ba8
# the axolotl at the bottom right, behind the text (default true)
mascot = false
# the axolotl tells the time on the hour in a bubble, with how many tabs Claude is waiting in (default true)
mascot-chime = false
# a program's notification (OSC 9 or 777) that arrives while upaa is behind other apps goes to macOS's notifications
# (default true); in upaa, the tab shows it, or the mascot says it in the tab you are looking at
notifications = false
# whether the tab list says how a command that ran for more than 10 seconds ended in a tab you are not looking at, in zsh
# and fish: never or unfocused (default never)
notify-on-command-finish = unfocused
# Secure Keyboard Entry (in the upaa menu) turns on by itself while sudo, ssh or another program asks for a password, so that
# other apps cannot read the keys, and input is in plain letters, so that an input method such as Japanese does not show what
# it composes (default true); not for a password asked for inside ssh, tmux or another full-screen program
macos-auto-secure-input = false
# whether a line under an ssh command says, once a day for each destination, that the keys it can log in with are all ed25519 or
# P-256 (default true), which NIST asks to replace by the end of 2027; in zsh and fish
ssh-key-warning = false
# the right panel's changes and links, and the AI tools' usage, each with its button, menu item and shortcut (default true);
# without the usage, the tab list has no row of tools, and Settings opens from the menu or with Cmd-,
changes-panel = true
links-panel = false
usage-panel = false
# whether tabs in two git repositories or more are grouped by repository (default true), under a heading each in the tab
# list and with a line between them along the top; a worktree's tabs are with its repository's
tabs-by-project = false
# whether upaa checks for a newer release: check or off (default check)
auto-update = off
# whether upaa works with Claude Code (default true): its state in the tab list and the header, tabs that follow its
# folder and resume its session, the menus' Claude items, the buttons on a line of the changes and on a
# command's output, and the skill below
claude = false
# whether the Mac is kept from sleeping by itself while Claude Code works in a pane (default false); the display still
# turns off, and once Claude Code waits for you or is done, the Mac sleeps as usual
claude-keep-awake = true
# whether the last command's output has the button that puts it into a Claude Code beside the pane, and marks the rows that
# go (default true); without it, Shift-Cmd-E and the menus still do
claude-output-button = false
# whether Claude Code started in a pane gets upaa's skill for the upaa command and scrolls without acceleration (default
# true); for panes opened after the change
claude-plugin = false
# how long closed tabs, and those open when upaa quits, are kept with their screens for File > Recent Tabs: none (until upaa quits) or 1d to 365d (default 7d);
# what the screens showed stays on the disk for that long, for at most 50 tabs, in files that only you can read
# (~/Library/Caches/com.matuyuhi.upaa/closed-tabs), and is deleted after it while upaa runs, or at the next launch;
# the screens of open tabs, with their scrollback, are written there too, every 30 seconds if something was printed, so that
# they come back after a crash; a tab in which a program asks for a password is written once the program has it; Cmd-K, or
# clear on macOS 27, erases a pane's screen and scrollback, also from the file the next time its tab is written; and with
# none no screen is written to the disk
closed-tab-retention = 1d
# the app the changes panel, and Cmd-click in a pane, open files in, by bundle ID (default: the Mac's default app for the file, or its text editor when that app would run it);
# Zed, Visual Studio Code, Cursor, Xcode and JetBrains IDEs open at the clicked line
editor = dev.zed.Zed
# the language of upaa's text: system, or the code of a language upaa is translated into (default system); takes effect when upaa is opened again
language = ja
# light or dark mode: system, light or dark (default system); a background set above still sets the terminal windows' mode
appearance = dark
# a domain whose links open without asking, subdomains included; one line each, an empty one clears the list
# (Trust and Open in the question before a link opens adds a line)
link-trusted-domain = github.com
# which Option keys work as Alt (Meta), so that Option-B sends ESC b instead of typing ∫: false, true, left or right (default false)
macos-option-as-alt = left
# a key for a command, as in Ghostty: modifiers (cmd, ctrl, alt, shift) and a key joined with +, then = and the command;
# one line each, a later one for the same key wins; cmd+b=unbind takes a key off, and clear takes off every default
keybind = cmd+shift+b=toggle_tab_bar
```

The commands `keybind` takes, by Ghostty's names where Ghostty has the same command (the menus show their keys):

- `new_window`
- `new_tab`
- `new_claude_tab`
- `reopen_closed_tab`
- `reopen_claude_sessions`
- `open_past_claude_session`
- `choose_recent_tabs`
- `new_split:right`
- `new_split:down`
- `close_surface`
- `close_tab`
- `close_window`
- `copy_to_clipboard`
- `paste_from_clipboard`
- `paste_from_selection`
- `ask_claude_about_output`
- `select_all`
- `clear_screen`
- `start_search`
- `navigate_search:next`
- `navigate_search:previous`
- `search_selection`
- `toggle_tab_bar`
- `toggle_changes_panel`
- `toggle_links_panel`
- `toggle_usage_panel`
- `jump_to_prompt:-1`
- `jump_to_prompt:1`
- `scroll_page_up`
- `scroll_page_down`
- `scroll_to_top`
- `scroll_to_bottom`
- `reset_font_size`
- `increase_font_size:1`
- `decrease_font_size:1`
- `toggle_fullscreen`
- `goto_split:previous`
- `goto_split:next`
- `goto_split:up` (`down`, `left`, `right`)
- `toggle_split_zoom`
- `toggle_split_fold`
- `equalize_splits`
- `resize_split:up,10` (`down`, `left`, `right`)
- `previous_tab`
- `next_tab`
- `next_waiting_tab`
- `goto_tab:1` to `goto_tab:8`
- `last_tab`
- `open_config` (Settings)
- `toggle_secure_input`
- `minimize`
- `hide`
- `hide_others`
- `quit`

A key is a character, `f1` to `f20`, or one of `enter`, `tab`, `backspace`, `delete`, `escape`, `space`, `up`, `down`, `left`, `right`, `home`, `end`, `page_up`, `page_down`, `plus`, `equal`, `minus`, `comma`, `period`, `bracket_left` and `bracket_right`. Option-Left and Option-Right, Cmd-Left, Cmd-Right and Cmd-Backspace, and Ctrl-Tab and Ctrl-Shift-Tab are not set by `keybind`. Nor are Cmd-Z, Cmd-Shift-Z and Cmd-X, which undo, redo and cut in a text field, but a `keybind` line for one of them takes it. A key without Cmd goes to the program while the menu item of its command is gray, as Paste is while the clipboard is empty and Copy while nothing is selected. So with `ctrl+c=copy_to_clipboard`, Ctrl-C copies a selection, which is then no longer selected, and interrupts without one.

Colors are `#rrggbb`, `#rgb` or an X11 name. Without `foreground`, `background` and palette 2 to 5, the colors follow light and dark mode. A line that cannot be read keeps the default, and is shown at the bottom of the window and in Settings until the file is fixed. Changes take effect when the file is saved, except the window size, which is for new windows, and the language.

## Compatibility

From 1.0, these change only in a new major version:

- The config file: where it is, its `key = value` lines, and the keys and values this README describes. New keys and values may be added.
- The `upaa` command: the commands and options that `upaa --help` lists, exit code 0 when they are done (another code when they are not), and `upaa list`'s tab-separated columns in their order, with `-` for what is not known. `upaa new-tab` and `upaa split` print the new pane's ID, `upaa fold` prints `folded` or `open`, and `upaa --version` prints the version number alone. New commands, options and columns (at the end of a line) may be added.
- Where the installer puts upaa, `~/Applications/upaa.app` and `~/.local/bin/upaa`, and its variables `UPAA_VERSION`, `UPAA_APP_DIR` and `UPAA_BIN_DIR`.
- The environment: `TERM=xterm-256color`, `TERM_PROGRAM=upaa` with `TERM_PROGRAM_VERSION`, `COLORTERM=truecolor` and `UPAA_SOCKET` (which the `upaa` command uses) in a pane's shell, and `UPAA_NO_UPDATE_CHECK`, which turns the update check off.

Anything else may change in any release: the look, the keyboard shortcuts, the files upaa keeps under `~/Library`, how the `upaa` command talks to the app, and options of the app's executable that `upaa --help` does not list.

## Development

You need Xcode 27 (with the Metal Toolchain) and minisign. CI and releases build with the Zig that `scripts/fetch-zig.sh` fetches; use the same one.

```sh
sh scripts/fetch-ghostty-vt.sh   # download libghostty-vt (signature and SHA-256 are verified)
sh scripts/fetch-zig.sh          # download the pinned Zig into vendor/zig (signature and version are verified)
export PATH="$PWD/vendor/zig:$PATH"
sh scripts/build-app.sh          # build build/upaa.app
sh scripts/test.sh               # run all tests
```

| Path | Contents |
|---|---|
| `core/src/` | Zig core: PTY, calls into libghostty-vt, fonts and glyphs, building the data to draw |
| `Sources/UpaaKit/` | Swift: UI, keyboard input, Metal rendering |
| `Shaders/` | Metal shaders |
| `tests/` | Inputs and reference images for the screenshot tests |

The version lives only in `.version` in `build.zig.zon`. The `release` workflow in GitHub Actions releases once the next milestone, the open one with the lowest version, is done: it writes that version into `build.zig.zon`, then creates the tag and the release. Run the `bump-version` workflow with `minor` or `major` to rename the milestone.

Project conventions are in `CLAUDE.md`. Progress and remaining work are tracked in [Issues](https://github.com/Matuyuhi/upaa/issues).

## License

MIT (`LICENSE`). Licenses of the bundled libghostty-vt and its dependencies are in `THIRD_PARTY_LICENSES.md`, which the app shows under upaa > Licenses.
