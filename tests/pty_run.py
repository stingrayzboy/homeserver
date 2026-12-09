#!/usr/bin/env python3
"""Run a command on a real pseudo-terminal and answer its prompts from a script (a tiny 'expect'), standard library only.
   pty_run.py [--timeout N] --expect 'REGEX=>TEXT' [--expect ...] -- COMMAND [ARGS...]
Each --expect waits until the output so far (since the previous match) matches REGEX, then types TEXT and Enter.
TEXT may be empty (just Enter). Everything the command prints is copied to stdout. Exit code = the command's; 124 on a timeout,
125 if a prompt never showed up."""
import os, pty, re, select, sys, time

def main():
    args = sys.argv[1:]
    timeout, expects = 20.0, []
    while args and args[0] != "--":
        if args[0] == "--timeout": timeout = float(args[1]); args = args[2:]
        elif args[0] == "--expect":
            rx, _, txt = args[1].partition("=>"); expects.append((re.compile(rx, re.S), txt)); args = args[2:]
        else: sys.exit("bad option " + args[0])
    cmd = args[1:]
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(cmd[0], cmd)
    buf, pending, deadline, missed = b"", list(expects), time.time() + timeout, False
    status = 0
    while True:
        if time.time() > deadline:
            os.kill(pid, 9); os.waitpid(pid, 0); sys.stdout.write("\n[pty_run: timeout]\n"); sys.exit(124)
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try: data = os.read(fd, 4096)
            except OSError: data = b""
            if not data: break
            sys.stdout.write(data.decode("utf-8", "replace")); sys.stdout.flush()
            buf += data
            while pending and pending[0][0].search(buf.decode("utf-8", "replace")):
                rx, txt = pending.pop(0); buf = b""
                time.sleep(0.05); os.write(fd, (txt + "\n").encode())
    _, st = os.waitpid(pid, 0)
    status = os.waitstatus_to_exitcode(st)
    if pending and status == 0:
        sys.stdout.write("\n[pty_run: a prompt never appeared: %s]\n" % pending[0][0].pattern); sys.exit(125)
    sys.exit(status)

main()
