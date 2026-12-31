# TEMPORARY: whether the lines that a program got have the text once and first.
import re, sys
kind, out = sys.argv[1:]
lines = re.findall(r"\[([^\]]*)\]", out)
full = [line for line in lines if re.search(r"[^\x00-\x7f]", line)]
if not out.startswith("LINES") or not lines: print("OTHER")
elif kind == "escape": print("ENTERED" if full else "ok")
elif not full: print("LOST")
elif len(full) > 1 or full[0] not in ("ふぐあい", "不具合", "ふぐ愛", "フグ愛", "フグアイ", "具合"): print("WRONG")
elif lines[0] != full[0]: print("EARLY")
else: print("ok")
