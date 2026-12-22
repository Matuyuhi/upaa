#!/bin/sh
# TEMPORARY, for #377: removed before this pull request is reviewed. Compares main with this branch, in turns.
set -eu
cd "$(dirname "$0")/.."
out="$PWD/build/measure"; rm -rf "$out"; mkdir -p "$out/config"
build() { CONFIG=release sh scripts/build-app.sh > "$out/build-$1.log" 2>&1 || { tail -40 "$out/build-$1.log"; exit 1; }; ditto build/upaa.app "$out/$1.app"; }
build after
git fetch -q --depth 1 origin main
git checkout -q FETCH_HEAD -- Sources core Resources Shaders
build before
defaults delete com.matuyuhi.upaa 2>/dev/null || true
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
keys() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" "$@"; }
type() { keys -e "tell application \"System Events\" to keystroke \"$1\"" -e 'tell application "System Events" to key code 36'; }
cat > "$out/claude.pl" <<'PERL'
use strict; use Time::HiRes qw(sleep time);
my ($what, $seconds) = @ARGV; my @spinner = map { chr } (0x2802, 0x2804, 0x2810, 0x2820, 0x2840, 0x2880);
binmode STDOUT, ':utf8'; $| = 1; my $end = time + $seconds;
for (my $i = 0; time < $end; $i++) {
  my $spin = $spinner[$i % @spinner];
  print "\e]0;$spin Fixing the build\a" if $what ne 'screen';
  if ($what ne 'title') {
    print "\e[6A" if $i;
    printf "\e[38;5;208m%s Working\x{2026} (%ds, %d tokens)\e[0m\e[K\n", $spin, $i / 10, $i * 37;
    print "\e[2m  line $_ of the block\e[0m\e[K\n" for 2 .. 6;
  }
  sleep 0.1;
}
PERL
run() { # app what label sample?
  type "perl $out/claude.pl $2 16; clear"; sleep 3
  b=$(cpu); s=$(perl -MTime::HiRes=time -e 'print time')
  sleep 10
  echo "$1 $3 $(perl -MTime::HiRes=time -e "printf '%.2f', ($(cpu) - $b) / (time - $s) * 100")" | tee -a "$out/r.txt"
  sleep 5
  if [ "$4" = 1 ]; then
    type "perl $out/claude.pl $2 14; clear"; sleep 2
    sample "$pid" 10 1 -file "$out/$1-$3.sample" > /dev/null 2>&1 || true
    sleep 4
  fi
}
for round in 1 2 3 4; do
  for app in before after; do
    XDG_CONFIG_HOME="$out/config" UPAA_NO_UPDATE_CHECK=1 "$out/$app.app/Contents/MacOS/upaa" -AppleLanguages '(en)' > /dev/null 2>&1 &
    pid=$!
    sleep 10
    prof=0; [ $round = 1 ] && prof=1
    run $app title title $prof
    run $app screen screen 0
    run $app both both 0
    for i in 1 2 3 4; do keys -e 'tell application "System Events" to keystroke "t" using command down'; sleep 1; done
    sleep 5
    run $app title title_5tabs 0
    kill $pid; wait $pid || true
    defaults delete com.matuyuhi.upaa 2>/dev/null || true
  done
done
sort "$out/r.txt" | awk '{ k = $1 " " $2; if (!(k in v)) n[++c] = k; v[k] = v[k] " " $3; s[k] += $3; m[k]++ } END { for (i = 1; i <= c; i++) printf "RESULT %s: mean %.2f (%s )\n", n[i], s[n[i]] / m[n[i]], v[n[i]] }'
for app in before after; do
  echo "=== $app call tree"
  awk '/Call graph/ { on = 1 } /Total number in stack/ { on = 0 } on' "$out/$app-title.sample" \
    | perl -ne 'if (/^([ +!:|]*)(\d+) (.*?)  \(in ([^)]*)\)/ and $2 >= 6) { printf "%s%d %s [%s]\n", " " x int(length($1) / 2), $2, substr($3, 0, 110), $4 }' | head -400
  echo "=== $app top of stack"
  sed -n '/Sort by top of stack/,/^$/p' "$out/$app-title.sample" | head -40
done
echo '{}' > "$out/results.json"
