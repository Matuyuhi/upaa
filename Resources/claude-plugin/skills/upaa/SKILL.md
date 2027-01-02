---
name: upaa
description: Use the upaa command to act on the tabs and panes of the upaa terminal that this session runs in (TERM_PROGRAM is upaa) — open a split or tab to start a dev server, watcher or other long-running process where the user can see it, read what another pane shows or what its last command printed, wait for it to finish, type into a pane, notify the user, list, focus, fold or close panes.
---

# The upaa command

This session runs in a pane of upaa, a macOS terminal. The `upaa` command acts on its windows, tabs and panes. Run `upaa --help` for the exact commands and options; this explains when and how to use them.

## When to use it

- A process that keeps running (a dev server, a watcher, `tail -f`, a REPL): start it in a new split or tab, where the user can see and stop it, rather than in the background of your own shell.
- To see what another pane shows, such as a server's error: read what its command printed with `--last`, also while it still runs. For a full-screen program or another Claude Code, read its screen, without `--last`.
- To run something in a pane that is already open: type into it.

## How

- `upaa list`: one line per pane, tab-separated: pane ID, window, tab, `*` for the pane with the keyboard, directory, program, title, size, and what Claude Code in it is doing: `idle` (its turn is over), `working` or `asking` (it waits for the user). `-` stands for what is not known. A pane's ID is its shell's process ID.
- `upaa split [--down]` puts a new pane to the right (below with `--down`); `upaa new-tab` opens a tab after this one and shows it. Both start the user's shell in this pane's directory, or in DIR with `--in DIR`, and print the new pane's ID. Keep the ID for the next commands. `--run COMMAND` runs COMMAND in the new shell, which stays open after it: `id=$(upaa split --run 'npm run dev')`. `--claude` starts Claude Code there instead. `split --folded` opens the pane folded, as a chip at the bottom of the window that says whether its command runs, succeeded or failed: use it for what the user need not watch, such as a dev server or a long build. It takes no room, and the user opens it with a click.
- `upaa fold --pane ID` folds a pane into such a chip, for one that the user no longer needs to look at, or opens a folded one again, without the keyboard; it prints which, `folded` or `open`. What runs in it goes on, and `read`, `wait` and `send` work as before. It fails for a tab's only open pane. Do not fold a pane that the user opened unless they ask, and do not run it alone: it would fold your own.
- `upaa send --pane ID --enter TEXT` types TEXT and presses Return, so a shell runs it (`upaa send --pane "$id" --enter 'npm run dev'`) and another Claude Code takes it as a message. Without `--enter`, it only types TEXT. A newline in TEXT is not Return: Claude Code starts a new line in its prompt with it. fish leaves a line that it cannot read typed, and the next TEXT would go after it: when `upaa wait --result` prints `failed 127`, send Ctrl-C first, in a `send` of its own (`upaa send --pane "$id" $'\003'`).
- `upaa wait --pane ID` waits until what the pane does has ended, and prints `done` (its command ended), `idle` or `asking` (its Claude Code finished its turn, or waits for the user) or `closed`. With `--result`, it prints `succeeded`, or `failed` and the exit code (`failed 1`), in place of `done`; still `done` where that is not known, as in bash, or for a command that Ctrl-Z stopped: read the pane then. For a line that ends in `&`, zsh's `succeeded` says only that it started. The exit code of `upaa wait` is 0 for all of these. `--timeout SECONDS` gives up after that long, with exit code 1. Use it instead of reading a pane again and again: `upaa wait --pane "$id" --result --timeout 300`, then `upaa read --last --pane "$id"` if it failed. It is for other panes: this session is not over while it waits.
- `upaa read --pane ID` prints the text on that pane's screen, without the scrollback. A line that the screen wrapped comes as one line, so there can be fewer lines than rows on the screen. The first line can lack its start, when that is up in the scrollback. A program that breaks its lines to fit the pane itself, as Claude Code does, still gives each row as a line.
- `upaa read --last --pane ID` prints what the last command in another pane printed, also what has scrolled out of view: a line with the command and its exit code (`(exit 1)`), or `(still running)` for one that has not ended, whose output is what it has printed so far, then its last 200 lines (at most 20,000 characters), so a long one lacks its start; its first line then says how much is there (`last 200 of 1840 lines`). Check that the first line names the command you mean: after a line that the shell could not read, it is still the command before. To have all of a build or a test run, `upaa wait` for it first. It works in zsh and fish only. An ssh session is one command, so it gives the end of all of that session. It fails while a full-screen program or a Claude Code runs in the pane, and while the command has printed nothing.
- `upaa color --pane ID [--text COLOR] [--background COLOR]` colors a pane's tab: its name and its background. COLOR is red, orange, yellow, green, blue, purple or gray, or none to take the color off. Use it when the user asks, or to tell apart the tabs you open for them; leave the colors the user set on other tabs alone.
- `upaa notify TEXT` tells the user something from this pane, in one short line: in upaa when they look at it, as a macOS notification when they do not. Use it when they asked to be told, such as when a long build ends.
- `upaa focus --pane ID` gives a pane the keyboard; `upaa focus` alone gives it back to this pane, for example after `new-tab`. `upaa focus --waiting` goes to the pane where Claude Code has waited for the user longest, and fails when there is none; it takes the user away from what they look at, so use it only when they ask.
- `upaa close --pane ID` closes a pane, and ends what runs in it.
- Without `--pane`, a command acts on the pane this session runs in. So pass `--pane` to `read`, `send` and `close`: `upaa close` alone closes your own pane.

Exit codes: 0 done, 1 failed (the reason is on stderr), 2 not understood.

`read`, `send` and `close` ask the user in a sheet unless the pane's tab allows them, and `--run` unless this session's tab does. "The tab did not allow this." (or the same in Japanese) means the user said no: do not try again; ask the user what they want instead.

When `new-tab` or `split` says that no terminals are left on the Mac, or that upaa can open no more files, do not try again: tell the user, who can close some tabs.

## When remote control is off

These commands work only with `remote-control = true` in upaa's config, which is off by default. When a command fails with a message that names `remote-control = true` (in English or Japanese), tell the user that upaa's remote control is off and that they can turn it on by adding that line to the file the message names. Do not edit the config yourself, and do not try again until the user says it is on. Go on without the command, for example by running the process in your own shell.

