# Prints the main thread's call tree of a sample file down to what takes 1% of the samples.
import re, sys
out, on, total = [], False, 0
for line in open(sys.argv[1], errors="replace"):
    m = re.match(r"^( *[+!:| ]*)(\d+) (.*)$", line.rstrip())
    if not m: 
        if on and line.startswith("Total number"): break
        continue
    depth, n, what = len(m[1]), int(m[2]), m[3]
    if depth <= 4: on = True; total = n
    if not on or n < max(3, total * 0.004): continue
    if "Thread_" in what or depth < 90: out.append(f"{m[1]}{n} {re.sub(r'  .in .*?. .*', '', what)[:150]}")
print("\n".join(out[:420]))
