# The app's English text against its Japanese (Resources/ja.lproj/Localizable.strings): text without Japanese shows in
# English in a Japanese app, and Japanese whose English has changed is never used. Neither fails the build.
# Run by scripts/test.sh.
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
strings_file = root / "Resources/ja.lproj/Localizable.strings"

# Where Swift takes a literal as text to translate, and where App Intents do: titles, descriptions, and the names of an
# enum's cases or the words of its errors.
localized = re.compile(r'String\(localized:\s*(?=")')
localized_for_intents = re.compile(
    r'(?:LocalizedStringResource|TypeDisplayRepresentation)\s*=\s*(?=")|IntentDescription\((?=")'
    r'|@(?:Parameter|Property)\(title:\s*(?=")|^\s*(?:case )?\.\w+:\s*(?="[^"\n]*",?$)', re.M)
escapes = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}
# %@, %lld, %1$@. Which of them a text has depends on the type of what it inserts, which the source does not say here, so
# a key with %@ for an Int is not found: the review looks at that (.github/review.md).
placeholder = re.compile(r"%(?:\d+\$)?(?:@|l*[dux]|l*f)")


def literal(source, start):
    """The Swift string literal at start, each \\(…) in it as %@."""
    block = source.startswith('"""', start)
    end = '"""' if block else '"'
    at, text = start + len(end), ""
    while not source.startswith(end, at):
        if source[at] != "\\":
            text += source[at]
            at += 1
        elif source[at + 1] == "(":
            at = after_interpolation(source, at + 2)
            text += "%@"
        elif source[at + 1] == "\n":
            text += "\\\n"
            at += 2
        else:
            text += escapes[source[at + 1]]
            at += 2
    if not block:
        return text
    lines = text.split("\n")
    indent = len(lines[-1])
    return "\n".join(line[indent:] for line in lines[1:-1]).replace("\\\n", "")


def after_interpolation(source, at):
    """Past the ) that ends an interpolation, which may hold parentheses and literals of its own."""
    depth = 1
    while depth:
        if source[at] == '"':
            at = source.index('"', at + 1)
        depth += {"(": 1, ")": -1}.get(source[at], 0)
        at += 1
    return at


english = {}
for path in sorted((root / "Sources").rglob("*.swift")):
    source = path.read_text()
    matches = list(localized.finditer(source))
    if "import AppIntents\n" in source:
        matches += localized_for_intents.finditer(source)
    for match in matches:
        line = source.count("\n", 0, match.end()) + 1
        english.setdefault(literal(source, match.end()), f"{path.relative_to(root)}:{line}")

japanese = {}
problems = []
for key, value in re.findall(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', strings_file.read_text(), re.M):
    key, value = (re.sub(r"\\(.)", lambda e: escapes[e[1]], text) for text in (key, value))
    if key in japanese:
        problems.append(f"twice in {strings_file.name}: {key!r}")
    if sorted(p[-1] for p in placeholder.findall(key)) != sorted(p[-1] for p in placeholder.findall(value)):
        problems.append(f"the Japanese has other placeholders: {key!r}")
    japanese[key] = value

known = {placeholder.sub("%@", key) for key in japanese}
problems += [f"no Japanese: {key!r} ({place})" for key, place in english.items() if key not in known]
problems += [f"no such English text: {key!r}" for key in japanese if placeholder.sub("%@", key) not in english]
for problem in problems:
    print(problem, file=sys.stderr)
print(f"{len(english)} texts, {len(japanese)} translations")
sys.exit(1 if problems else 0)
