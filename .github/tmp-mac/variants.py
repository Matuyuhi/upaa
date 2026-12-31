# TEMPORARY: composing.sh as on main and as in this change, with a text and keys that lose it often (#687).
import re, sys
def one(source, target, short):
    s = open(source).read()
    def sub(old, new, count=1):
        nonlocal s
        assert old in s, (target, old)
        s = s.replace(old, new, count)
    sub('swiftc -o "$work/input" tests/screens/input-source.swift', 'cp /tmp/bin/input "$work/input"')
    sub('swiftc -o "$work/frames" tests/screens/window-frames.swift', 'cp /tmp/bin/frames "$work/frames"')
    sub('\nlog_private_text\n', '\n')
    sub('{ what_the_input_method_did || true; stop', '{ stop')
    if 'converts() {' in s:
        sub('converts() { [ -n "$(candidates)" ] ||', 'converts() { [ -n "$(candidates)" ] || echo try >> "$work/tries"; [ -n "$(candidates)" ] ||')
        sub("reached converts ||", "from=$(perl -MTime::HiRes=time -e 'print time'); reached converts ||")
        sub("press 'key code 53' 'key code 53' 'key code 36'\n", "echo \"READY after $(perl -MTime::HiRes=time -e \"printf '%.1f', time - $from\") s, $(wc -l < \"$work/tries\") tries, $(candidates | tr '\\n' ';')\"\npress 'key code 53' 'key code 53' 'key code 36'\n")
    if short:
        s = re.sub(r'for key in 46 31 [0-9 ]*;', 'for key in 3 32 5 32 0 34 49 49;', s)
        s = re.sub(r'\n  reached over_window \|\| stop .*', '', s, count=1)
        s = re.sub(r'\nshoot "\$pictures/composing.png".*', '', s)
        s = re.sub(r'(\necho "ok: composed \$\(cat "\$work/entered"\)")', r'\1\nexit 0', s)
    open(target, 'w').write(s)
one('.github/tmp-mac/old.sh.txt', 'tests/screens/old-short.sh', True)
one('tests/screens/composing.sh', 'tests/screens/new-short.sh', True)
one('.github/tmp-mac/old.sh.txt', 'tests/screens/old-full.sh', False)
one('tests/screens/composing.sh', 'tests/screens/new-full.sh', False)
