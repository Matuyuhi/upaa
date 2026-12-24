#!/bin/bash
# TEMPORARY: the first text of composing.sh, in a new app each time: with the key for hiragana and without, in turn, for $1
# seconds. With "restart", with a new process of the input method each time too.
python3 - <<'P'
s = open("tests/screens/composing.sh", encoding="utf8").read()
def swap(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
swap('stop() { echo "$1"; exit 1; }', '''stop() {
  echo "STOPPED $1"
  for file in "$work"/entered* "$work"/again "$work"/last; do [ -e "$file" ] && echo "FILE $(basename "$file") $(od -An -tx1 "$file" | tr -d '\\n')"; done
  echo "INPUT $("$work/input")"
  screencapture -x "$work/stop.png"
  sips -s format jpeg -s formatOptions 50 --resampleWidth 900 "$work/stop.png" --out "$work/stop.jpg" > /dev/null
  echo "JPEG-$KIND-$ROUND $(base64 < "$work/stop.jpg" | tr -d '\\n')"
  exit 1
}''')
swap('''echo "ok: composed $(cat "$work/entered")"
''', '''echo "ok: composed $(cat "$work/entered")"
exit 0
''')
swap("press 'key code 38 using {control down}'\n", "[ \"$KIND\" != key ] || press 'key code 38 using {control down}'\necho \"EV the key is pressed\"\n")
open("tests/screens/first.sh", "w", encoding="utf8").write(s)
P
mkdir -p shots
n=0
while [ "$SECONDS" -lt "$1" ]; do
  n=$((n + 1)); [ $((n % 2)) = 1 ] && KIND=key || KIND=plain
  export KIND ROUND=$n
  [ "${2:-}" != restart ] || pkill JapaneseIM
  echo "##### $n $KIND"
  if bash tests/screens/first.sh shots > "shots/$n.txt" 2>&1; then echo "ROUND $n $KIND passed $(grep -o 'ok: composed.*' "shots/$n.txt")"
  else echo "ROUND $n $KIND FAILED"; cat "shots/$n.txt"; fi
done
cat shots/1.txt
echo "ROUND end"
