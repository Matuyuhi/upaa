# scripts/release-limits.py, which finds the limits that a release's notes leave out: what counts as a limit in the
# pull requests' descriptions, and which of them it then misses in Claude's answer.
# Run by scripts/test.sh from the repository's root.
import json
import subprocess
import sys
import tempfile


def run(given, *arguments):
    """The lines that the script prints for this input."""
    command = [sys.executable, "-I", "scripts/release-limits.py", *arguments]
    return subprocess.run(command, input=given, stdout=subprocess.PIPE, text=True, check=True).stdout.splitlines()


def check(what, got, expected):
    if got != expected:
        sys.exit(f"{what}: {got}, expected {expected}")


# Each description with the limits that it lists.
for description, expected in [
    ("", []),
    ("Before: a.\n\nAfter: b.", []),
    ("Limits: a, not b.\n\nBefore: c.", ["a, not b."]),
    ("It does a. Limits: b; c\nd; e.", ["b", "c d", "e."]),
    ("It does a. For the release notes: b.\r\n\r\nBefore: c.\r\n", ["b."]),
    ("**Limits:**\n\n- a\n- b\n  c\n\nTests: d.", ["a", "b c"]),
    ("### Limits:\n\n* a\n* b", ["a", "b"]),
    ("- Limits: a; b\n- Tests: c", ["a", "b"]),
    ("It does a (Limits: b).", ["b)."]),
    ("Limits: a. For the release notes: b.\n\nLimits: c.", ["a", "b.", "c."]),
    ("Limits:", []),
    # Words about the marker.
    ('What stands after "Limits:" goes in the notes. "Limits:" and `For the release notes:` are looked for.', []),
]:
    printed = run(f"## #7 title. Limits: x\n\n{description}\n\n## #12 other\n\nLimits: z", "list")
    check(repr(description), printed, [f"7.{at} {text}" for at, text in enumerate(expected, 1)] + ["12.1 z"])
check("no pull requests", run("", "list"), [])

notes = "### Added\n- `upaa x` does a. It works in **zsh**\n  only.\n\n### Fixed\n- b."
with tempfile.NamedTemporaryFile("w") as limits:
    limits.write("7.1 only zsh: no fish\n12.1 not over ssh\n")
    limits.flush()
    # The sentences that Claude gives for 7.1, with #12 kept out, and whether 7.1 is then missing.
    for sentences, expected in [
        (["It works in zsh only."], []),
        (["It works in `fish` only.", "It works in **zsh** only"], []),
        (["It works in fish only."], ["- #7: only zsh: no fish"]),
        ([""], ["- #7: only zsh: no fish"]),
        ([], ["- #7: only zsh: no fish"]),
    ]:
        said = [{"number": "7.1", "sentence": sentence} for sentence in sentences]
        answer = json.dumps({"notes": notes, "limits": said, "kept_out": [12]})
        check(sentences, run(answer, "missing", limits.name), expected)
    # Without an answer that can be read, only the pull requests are named.
    for unreadable in ["", answer[:-1]]:
        check(repr(unreadable), run(unreadable, "missing", limits.name), ["- #7", "- #12"])

print("The limits in the release notes: passed")
