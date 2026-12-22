TOOLS="ax"; . .github/tmp-mac/lib.sh
login /bin/zsh
defaults delete com.matuyuhi.upaa 2>/dev/null; echo 'claude-keep-awake = true' > "$W/config/upaa/config"
by() { pmset -g | grep "sleep prevented" | head -1; }
echo "before: $(by)"
start; pmset -g assertions | grep -i "pid $pid" || echo "none held at first"
W="$W" python3 - <<'P'
import os
open(os.environ["W"] + "/work.sh", "w").write("printf '\\033]7501;state=working:app=claude-code\\a'; sleep 1500; touch %s/done\n" % os.environ["W"])
P
type_ "sh $W/work.sh"; enter; sleep 3
held() { pmset -g assertions | grep "pid $pid(" ; }
held || echo "NOT HELD"; echo "while it works: $(by)"
t0=$(date +%s); missing=0; looks=0
while [ ! -e "$W/done" ] && [ $(($(date +%s) - t0)) -lt 1600 ]; do
  looks=$((looks + 1)); line="$(held)" || { missing=$((missing + 1)); echo "missing at $(($(date +%s) - t0))s"; }
  [ $((looks % 30)) != 1 ] || echo "$(($(date +%s) - t0))s: $line"
  sleep 5
done
echo "at the end: $(by)"; echo "looked $looks times over $(($(date +%s) - t0))s, missing $missing"
sleep 4; echo "after: $(by)"; held && echo "STILL HELD" || echo "let go after the work"
pmset -g log | grep -i upaa | tail -10; pmset -g log | grep "Entering Sleep" | tail -3
stop
