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
    ("Limits: a.\n\nFor the release notes: b.", ["a.", "b."]),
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
    everything = ["- #7: only zsh: no fish", "- #12: not over ssh"]
    # The sentences that Claude gives for 7.1, with #12 kept out, and whether 7.1 is then missing.
    for sentences, expected in [
        (["It works in zsh only."], []),
        (["It works in `fish` only.", "It works in **zsh** only"], []),
        (["It works in fish only."], everything[:1]),
        ([""], everything[:1]),
        ([], everything[:1]),
    ]:
        said = [{"number": "7.1", "sentence": sentence} for sentence in sentences]
        answer = json.dumps({"notes": notes, "limits": said, "kept_out": [12]})
        check(sentences, run(answer, "missing", limits.name), expected)
    for answer in ["", answer[:-1], json.dumps({"notes": "", "limits": [], "kept_out": []})]:
        check(repr(answer), run(answer, "missing", limits.name), everything)

print("The limits in the release notes: passed")
