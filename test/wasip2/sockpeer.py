#!/usr/bin/env python3
"""The peer of test/wasip2/sockets.c's `peer` part: a server on the loopback
that the program under test connects to.

    sockpeer.py PROGRAM [ARG...]

`@PORT@` in an ARG is the port this listens at (`peer:@PORT@`,
`drop:@PORT@` or `shut:@PORT@`).

The program writes 2097152 bytes in one write, says on its standard output
that the write has come back, and then waits on its standard input.  Only
then does this read: the bytes the kernel had no room for -- most of them,
its buffers being made small on both sides -- are still with the program's
host, which has to send them while the program waits for something else.
When they are all here, this says on the program's standard input how many
they were and whether they were the right ones; then 3000000 bytes go the
other way and the connection is closed.

With `drop:@PORT@` the program does not wait: it drops the connection as
soon as the write has come back.  The stream's going has to wait for the
bytes the host still holds, so this reads them all and then the end, and
says itself, after what the program printed, what it read.

With `shut:@PORT@` the program shuts its sending side down as soon as the
write has come back, and waits as before.  The end has to come after the
bytes the host still holds: this reads to the end, and says on the
program's standard input what came before it.

Prints what the program printed and exits as it did; exits 3 when the
program had to be stopped, the time allowed being over.
"""
import socket
import subprocess
import sys
import threading

TOTAL = 2097152
BACK = 3000000
LIMIT = 30


def pattern(period, n):
    return (bytes(range(period)) * (n // period + 1))[:n]


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 65536)
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    port = srv.getsockname()[1]
    argv = [a.replace("@PORT@", str(port)) for a in sys.argv[1:]]
    dropping = any(a.startswith("drop:") for a in sys.argv[1:])
    shutting = any(a.startswith("shut:") for a in sys.argv[1:])
    tail = b""
    proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    stopped = []

    def stop():
        stopped.append(1)
        proc.kill()

    watchdog = threading.Timer(LIMIT, stop)
    watchdog.start()
    out = b""
    try:
        srv.settimeout(LIMIT)
        conn, _ = srv.accept()
        conn.settimeout(LIMIT)
        # its write has come back: nothing was read before
        out += proc.stdout.readline()
        got = bytearray()
        ended = False
        # to the end where one is to come, and past what was sent if more comes
        while len(got) < TOTAL or shutting:
            data = conn.recv(1 << 18)
            if not data:
                ended = True
                break
            got += data
        right = bytes(got) == pattern(251, TOTAL)
        said = b"%d bytes, %s\n" % (len(got), b"the right ones" if right else b"wrong")
        if shutting:
            said = said.rstrip(b"\n") + (b", then the end\n" if ended else b"\n")
        if dropping:
            ended = conn.recv(1) == b""
            tail = b"the peer read " + said.rstrip(b"\n") + (b", then the end\n" if ended else b"\n")
        else:
            proc.stdin.write(said)
            proc.stdin.flush()
            conn.sendall(pattern(253, BACK))
        conn.close()
    except OSError:
        pass
    out += proc.stdout.read() + tail
    rc = proc.wait()
    watchdog.cancel()
    sys.stdout.buffer.write(out)
    return 3 if stopped else rc


if __name__ == "__main__":
    sys.exit(main())
