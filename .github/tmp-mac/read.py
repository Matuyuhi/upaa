# Asks the terminal for the clipboard (OSC 52) each time the file "ask" shows up, and writes down all it gets.
import base64, os, re, select, sys, time, tty
work = sys.argv[1]
tty.setraw(0)
os.write(1, b'\x1b[?2004h')
open(work + '/ready', 'w').close()
got = b''
while True:
    if os.path.exists(work + '/ask'):
        os.remove(work + '/ask')
        got = b''
        os.write(1, b'\x1b]52;c;?\x07')
    if select.select([0], [], [], 0.1)[0]:
        got += os.read(0, 65536)
        answer = re.search(rb'\x1b\]52;c?;([A-Za-z0-9+/=]*)(\x07|\x1b\\)', got)
        paste = re.search(rb'\x1b\[200~(.*?)\x1b\[201~', got, re.S)
        for kind, text in (('osc52', answer and base64.b64decode(answer[1])), ('paste', paste and paste[1])):
            if text is not None:
                with open(work + '/new', 'w') as f: f.write(kind + ' ' + repr(text.decode()))
                os.rename(work + '/new', work + '/' + kind)
                got = b''
