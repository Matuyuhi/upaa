"""Made-up transcripts, as large as those of long sessions: make.py <folder> <sessions> <MB each> <MB of one more>"""
import json, os, random, sys, time
folder, count, mb, large = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4])
share = float(sys.argv[5]); random.seed(7); os.makedirs(folder, exist_ok=True)
ja = "設定画面を直して、テストを足してから、もう一度ビルドします。差分の表示が遅いので、行の高さを先に決めておきます。".split("、")
en = "The panel keeps its width while the window is resized and the tests cover both ends of the range so nothing else changes here".split()
code = "\n".join("    let value%d = table.view(atColumn: %d, row: row) // %s" % (i, i % 3, " ".join(random.choices(en, k=6))) for i in range(4000))
def said(): return "。".join(random.choices(ja, k=random.randint(2, 12))) + " " + " ".join(random.choices(en, k=random.randint(5, 60)))
def line(o): return json.dumps(o, ensure_ascii=False, separators=(",", ":")) + "\n"
base = {"parentUuid": "0"*36, "isSidechain": False}; end = {"uuid": "0"*36, "timestamp": "2026-12-27T05:32:30.953Z", "cwd": "/Users/a/upaa", "sessionId": "0"*36, "version": "2.1.358"}
allowed = {"decision": "accept", "source": "config", "reasonType": "subcommandResults"}
def asked(): return {"decision": "accept", "source": "user_temporary", "grantScope": "once", "reasonCode": "unknown"}
def session(size, hit):
    out, n, k = [], 0, 0
    def add(o):
        nonlocal n
        l = line(o); out.append(l); n += len(l.encode())
    while n < size:
        k += 1
        add({**base, "type": "user", "message": {"role": "user", "content": said() + ("カーソルの点滅" if hit and k % 7 == 3 else "")}, "origin": {"kind": "human"}, **end})
        for _ in range(random.randint(2, 8)):
            add({**base, "message": {"type": "message", "role": "assistant", "content": [{"type": "text", "text": said()}], "usage": {"input_tokens": 10}}, "type": "assistant", **end})
            add({**base, "message": {"type": "message", "role": "assistant", "content": [{"type": "tool_use", "id": "t", "name": "Read", "input": {"file_path": "/Users/a/upaa/a.swift"}}]}, "type": "assistant", **end})
            a = random.randint(0, 200000); part = code[a:a + random.choice([500, 3000, 12000, 40000])]
            add({**base, "type": "user", "message": {"role": "user", "content": [{"tool_use_id": "t", "type": "tool_result", "content": part}]}, "toolUseResult": {"type": "text", "file": {"filePath": "a", "content": part}}, "toolResultScreened": False, "permissionDecision": asked() if random.random() < share else allowed, "session_id": "0"*36, "userType": "external", **end})
        add({"type": "api-request-blob", "message": {"role": "user", "content": [{"type": "text", "text": code[:9000]}]}})
    return "".join(out)
t = time.time(); talk = 0
kinds = [session(int(mb * 1e6), hit) for hit in (False, True, False, False)]
for i in range(count):
    open(f"{folder}/{i}.jsonl", "w").write(kinds[i % 4])
open(f"{folder}/{count}.jsonl", "w").write(kinds[0] * int(large / mb))
print("made in %.1f s" % (time.time() - t))
