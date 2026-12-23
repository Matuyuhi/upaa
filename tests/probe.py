# TEMPORARY: what macOS says of how programs were started (#443).
import ctypes, os, struct, subprocess, sys, tempfile, time
lib = ctypes.CDLL("/usr/lib/libSystem.dylib", use_errno=True)

def args(pid, room=None):
    mib = (ctypes.c_int * 3)(1, 49, pid)
    size = ctypes.c_size_t(0)
    if room is None:
        if lib.sysctl(mib, 3, None, ctypes.byref(size), None, 0): return None
        room = size.value
    out = ctypes.create_string_buffer(room)
    size = ctypes.c_size_t(room)
    if lib.sysctl(mib, 3, out, ctypes.byref(size), None, 0): return None
    return out.raw[:size.value]

def name(pid):
    out = ctypes.create_string_buffer(256)
    n = lib.proc_name(pid, out, 256)
    return out.raw[:max(n, 0)]

def show(label, pid):
    raw = args(pid)
    if raw is None: return print(f"{label:34} proc_name={name(pid)!r} args unreadable")
    argc = struct.unpack("i", raw[:4])[0]
    path, _, rest = raw[4:].partition(b"\0")
    print(f"{label:34} proc_name={name(pid)!r} argc={argc} path={path!r} argv={rest.lstrip(bytes(1)).split(bytes(1))[:min(argc, 4)]!r} bytes={len(raw)}", flush=True)

def group(leader):
    found = subprocess.run(["ps", "-axo", "pid=,ppid="], capture_output=True, text=True).stdout.split("\n")
    pairs = [tuple(map(int, line.split())) for line in found if line.strip()]
    todo, seen = [leader], []
    while todo:
        pid = todo.pop(0); seen.append(pid)
        todo += [p for p, parent in pairs if parent == pid]
    return seen

def run(label, line, wait=3):
    child = subprocess.Popen(["script", "-q", "/dev/null", "/bin/zsh", "-fc", line + "; :"], cwd=folder,
                             stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(wait)
    for pid in group(child.pid)[1:]: show(label, pid)
    child.kill()
    subprocess.run(["pkill", "-P", str(child.pid)])

folder = tempfile.mkdtemp()
def put(file, text):
    with open(os.path.join(folder, file), "w") as f: f.write(text)
    os.chmod(os.path.join(folder, file), 0o755)

put("py-script", "#!/usr/bin/env python3\nimport time\ntime.sleep(60)\n")
put("sh-script", "#!/bin/sh\nsleep 60\n:\n")
put("titled", "#!/usr/bin/env node\nprocess.title = 'titled run ./a/b'\nsetTimeout(() => {}, 60000)\n")
put("package.json", '{"name": "x", "version": "1.0.0", "scripts": {"dev": "sleep 60"}}')
os.mkdir(os.path.join(folder, "a b"))
os.symlink("/bin/sleep", os.path.join(folder, "a b", "my sleep"))
subprocess.run(["npm", "install", "--prefix", folder + "/cc", "@anthropic-ai/claude-code"], stdout=subprocess.DEVNULL)
run("claude (npm)", "PATH=$PWD/cc/node_modules/.bin:$PATH; claude", 6)
run("python3", "python3 -c 'import time; time.sleep(60)'")
run("/usr/bin/python3", "/usr/bin/python3 -c 'import time; time.sleep(60)'")
run("./py-script", "./py-script")
run("./sh-script", "./sh-script")
run("./titled", "./titled")
run("npm run dev", "npm run dev")
run("path with spaces", "'a b/my sleep' 60")
run("zsh -l", "exec -l zsh -f")
run("sudo", "sudo -n sleep 60")
run("top", "top")
run("vi", "vi")
run("empty argv[0]", "exec -a '' sleep 60")
run("300 KB of arguments", "python3 -c 'import time; time.sleep(60)' $(head -c 300000 /dev/zero | tr '\\0' x)")

me = os.getpid()
whole = args(me)
print("whole", len(whole), "with room for half", args(me, len(whole) // 2) and args(me, len(whole) // 2)[:40])
for label, call in (("args", lambda: args(me)), ("proc_name", lambda: name(me))):
    start = time.perf_counter()
    for _ in range(20000): call()
    print(label, "microseconds each:", (time.perf_counter() - start) / 20000 * 1e6)
