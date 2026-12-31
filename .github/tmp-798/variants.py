"""Copies of reopen-tabs.sh that say what the kill left, with the screens_kept of today (old) and the fixed one (new)."""
import pathlib
folder = pathlib.Path('tests/screens')
text = (folder / 'reopen-tabs.sh').read_text()
def swap(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)
swap('''  mkdir -p "$closed"
  kept="$(ls "$closed")"
''', '''  mkdir -p "$closed"
  if [ "$way" = kill ]; then
    ids="$(defaults export "$domain" - | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' | sort -u)"
    echo "RESULT screens at the kill: $(ls "$closed" | wc -l) files, $(ls "$closed" | grep -cxF "$ids") named after their tabs"
    [ -z "$recorder" ] || wait "$recorder" || true
  fi
  kept="$(ls "$closed")"
''')
swap('''    [ "$restored" -eq 7 ] ||''', '''    echo "RESULT $restored of 7 shells have the screen from before"
    [ "$restored" -eq 7 ] ||''')
swap('''      # The screens are written 30 seconds after''', '''      rm -f "$work/killed"
      perl .github/tmp-798/first.pl "$closed" "$work/killed" "${KILL_AT_ONCE:+$pid}" & recorder=$!
      # The screens are written 30 seconds after''')
swap('''      reached screens_kept 4 under-763 || reached screens_kept 4 under-763 || reached screens_kept 4 under-763 ||
        wrong 'the screens were not kept while upaa asked'
      kill -9 "$pid" ;;''', '''      if [ -n "${KILL_AT_ONCE:-}" ]; then
        wait "$recorder"; recorder=
      else
        reached screens_kept 4 under-763 || reached screens_kept 4 under-763 || reached screens_kept 4 under-763 ||
          wrong 'the screens were not kept while upaa asked'
        kill -9 "$pid"; : > "$work/killed"
      fi ;;''')
(folder / 'try-old.sh').write_text(text)
swap('''screens_kept() { [ "$(find "$closed" -type f 2>/dev/null | wc -l)" -eq "$1" ] && grep -qrF "$2" "$closed"; }
''', pathlib.Path('.github/tmp-798/fixed.sh').read_text())
(folder / 'try-new.sh').write_text(text)
