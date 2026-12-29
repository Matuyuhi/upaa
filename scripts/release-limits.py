# The limits that the release notes must name: those that a pull request's description lists after "Limits:" or "For the
# release notes:", apart by ";" or as a list. Run by the notes job of .github/workflows/release.yml.
#   list < pulls.md               prints each with a number: "704.2 only the last 200 lines go"
#   missing limits.md < answer    prints which of these the notes lack: "- #704: only the last 200 lines go"
# The answer is Claude's: the notes, the sentence of the notes that says each limit, and the pull requests whose limits its
# instructions keep out of the notes. Checked is that the sentence is in the notes, not that it says what the limit does.
import json
import re
import sys

# At the start of a line, a sentence or a parenthesis, so that words about the marker ('after "Limits:"') are not one.
marker = re.compile(r"(?:^[-*># ]*|[.!?)] +|\()\**(?:Limits|For the release notes):\**(?=\s)", re.M)


def listed(pulls):
    """Each limit in pulls.md by its number. "## #704 <title>" stands above each description there."""
    limits = {}
    parts = re.split(r"^## #(\d+) .*", pulls, flags=re.M)
    for request, description in zip(parts[1::2], parts[2::2]):
        texts = []
        for after in marker.split(description)[1:]:
            # They go on up to an empty line. Those in the marker's own line also end where a list goes on below it.
            end = r"\n\s*(\n|[-*] )" if after.split("\n")[0].strip() else r"\n\s*\n"
            paragraph = re.split(end, after.strip(), maxsplit=1)[0]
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
    """The limits with no sentence in the notes, one a line."""
    try:
        answer = json.loads(answer)
    except ValueError:
        # The release has no notes by Claude then, and which limits its instructions keep out of them is not known.
        return [f"- #{request}" for request in dict.fromkeys(pull(number) for number in limits)]
    notes = plain(answer["notes"])
    said = ((limit["number"], plain(limit["sentence"])) for limit in answer["limits"])
    done = {number for number, sentence in said if sentence and sentence in notes}
    done |= {number for number in limits if pull(number) in answer["kept_out"]}
    return [f"- #{pull(number)}: {text}" for number, text in limits.items() if number not in done]


if sys.argv[1] == "list":
    for number, text in listed(sys.stdin.read()).items():
        print(number, text)
else:
    with open(sys.argv[2]) as file:
        limits = dict(line.rstrip("\n").split(" ", 1) for line in file)
    for line in missing(limits, sys.stdin.read()):
        print(line)
