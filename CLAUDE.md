# upaa

A homemade terminal emulator for macOS only. Written in Swift (AppKit) and Zig. Terminal emulation itself is left to libghostty-vt (stable C ABI). The goal is to be usable for daily work.

Progress, remaining work, and unconfirmed items are tracked in GitHub Issues (labels `feature`, `bug`, `investigation`, `needs-mac`, `design`, and `M5` / `M6` for the design stage; the release an item goes into is its GitHub milestone, see "Version and release"). Read the related issue before starting, link a PR to it with `Closes #N`, and open an issue for new remaining work or unconfirmed items instead of writing them in a file. Before one asks for a check on the Mac (`needs-mac`), look for another way, in the order `docs/testing.md` gives. What is decided about the look is in `docs/design.md`, over the approved A3 spec, #22. The design notes up to 2026-11-27 are `docs/handoff.md` at commit e9c7a16 in the history.

## Decided

- Target is macOS 13 or later on Apple Silicon (arm64) only. No cross-platform support.
- The language is a mix of Swift and Zig. UI, IME, and Metal calls are in Swift. The rest of the core (PTY, libghostty-vt calls, building drawing data, glyph cache) is in Zig. Zig is 0.17.x. CI and releases build with the exact version that `scripts/fetch-zig.sh` fetches.
- Zig was chosen because the user wants to write in it. If the mix costs noticeable performance or effort, say so plainly; the fallback is a core in C.
- Build uses SwiftPM and `scripts/build-app.sh` (`zig build` → `swift build` → `build/upaa.app`).
- The prebuilt libghostty-vt XCFramework is fetched by `scripts/fetch-ghostty-vt.sh`. It is not included in the repository.
- Use libghostty-vt 1.1.x. The full libghostty, including drawing and fonts (such as GhosttyKit), is not used because its API is not yet stable.
- Drawing uses Metal. Glyph generation uses CoreText.
- Display of Japanese text and IME are not postponed.

## Layout

- `core/src/` — Zig core. Functions exported to C (`export fn`) go only in `root.zig`. The implementation goes in folders by role.
  - `c/` headers imported with translate-c, `term/` terminal session (PTY, read thread, libghostty-vt; what a session does, by role, in `term/session/`), `font/` font and glyph atlas, `render/` building cell data for Metal.
- `Sources/CUpaaCore/` — C headers for the Zig functions. Edit them together with `root.zig`.
- Swift and Zig cross per frame or per chunk read from the PTY, never per cell. Zig writes the cell data straight into the Metal buffer Swift passes in. Callbacks from Zig to Swift are only for rare events (title, bell, redraw request).
- `Sources/UpaaKit/` — Swift implementation (`App/`, `Terminal/`, `Render/`). `Sources/upaa/` only launches the app.
- UI text is written in English in the Swift code, through `String(localized:)`. Its Japanese goes in `Resources/ja.lproj/Localizable.strings`, keyed by the English text; add both in the same change. `scripts/build-app.sh` copies `Resources/*.lproj` into the `.app`.
- `Resources/upaa.entitlements` — what the hardened runtime of the release app lets a program in a pane ask the user for: controlling other apps. A debug build has no hardened runtime, so a debugger can attach.
- `Resources/shell-integration/` — startup files for zsh (`zsh/`, through `ZDOTDIR`) and fish (`fish/vendor_conf.d/`, through `XDG_DATA_DIRS`), chosen in `Pty.spawn`. They put the user's variable back, read the user's own startup files, and mark the prompt with OSC 133, so libghostty-vt clears the prompt on a resize instead of rewrapping it. They report the shell's jobs, the ssh agent it uses, and each command's start and exit code, with upaa's own OSC 7385 (`core/src/term/ShellCommand.zig`), and put the terminal back after a killed program (alternate screen, scrolling region, cursor, Kitty keys, mouse and focus reports). They also define a `claude` function that passes `Resources/claude-plugin/` (the skill for the `upaa` command, its folder in `UPAA_CLAUDE_PLUGIN`) with `--plugin-dir` and turns off Claude Code's scroll acceleration with `--settings`, and has the ssh's it runs ask through upaa instead of the terminal (`SSH_ASKPASS`, `Askpass.swift`).
- `Shaders/` — Metal shaders. `scripts/build-app.sh` compiles them and puts them into the `.app`. The layout of cell data must match in three places: `core/src/render/Cell.zig`, the C header `UpaaCell`, and the shader `Cell`.
- To check drawing, write one frame to a PNG with `build/upaa.app/Contents/MacOS/upaa --snapshot <png> [--input <string>]` and view it.
- Tests: how to design them and what each change needs is in `docs/testing.md`; read it before writing code or tests. `sh scripts/test.sh` runs them (Zig tests in `tests/zig`, Swift tests in `tests/swift` run with `swift test`, comparison of the screens in `tests/fixtures/*.vt` against the reference images in `tests/snapshots/`, lower and upper bounds on speed). When a drawing change is intended, replace the references with `UPDATE_SNAPSHOTS=1 sh scripts/test.sh`, and commit only after checking the images. GitHub Actions (`.github/workflows/test.yml`) calls the same script in its `unit` job, which then does a share of the checks of the launched app, and launches and photographs the app in its `screens` job. Its `changes` job runs each only when a file it reads changed, and the check `test` sums them up on every commit. A push to a draft runs no `screens`, so it takes one Mac instead of two, and its check is `test (draft)`, which does not let it merge; marking it ready runs what has not passed on its commit. On `main` one run goes at a time, and one that still waits is cancelled when a newer commit comes, whose run tests everything since the last commit that passed. Every `actions/checkout` in a workflow sets `persist-credentials: false`, so later steps cannot read the token from the git config; the one exception is the `version` job of `release.yml`, whose only step pushes.
- `swift build` and tests that use a PTY (`zig build test`) do not run inside the Claude Code sandbox.

## Implementation approach

Do not proceed by just piling on code. Avoid increasing the amount of code itself.

- Before adding code, look for a way that needs no addition. First consider whether changing or removing existing code, or hooking into an existing mechanism, can solve the problem.
- Do not add launch options, public functions, or hooks only for checking or measuring. Letting the tests see code that is already there is not that (`docs/testing.md`). Verify with tests or a throwaway local script. If one must stay, state the reason and get confirmation before adding it.
- When a problem occurs, do not stack workarounds. Identify the cause and fix it at the source. If a workaround must go in before the cause is identified, consult first.
- Remove code that is no longer needed because the premise changed, in the same change.
- One file holds one type and is named after it, so the name alone says what is inside. Huge files, and contents nobody would guess from the name, slow down everyone who reads the code, Claude too.
  - A type nested in another stays in its file only while nothing outside uses it. Every other type, a small view included, gets a file of its own. Extensions of a type from elsewhere go in `<Type>+<What>.swift`.
  - Split before a file gets long; past about 500 lines, look for what to take out. When one type alone is that long, take out a type with a job of its own, or split it by role into `<Type>+<What>.swift`.
  - Tests are in files of their own too, never beside the code they test.
  - New code follows this now. The existing files are split in the order of #412, in pull requests that only move code. One may hold several small moves; a change to how anything works goes in a pull request of its own.
- Reports of changes state how many lines were added and how many were removed.
- Outside tests, a number gets a name, even if that adds lines: a size, padding, radius, color, duration, interval, timeout, limit or threshold. A value used in more than one file is one constant (design tokens in `Chrome`), or one in Swift and one in Zig, each naming the other in its comment, when both languages need it (the font-size range in `Config.swift` and `core/src/Config.zig`); one used in one place is a named constant near its use. Left as they are: 0, 1, -1 and 2 where the meaning is obvious, indices, stack buffer sizes, and tables where a key, field or index already names each entry (the keymap, the mascot's frames, a theme's colors). A number with a meaning of its own inside code, even next to such a table, still gets a name.

## How much to check, and what to ask

- Run the tests for what you changed once, and the full suite once before the push. Where they cannot run locally, the CI run on the pull request is that one run. Do not rerun what passed unless the code changed since. The failing run that a bug fix shows first (`docs/testing.md`) does not count, and its commit stays.
- Do not benchmark or compare old and new unless asked. For a speed, size or memory change, write one target number in the issue first, then measure once before and once after. When only CI can measure or check something, use at most one temporary commit for it, and take it out before the review.
- Check a bug that is hard to reproduce, or a change to releases, the update or signing, as much as it needs.
- When a number can judge an improvement (speed, size, memory), do not ask which ones to make: make them all, one pull request per topic. Design and behavior still go to the user first.
- Do what was asked. Do not fix other things you notice: open an issue for them, and list them at the end of the report with the work you suggest next.

## Pull requests and merging

- The title is in Japanese, and the description is short, plain English.
- A pull request that adds a part people see, or changes a look decided in `docs/design.md`, changes that file in the same pull request and names the record of the owner's choice, as that file says. Where the app and that file differ with no record, fix the app or ask; do not change the file to match the app.
- A pull request that adds something people do in the app (a feature, a menu item) says in one line whether the `upaa` command needs it too, for Claude Code or a script in a pane, and why. If it does, ask the user about its name and how it works before adding it, since 1.0 promises to keep both; then `--help`, the README and the skill (`Resources/claude-plugin/`) change in the same pull request.
- Keep a pull request a draft while more pushes to it are coming, since the CI Macs are few. When the review finds something to fix, make it a draft again, which stops its tests, and mark it ready once the fix is pushed. Mark it ready for a push whose `screens` result is needed: a failing test there to show first, or pictures to look at.
- Every push to a pull request that is not a draft gets a Claude review (`.github/workflows/review.yml`, guidelines in `.github/review.md`). It ends with a verdict and puts the label `ready-to-merge` or `needs-human` on the pull request. The label is the review's view; Claude decides the merge as below.
- Claude merges its own pull request without asking when all of these hold: on the latest commit the `review` workflow finished and `test` passed, every 重大 finding is fixed, every 要修正 one is fixed or answered with evidence that it is wrong (a line of code, the spec, or a test run; as the user chose on 2026-12-22) in a comment on the pull request itself, since the next review cannot read replies to inline findings, each 軽微 one is fixed or answered, Claude judges that the change will not cause a bug, and the user has asked for nothing on it that is still open. This holds whatever the label (`needs-human` too) and for changes to workflows and this file, as the user chose on 2026-12-01. This and the automatic release (see "Version and release") are the exceptions to asking before publishing (see "Rules to follow"). Then it checks that `test` passes on `main`: for its commit, or for a later one when its own run was cancelled.
- Otherwise the user decides: when Claude cannot judge that it is safe, a 重大 finding looks wrong, or the pull request needs a design or spec choice, deleting something outside the code (a release, a tag, data, or a branch other than a merged pull request's own), adding or changing a secret or which workflow gets one, or a repository setting. Ask with the reasons. Fix findings and push, so the review runs again, rather than asking about them.

## Version and release

- The version is written only in `.version` of `build.zig.zon`. Zig code, Swift (`upaa --version`, update check), and the `.app`'s `Info.plist` take it from there. Do not write the number anywhere else. Only the release changes it: between releases, `main` has the version of the previous release.
- A release starts by itself: `.github/workflows/release.yml` runs after the `test` run for every push to `main`, when an issue is closed or leaves a milestone, and once a day, and goes on only when the release is due (see below). It can also be run by hand (`gh workflow run release.yml`). It takes the number from the name of the next milestone (see below), writes it into `build.zig.zon` on `main` (unless `main` already has it), runs the tests, and creates the `v<number>` tag and the Release (zip and `SHA256SUMS`). Do not type the tag or the version by hand. The release notes are written by Claude (`anthropics/claude-code-action`) from the pull requests merged since the previous tag (needs the `CLAUDE_CODE_OAUTH_TOKEN` repository secret; without it the release has only GitHub's generated notes). A limit that the notes must name goes in the pull request's description after `Limits:`, several apart by `;`. When the notes seem to lack one, the issue "<version> のリリースノートに、制限の抜けがないか見てください" opens after the release (`scripts/release-limits.py`; it finds a missing sentence, not a wrong one); only the user can change notes that are out. After the release it calls `.github/workflows/bump-version.yml`, which closes the released milestone and opens the next patch one.
- Which part to bump: before 1.0, a release with any new feature, change users can see, or change that breaks how things worked (such as the config format) is minor; a release with only bug fixes is patch, and every item in its milestone has the label `bug`, a fixing pull request as well as its issue, since the label is not copied (`release.yml` stops a patch release otherwise, so a feature cannot go out as a patch by mistake). Breaking changes go under their own heading in the release notes. From 1.0, breaking changes are major. Reason: users can tell from the number whether an update changes how upaa behaves.
- Releases are planned with GitHub milestones, each named after a version (such as `0.5.0`). The next milestone is the open one with the lowest version, and it holds the issues and pull requests that change the app for the next release. Milestones for later versions may be open too, for work already decided for that version; the workflows look only at the next one, and a later one becomes the next when the releases before it are out. Put an issue in a milestone only when it is decided that it goes in that release, not by default when opening it; when unsure, leave it out. A pull request that changes the app goes in the next milestone when opened, since merging it ships it in the next release; one for later has no milestone or a later one, and stays unmerged. An issue of a later milestone that is completed early ships in the next release and does not count toward its own milestone's release. Changes that users do not see (CI, docs, investigations) need none and can merge at any time.
- When the next milestone is a patch version and gets an item that needs minor (or major), ask the user, then run `gh workflow run bump-version.yml -f part=minor` (or `major`). Every run of `bump-version.yml` by hand waits for the user's OK, as they chose on 2026-12-01. It renames the milestone to the previous release with that part bumped, and changes only milestones. If a milestone with that name already exists (open or closed), it stops instead: move the items into that milestone, open it if it is closed, and close the patch one. After each release it opens the next patch milestone only when no later milestone is open; otherwise the lowest later one becomes the next. Running it again changes nothing, and it never lowers the milestone, so two pull requests that both need minor can both run it.
- Merge order inside a milestone: pull requests that change CI or the rules first, then the app's, one at a time when they touch the same files, updating the next one to the latest `main` after each merge.
- The release is due when the next milestone has nothing open and ships at least one pull request merged or issue completed since the previous release. It then goes out without asking, as the user chose in #112, so merging or closing the milestone's last item publishes it. Say so in the chat before that merge or close. `release.yml` stops instead if a pull request merged since the previous tag is in another open milestone, the version is not above the previous tag, a patch version ships an item without `bug`, or a test or the build fails; it then opens an issue "<version> のリリースが止まっています" labelled `status: blocked` with the reason. Fix the cause and close that issue. It also stops when `main` moves while it writes the version; the run for the new commit then releases, and the issue can be closed. When the release went out but the milestone step after it failed, the issue is "<version> のマイルストーン更新が止まっています": with the user's OK, run `gh workflow run bump-version.yml -f part=patch`, which closes the released milestone and opens the next one. To have each release wait for the user, add them as a required reviewer of the `release` environment in the repository settings. Run `release.yml` by hand only when the user says so, because a release cannot be taken back.
- Install is via `install.sh` (`curl ... | sh`, tested by `tests/install.sh`). It places `~/Applications/upaa.app` and `~/.local/bin/upaa`. The contents of the `upaa` command come from `scripts/upaa-launcher.sh`. Its `upaa update [--force] [<tag>]` installs that release (default: the latest) where the app is, with that tag's `install.sh`, and does nothing when the app is already that version unless `--force` (tested by `tests/update.sh`).
- The update check at startup is `Sources/UpaaKit/App/UpdateCheck.swift`. It queries GitHub at launch, every hour while the app runs and when About upaa opens, and shows the notice from the toolbar. Its Update and Restart (also in the upaa menu), after asking, installs that release where the app is (`upaa update <tag>`, with that tag's `install.sh`) and opens the app again; a copy in a checkout's `build/` shows the command instead.

## Rules to follow

- Function names and usage for libghostty-vt follow the header at tag `vt-1.1.0` (`include/ghostty/vt/`) and `example/c-vt-*`, which are authoritative (docs: https://lib.ghostty.org/vt/). Ghostling is pinned to a commit from before 1.0 and calls functions that do not exist in 1.1.0.
- In reports, separate confirmed facts from guesses. Do not write that something "works" if it was not run.
- For operations involving external downloads, publishing, deletion, or overwriting, show the target and impact and get the user's confirmation before doing them.
- Do not have the user enter credentials such as private keys or tokens.

## Status labels and waiting for CI

Each open pull request, and each open issue that is worked on without a pull request, has one `status:` label, so its state shows in the list without reading the thread. An open issue with none is not started.

- `status: in-progress`: being written or fixed.
- `status: wait-review`: waiting for CI or the Claude review.
- `status: wait-owner`: waiting for the user (a choice, a check on the Mac, or an OK to merge). The last comment says what.
- `status: blocked`: waiting on something else, such as another pull request. The last comment says what.

- While a pull request is open, the label is on it, not on its issue. Closed items need no change.
- Change the label in the same step that changes the state. Use `gh api repos/Matuyuhi/upaa/issues/<N>/labels` (POST to add, DELETE `.../labels/<name>` to remove); a tool that sets the whole list must keep the other labels.
- All open items by state, in one command:

  ```
  gh api --paginate 'repos/Matuyuhi/upaa/issues?state=open&per_page=100' --jq '.[] | "\([.labels[].name|select(startswith("status: "))][0] // "not started")\t#\(.number) \(if .pull_request then "PR" else "issue" end) \(.title)"' | sort
  ```

- After a push, wait until its run is listed before marking the draft ready: when both come at once, the run that is cancelled can stay the newest `test`, and its red one stops the merge until it is run again.
- After a push, and after marking a draft ready, wait for CI and the review in the same turn instead of ending it. The runs take a few seconds to appear; run the command again if it times out. Then check that each run's conclusion is `success`; a draft's `review` succeeds without a review or a label. A run cancelled by marking the draft ready, or by making the pull request a draft again, leaves a red `test (draft)` or `test`, which does not count: look at the newest `test`. A green `test (draft)` says nothing about the tests when the pull request was made a draft again, since that runs none.

  ```
  sha=$(git rev-parse HEAD); sleep 30; while gh run list -c "$sha" --json status --jq '.[].status' | grep -qv completed; do sleep 20; done; gh run list -c "$sha"
  ```

  `gh pr checks <N> --watch` does the same on the Mac, but not in Claude Code cloud sessions, which have no GitHub GraphQL.
- If a run fails, read it (`gh run view <id> --log-failed`), fix the cause, push, and wait again. Ask the user only when the fix needs them.
