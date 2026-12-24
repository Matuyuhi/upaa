# Starts the real Claude Code in a pty and gives it the pastes upaa sends, with an image alone on the clipboard.
import fcntl, json, os, pty, re, select, shutil, struct, subprocess, tempfile, termios, time
home = os.path.realpath(tempfile.mkdtemp()); work = home + "/w"; os.makedirs(home + "/.claude"); os.makedirs(work)
key = "sk-ant-dummy-for-local-test-0000000000000000"
json.dump({"hasCompletedOnboarding": True, "theme": "dark", "customApiKeyResponses": {"approved": [key[-20:]], "rejected": []},
           "projects": {work: {"hasTrustDialogAccepted": True, "hasCompletedProjectOnboarding": True}}}, open(home + "/.claude.json", "w"))
env = {**os.environ, "HOME": home, "TERM": "xterm-256color", "TERM_PROGRAM": "upaa", "ANTHROPIC_BASE_URL": "http://127.0.0.1:9", "ANTHROPIC_API_KEY": key,
       "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_AUTOUPDATER": "1"}
image = os.path.abspath("tests/snapshots/styles.png")
shutil.copy(image, work + "/two words.png")
clip = lambda s: subprocess.run(["osascript", "-e", s], check=True)
pid, fd = pty.fork()
if pid == 0:
    os.chdir(work); os.execvpe("claude", ["claude"], env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 150, 0, 0))
def pump(seconds, until=None):
    out = b""; end = time.time() + seconds
    while time.time() < end and not (until and until in out):
        if select.select([fd], [], [], 0.05)[0]:
            data = os.read(fd, 65536); out += data
            for ask, answer in ((b"\x1b[c", b"\x1b[?62;22;52c"), (b"\x1b[?u", b"\x1b[?0u")):
                for _ in range(data.count(ask)): os.write(fd, answer)
    return " ".join(re.sub(r"\x1b\[[0-9;?<>=]*[a-zA-Z]|\x1b\][^\x07\x1b]*(\x07|\x1b\\)", " ", out.decode("utf8", "replace")).split())
print("start:", pump(12)[-300:])
def paste(label, text):
    os.write(fd, b"\x1b[200~" + text.encode() + b"\x1b[201~"); print(f"== {label}:", pump(8)[:400], flush=True)
clip("set the clipboard to \"words\""); paste("empty paste, text on the clipboard", "")
clip(f'set the clipboard to (read POSIX file "{image}" as «class PNGf»)')
for n in (1, 2, 3): paste(f"empty paste, an image alone, {n}", "")
paste("path of an image", work + "/two\\ words.png")
os.kill(pid, 9)
