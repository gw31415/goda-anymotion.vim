#!/usr/bin/env python3
"""Run test/run.vim in Vim or Neovim inside a pseudo terminal.

usage: test/run.py [vim|nvim]
"""
import os, pty, select, sys, tempfile, time

editor = sys.argv[1] if len(sys.argv) > 1 else 'vim'
here = os.path.dirname(os.path.abspath(__file__))
result = tempfile.NamedTemporaryFile(delete=False, suffix='.txt').name
os.unlink(result)
env = dict(os.environ, GODA_ANYMOTION_RESULT=result, TERM='xterm-256color')
args = [editor, '-N', '-u', 'NONE', '-i', 'NONE', '-S', os.path.join(here, 'run.vim')]
if editor.endswith('nvim'):
    args = [editor, '--clean', '-S', os.path.join(here, 'run.vim')]
pid, fd = pty.fork()
if pid == 0:
    import fcntl, struct, termios
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('HHHH', 30, 100, 0, 0))
    os.execvpe(editor, args, env)
deadline = time.time() + 60
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.1)
    if r:
        try:
            os.read(fd, 65536)
        except OSError:
            break
    if os.waitpid(pid, os.WNOHANG)[0]:
        break
else:
    os.kill(pid, 9)
    sys.exit('timed out')
if not os.path.exists(result):
    sys.exit('no result (the editor failed to run the tests)')
lines = open(result).read().splitlines()
os.unlink(result)
ran = int(lines[-1][2:])
errors = lines[:-1]
for e in errors:
    print('FAIL', e)
print(f'{editor}: {ran} tests, {"ok" if not errors else str(len(errors)) + " failed"}')
if ran == 0:
    sys.exit(1)
sys.exit(1 if errors else 0)
