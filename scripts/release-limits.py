# The limits that the release notes must name: those that a pull request's description lists after "Limits:" or "For the
# release notes:", apart by ";" or as a list. Run by the notes job of .github/workflows/release.yml.
#   list < pulls.md               prints each with a number: "704.2 only the last 200 lines go"
#   missing limits.md < answer    prints those of that list that are not in the notes: "- #704: only the last 200 lines go"
# The answer is Claude's: the notes, the sentence of the notes that says each limit, and the pull requests whose limits its
# instructions keep out of the notes. Checked is that the sentence is in the notes, not that it says what the limit does.
import json
import re
import sys

# At the start of a line or after a sentence, so that words about the marker ('the text after "Limits:"') are not one.
marker = re.compile(r"(?:^[-*> ]*|[.!?)] +)\**(?:Limits|For the release notes):\**\s+", re.M)


def listed(pulls):
    """Each limit in pulls.md by its number. "## #704 <title>" stands above each description there."""
    limits = {}
    parts = re.split(r"^## #(\d+) .*", pulls, flags=re.M)
    for request, description in zip(parts[1::2], parts[2::2]):
        texts = []
        for found in marker.finditer(description):
            paragraph = re.split(r"\n\s*\n", description[found.end():], maxsplit=1)[0]
            texts += (" ".join(text.split()) for text in re.split(r";\s+|^\s*[-*] ", paragraph, flags=re.M))
        limits.update((f"{request}.{at}", text) for at, text in enumerate(filter(None, texts), 1))
    return limits


def pull(number):
    """The pull request of the limit with this number."""
    return int(number.split(".")[0])


def plain(text):
    """The text without what may differ in a copy of it: Markdown's marks, line breaks and the last period."""
    return " ".join(re.sub(r"[*`_]", "", text).split()).rstrip(".")


def missing(limits, answer):
    """The limits with no sentence in the notes. A release whose answer is empty or cut off has no notes by Claude."""
    try:
        answer = json.loads(answer)
    except ValueError:
        return limits
    notes = plain(answer["notes"])
    said = ((limit["number"], plain(limit["sentence"])) for limit in answer["limits"])
    done = {number for number, sentence in said if sentence and sentence in notes}
    return {number: text for number, text in limits.items() if number not in done and pull(number) not in answer["kept_out"]}


if sys.argv[1] == "list":
    for number, text in listed(sys.stdin.read()).items():
        print(number, text)
else:
    with open(sys.argv[2]) as file:
        limits = dict(line.rstrip("\n").split(" ", 1) for line in file)
    for number, text in missing(limits, sys.stdin.read()).items():
        print(f"- #{pull(number)}: {text}")
