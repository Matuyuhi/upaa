# upaa-askpass, which ssh runs for its questions (#540), against a stand-in for the app's socket: it passes the question on,
# prints only the answer, and prints nothing and fails without one, so that ssh goes on as without a password.
# Run by scripts/test.sh with the path to the program in the built app.
import os
import socket
import subprocess
import sys
import tempfile
import threading

program = sys.argv[1]
question = "Enter passphrase for key '/a b': "


def run(answer, *arguments, **environment):
    """Runs the program against a socket that answers with these bytes, or none with None. Returns the request and the result."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "s")
        requests = []
        server = None
        if answer is not None:
            server = socket.socket(socket.AF_UNIX)
            server.bind(path)
            server.listen(1)
            server.settimeout(10)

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
        clean = {key: value for key, value in os.environ.items() if key != "SSH_ASKPASS_PROMPT"}
        result = subprocess.run([program, *arguments], env={**clean, "UPAA_ASKPASS_SOCKET": path, **environment},
                                capture_output=True, timeout=10)
        if server:
            thread.join(5)
            server.close()
        return requests[0] if requests else None, (result.returncode, result.stdout, result.stderr)


def answer(code, text):
    return bytes([code]) + len(text).to_bytes(4, "little") + text


secret = "open sesame あ".encode()
request, result = run(answer(0, secret), question)
assert request == question.encode() + b"\0\0", request
assert result == (0, secret + b"\n", b""), result
request, _ = run(answer(0, b"yes"), "Allow?", SSH_ASKPASS_PROMPT="confirm")
assert request == b"Allow?\0confirm\0", request

failed = (1, b"", b"")
for case, given in [("cancelled", answer(1, b"")), ("cut off", answer(0, secret)[:-2]), ("nothing", b""), ("no app", None)]:
    _, result = run(given, question)
    assert result == failed, (case, result)
result = subprocess.run([program], capture_output=True, timeout=10)
assert (result.returncode, result.stdout) == (1, b""), result
result = subprocess.run([program, question], env={k: v for k, v in os.environ.items() if k != "UPAA_ASKPASS_SOCKET"},
                        capture_output=True, timeout=10)
assert (result.returncode, result.stdout) == (1, b""), result
