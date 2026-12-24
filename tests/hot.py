# The heaviest functions of sample's main thread, over all tests and in one class's.
import collections, re, sys
total, whole, inside, leaf, leaf_in = 0, collections.Counter(), collections.Counter(), collections.Counter(), collections.Counter()
stack, on, kept = [], False, []
for line in open(sys.argv[1], encoding='utf-8', errors='replace'):
    if 'Thread_' in line:
        on = 'main-thread' in line or 'Main Thread' in line
        print(line.rstrip()[:200])
        stack = []
        continue
    if line.startswith('Total number in stack'): break
    m = re.match(r'^([ +!:|]*)(\d+) (.*?)  \(in (.*?)\)', line)
    if not on or not m: continue
    depth, count, name = len(m[1]), int(m[2]), f'{m[3]} [{m[4]}]'
    if count >= 25: kept.append(f'{depth} {count} {name[:200]}')
    while stack and stack[-1][0] >= depth: stack.pop()
    names = [s[1] for s in stack]
    picked = any(sys.argv[2] in n for n in names) or sys.argv[2] in name
    if not stack: total += count
    if stack:
        # What this takes is not the parent's own.
        leaf[stack[-1][1]] -= count
        if stack[-1][2]: leaf_in[stack[-1][1]] -= count
    leaf[name] += count
    if picked: leaf_in[name] += count
    if name not in names:
        whole[name] += count
        if picked: inside[name] += count
    stack.append((depth, name, picked))
for title, counter, most in (('all tests', whole, 90), (sys.argv[2], inside, 90), ('own time, all tests', leaf, 25), ('own time, ' + sys.argv[2], leaf_in, 25)):
    print('==', title, 'of', total)
    for name, count in counter.most_common(most): print(f'{count * 100 / max(total, 1):5.1f}% {name[:170]}')
print('== tree')
print('\n'.join(kept))
