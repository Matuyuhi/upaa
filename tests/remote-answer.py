# The upaa command against a stand-in for the app's socket (#65): it prints the answer only when all of it came, and
# exits with the answer's code. Then its options, and that a mistaken command line does not start the app.
# Run by scripts/test.sh with the path to the built executable.
import os
import re
import socket
import subprocess
import sys
import tempfile
import threading

binary = sys.argv[1]


def upaa(arguments, env, streams):
    """Runs upaa and reads what it prints, except where streams has it print elsewhere."""
    return subprocess.run([binary, *arguments], env=env, timeout=10,
                          **{"stdout": subprocess.PIPE, "stderr": subprocess.PIPE, **streams})


def run(answer, *arguments, **streams):
    """Runs upaa (read --pane 1 without arguments) against a socket that answers with these bytes. Returns the request and
    the result."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "s")
        server = socket.socket(socket.AF_UNIX)
        server.bind(path)
        server.listen(1)
        requests = []

        def serve():
            connection, _ = server.accept()
            data = b""
            while len(data) < 4 or len(data) < 4 + int.from_bytes(data[:4], "little"):
                chunk = connection.recv(65536)
                if not chunk:
                    break
                data += chunk
            requests.append(data[4:])
            connection.sendall(answer)
            connection.close()

        thread = threading.Thread(target=serve)
        thread.start()
        result = upaa(arguments or ["read", "--pane", "1"], {**os.environ, "UPAA_SOCKET": path}, streams)
        thread.join(5)
        server.close()
        return requests[0] if requests else None, result


def answer(code, text):
    return bytes([code]) + len(text).to_bytes(4, "little") + text


request, whole = run(answer(0, b"hello\n"))
assert request == b"read\0--pane\0" + b"1\0", request
assert (whole.returncode, whole.stdout, whole.stderr) == (0, b"hello\n", b""), whole

# A folder goes as an absolute path, since the app does not know where the command runs. Text to type stays as it is.
for arguments, sent in [
    (["new-tab", "--in", "src"], b"new-tab\0--in\0" + os.path.join(os.getcwd(), "src").encode() + b"\0"),
    (["split", "--in", "/usr", "--in", "src"], b"split\0--in\0/usr\0--in\0" + os.path.join(os.getcwd(), "src").encode() + b"\0"),
    (["split", "--in", ""], b"split\0--in\0\0"),
    (["send", "--in", "src"], b"send\0--in\0src\0"),
]:
    request, _ = run(answer(0, b""), *arguments)
    assert request == sent, (arguments, request)

_, refused = run(answer(1, b"upaa: no\n"))
assert (refused.returncode, refused.stdout, refused.stderr) == (1, b"", b"upaa: no\n"), refused

# The app gave up partway (the command was stopped for too long): an error, and none of the text.
_, cut = run(answer(0, b"hello\n")[:-2])
assert cut.returncode != 0 and cut.stdout == b"" and cut.stderr != b"", cut


def alone(*arguments, **streams):
    """Runs upaa with these arguments outside a pane. A timeout means the app started."""
    env = {key: value for key, value in os.environ.items() if key != "UPAA_SOCKET"}
    return upaa(arguments, env, streams)


zon = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build.zig.zon")).read()
version = re.search(r'\.version = "([^"]+)"', zon).group(1)
for flag in ["-v", "--version"]:
    shown = alone(flag)
    assert (shown.returncode, shown.stdout, shown.stderr) == (0, (version + "\n").encode(), b""), shown
for flag in ["-h", "--help"]:
    shown = alone(flag)
    assert shown.returncode == 0 and shown.stdout.startswith(b"usage: upaa") and shown.stderr == b"", shown

# A mistyped option or command, or an option without its value: the usage, exit code 2, and no app.
for arguments in [["--hepl"], ["-x"], ["-V"], ["lsit"], ["--snapshot"], ["-AppleLanguages", "(en)", "--bogus"], ["-psn_0_1", "-x"]]:
    wrong = alone(*arguments)
    assert wrong.returncode == 2 and wrong.stdout == b"" and wrong.stderr.startswith(b"usage: upaa"), (arguments, wrong)


def closed(stream):
    """For stdout or stderr whose reader is gone, as head is once it has its lines. SIGPIPE, which would end upaa then, is
    ignored, as in a GitHub Actions job."""
    reader, writer = os.pipe()
    os.close(reader)
    return {stream: writer, "restore_signals": False}


# A reader that closes first ends nothing but the printing (#515).
for code, stream in [(0, "stdout"), (1, "stderr")]:
    _, unread = run(answer(code, b"hello\n"), **closed(stream))
    assert unread.returncode == code and not unread.stdout and not unread.stderr, (stream, unread)
unread = alone("lsit", **closed("stderr"))
assert unread.returncode == 2 and unread.stdout == b"", unread

# Output that cannot be written for another reason is an error, so that a file cut short does not pass for a whole one.
with open(os.devnull, "rb") as unwritable:
    _, lost = run(answer(0, b"hello\n"), stdout=unwritable)
assert lost.returncode == 1 and lost.stderr.startswith(b"upaa: "), lost

print("upaa command: all passed")
