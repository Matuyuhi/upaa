# Security policy

## Supported versions

upaa is before 1.0, and only the latest release gets security fixes. A fix ships in the next release; older releases are not patched. To update, use Update and Restart in the app or run `upaa update`.

## Reporting a vulnerability

Please do not report a vulnerability in a public issue, pull request or discussion.

Report it privately at [Report a vulnerability](https://github.com/Matuyuhi/upaa/security/advisories/new) on this repository's Security tab. If that page is not available, open an issue that only asks for a private way to report, with no details of the problem.

Please include:

- the upaa version (`upaa --version`) and the macOS version
- what an attacker can do, and what they need first (for example, output printed in a pane, a config file, or a process running as you)
- steps to reproduce, or a proof of concept
- whether the problem is in upaa itself or in a library it uses, such as libghostty-vt

A problem in libghostty-vt itself is best reported to [Ghostty](https://github.com/ghostty-org/ghostty/security) as well.

## Scope

In scope: the app, the `upaa` command, `install.sh` and the update it runs, the shell integration files, and remote control (`remote-control = true`).

Out of scope: anything that needs an attacker who can already run programs as your user, since such a program can change your config or files directly. The README says the same of remote control.

## After you report

You will get a reply in the private report. Once a fix is released, the advisory is published with credit to you, unless you ask not to be named.
