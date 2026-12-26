# Sums the linked sizes by object file or library.
import re, sys
from collections import Counter
objects, sizes, part = {}, Counter(), None
for line in open(sys.argv[1], errors="replace"):
    if line.startswith("# "): part = line; continue
    if part and part.startswith("# Object files"):
        m = re.match(r"\[ *(\d+)\] (.*)", line)
        if m: objects[m[1]] = m[2]
    elif part and part.startswith("# Address") or part and part.startswith("# Symbols"):
        m = re.match(r"0x\w+\s+0x(\w+)\s+\[ *(\d+)\] (.*)", line)
        if m: sizes[m[2]] += int(m[1], 16)
        if m and int(m[1], 16) > 9000: print("BIG", int(m[1], 16), objects.get(m[2], "?")[-40:], m[3][:90])
for key, n in sizes.most_common(25): print("OBJ", n, objects.get(key, "?")[-90:])
