import sys, collections, statistics as st
d = collections.defaultdict(list)
for line in open(sys.argv[2]):
    mark, what, kind, ms = line.split()
    d[mark, what, kind].append(float(ms))
for k, v in sorted(d.items()):
    v.sort()
    print("TIME", sys.argv[1], *k, "n", len(v), "middle %.2f 90%% %.2f max %.2f" % (st.median(v), v[min(len(v) - 1, int(len(v) * .9))], v[-1]))
