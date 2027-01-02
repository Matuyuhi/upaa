# Reviewing pull requests

How Claude reviews a pull request to upaa. `.github/workflows/review.yml` runs it on every push to a pull request that is not a draft. The project's rules are in `CLAUDE.md`; read it first.

Be strict. Most pull requests here are written by Claude and merged by Claude without a person looking, so this review is the last look before `main`. When in doubt, report it.

## What to look for

- Bugs: wrong behavior, crashes, races between the PTY read thread and the main thread, leaks, errors that are dropped.
- An alert with `runModal()` or a menu with `popUp` that can open from a block of the main queue (`DispatchQueue.main.async`, `Task { @MainActor }`), tagged 要修正: every pane stands still until it is answered or closed. `RunLoop.offMainQueue` is for that.
- `Timer.scheduledTimer` for work that has to go on while an alert or a menu is open, tagged 要修正: the timer stands still until that closes. `RunLoop.main.add(timer, forMode: .common)` is for that.
- Broken rules from `CLAUDE.md`, above all:
  - Code added where changing, removing, or hooking into existing code would do, or code left behind after its premise changed.
  - Launch options, public functions, or hooks added only for checking or measuring.
  - A workaround stacked on a problem instead of a fix at its cause. Also a fix whose cause is only guessed ("probably", "seems", "might") with nothing in the pull request that confirms it, or a second or third attempt at the same symptom that changes the guess instead of finding the cause.
  - Swift and Zig crossing per cell instead of per frame or per chunk, an `export fn` outside `core/src/root.zig`, or `root.zig` changed without the header in `Sources/CUpaaCore/`.
  - The cell layout changed in only some of `core/src/render/Cell.zig`, `UpaaCell`, and the shader `Cell`.
  - A libghostty-vt function that is not in the `vt-1.1.0` headers.
  - The version number written anywhere other than `build.zig.zon`.
  - References in `tests/snapshots/` replaced without a drawing change that explains them.
  - UI text not written through `String(localized:)` (`tests/localized-strings.py` finds what has no Japanese), or whose Japanese entry has another placeholder than the type it inserts gives (`%lld` for an Int, `%@` for a String), which that script cannot see. Text shown in the UI that comes from Zig counts too.
  - A new type in a file that is not named after it, a new test beside the code it tests, or a file split together with a change of behavior (see "Implementation approach" in `CLAUDE.md`). Existing files not split yet are not a finding; #412 lists them.
  - Remaining work written as a TODO in code or in a file instead of a GitHub Issue.
  - A bare number outside tests where the "Implementation approach" rule in `CLAUDE.md` asks for a name, or a value written again where a named constant for it exists. Lines added to name numbers are not a finding.
- Design. What is decided about the look is in `docs/design.md`, over the A3 spec of issue #22 (`gh issue view 22`). Report a size, color, radius, spacing, font, or wording that differs from them without a record the description names. A new part people see, or a change to a look decided there, that leaves `docs/design.md` as it was is tagged 要修正, and so is a line added there that names no issue or pull request where the owner chose it. Liquid Glass goes on the control layer only (buttons, toolbars, bars floating over the terminal); glass inside glass is a finding.
- macOS behavior. Compare with what Terminal.app, Xcode, and other standard Mac apps do: keyboard shortcuts, menu items (and whether they are disabled when they do nothing), close and quit confirmations, drag and drop, focus, Escape and Return. Report a difference the description does not explain.
- Animation. Something that appears, disappears, moves, or is reordered on screen (tabs, panels, bars, sheets) should animate the way macOS does. A missing animation is a finding.
- Tests (`docs/testing.md`) and CI pictures:
  - A change without the tests that "What a change needs" in `docs/testing.md` asks for, tagged 要修正. Say which behavior is not covered and in which layer it belongs.
  - A bug fix with neither a link to a CI run where its test failed first nor a reason why there is no such test, tagged 要修正. A fix of a weakness has the two in one push instead; do not write how to reproduce it in the review either.
  - A test that breaks "Keeping tests stable" there: a fixed sleep, the user's own data, a key press whose failure is ignored. Also one that would still pass if the behavior it names broke.
  - Asking for a check on the Mac without saying why the other ways there cannot do it.
  - A change people can see without a picture of it: either a launch screenshot in `tests/screens/` that shows it, or a line in the description saying what CI cannot photograph (menus, sheets, hover, drag, animation).
- The pull request itself:
  - The title is Japanese, and the description is short, plain English.
  - Claims in the description that the diff does not back: something said to work that was not run, wrong line counts, or a missing `Closes #N` (or `Part of #N` when the issue stays open on purpose).
  - A change users can see with no milestone on the pull request or its issue, or in a milestone other than the next one, the open one with the lowest version (see "Version and release" in `CLAUDE.md`).
  - Something new that people do in the app (a feature, a menu item) with no line in the description that says whether the `upaa` command needs it too, tagged 要修正. Also a new or changed `upaa` command with `--help`, `README.md` or the skill in `Resources/claude-plugin/` left as it was.
  - `README.md` is in English and does not list languages the app supports. Pictures in it show the app, not the Settings window.

Skip style, naming taste, and formatting.

## Severity

Tag each finding with one of these:

- **重大**: a bug that loses data, crashes, breaks a feature that worked, or a broken rule above that must be fixed before merging.
- **要修正**: should be fixed in this pull request, but nothing breaks if it is not.
- **軽微**: worth knowing; fixing it can wait.

## Reviews after a push

A review headed 絵のレビュー is the `design-review` job's look at CI's pictures (`.github/design-review.md`), not an earlier review of this workflow: leave its findings to it. When the pull request has earlier reviews from this workflow (`gh pr view --comments` shows them), review the whole pull request at its latest commit, but do not post a finding again that is already posted and not fixed. Say in the summary which earlier findings are fixed and which are still open. When a 要修正 finding was answered with evidence that it is wrong, check that evidence yourself: if it holds, the finding is closed; if not, say why and leave it open. `git log` and `git diff` show what changed since the commit of the last review.

## The verdict

End the summary with exactly one line that starts with `判定:`, as the last line:

- `判定: マージ可` when nothing below applies.
- `判定: 人の判断が必要（<reasons, separated by 、>）` when any of these applies:
  - Something only a person on the Mac can confirm: how it looks beyond what the CI pictures show, animation, drag, hover, scrolling, typing with an input method, or how it feels to use.
  - A choice of design or behavior: two reasonable ways to do it, a difference from `docs/design.md` or issue #22, or a new setting, shortcut, or default.
  - Repository settings, workflows under `.github/`, `CLAUDE.md`, releases, versions, install scripts, secrets, or tokens.
  - Deleting the user's files or settings, or a change that can lose data.
  - A finding tagged 重大, or a 要修正 finding still open.
  - Anything this review could not check.

The workflow reads this line and puts the label `ready-to-merge` or `needs-human` on the pull request. It adds `needs-human` by itself for some paths, whatever the line says. The label tells the owner what needs a person; Claude may still merge a `needs-human` pull request it judges safe (see `CLAUDE.md`), so tag anything that must stop the merge 要修正 or 重大. Only 重大 always stops it, since a 要修正 can be answered with evidence that it is wrong.

## How to post

- One inline comment per finding, on its line, starting with its tag, saying what goes wrong and when.
- Then one summary as a review: each finding in a line with its tag, or "指摘なし", then a short list of things noticed outside the diff (a missing feature, something unnatural to use) as 気づいたこと, then the verdict line.
- Write in Japanese. Do not change any file.
