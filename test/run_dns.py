"""The Linux WASI 0.2 host's resolver under the sanitizers, before name servers
made up for it: build/dns_test (test/dns_test.c, which says what an input
is) run over the inputs written here.

Three kinds of input:

  - the ones with a name, of which the program says what was asked of whom,
    how long the lookup took by its clock and what came of it -- held to
    the lines below.  They are what no container shows: how long a server
    is waited for at most, that one that is not there is not waited for,
    an interface's name as long as one may be, a name longer than any
    question holds.  (What the resolver answers, and that it is what glibc
    answers, is test/wasip2/fakedns.sh's to say, in a Linux container.)
  - every answer of a list cut at every length, over TCP -- where it is in
    a block of just that length, so that a record read past the answer's
    end is a read the sanitizers see -- and over UDP;
  - bytes of those changed at random, the same ones every run.

  python3 test/run_dns.py [--batch FILE]

--batch writes the inputs to FILE and runs nothing: a corpus to start a
fuzzer from (test/dns_test.c, DNS_TEST_LIBFUZZER).
"""
import os
import random
import struct
import subprocess
import sys

import hostbuild

BUILD = os.environ.get("BUILD", "build")
EXE = os.path.join(BUILD, "dns_test")
SOURCES = ("test/dns_test.c", "rt/wasip2name.inc", "rt/wasip2dns.inc")


def case(name, conf, hosts=b"", own=b"host", script=b"", there=(1, 1, 1)):
    name, conf, hosts, own = [x.encode() if isinstance(x, str) else x
                              for x in (name, conf, hosts, own)]
    conf += b"\n" * (len(conf) % 2)
    hosts += b"\n" * (len(hosts) % 2)
    assert len(name) < 512 and len(conf) < 512 and len(hosts) < 512 and len(own) < 256
    head = bytes([len(name) & 255, len(name) >> 8, len(conf) // 2, len(hosts) // 2, len(own)] +
                 [0 if t else 0xFF for t in there])
    return head + name + conf + hosts + own + script


def rec(rtype, data, name=b"\xc0\x0c", rclass=1, length=None):
    return name + struct.pack(">HHIH", rtype, rclass, 60,
                              len(data) if length is None else length) + data


def echo(records=(), flags=1, rcode=0, mode=5, count=None, cut=None, said=None):
    """What a server says: the question back, with these records."""
    tail = b"".join(records)
    assert len(tail) < 256 and mode in (4, 5, 7)
    op = mode | (0x40 if cut is not None or said is not None else 0) | \
        (0xA0 if said is not None else 0)
    n = len(records) if count is None else count
    out = bytes([op, flags, rcode]) + (bytes([n >> 8, n & 255]) if mode == 7 else bytes([n])) + \
        bytes([len(tail)]) + tail
    if op & 0x40:
        c = 1530 if cut is None else cut
        out += bytes([min(c // 5, 255), c - 5 * min(c // 5, 255)])
    if said is not None:
        out += bytes([said >> 8, said & 255])
    return out


def udp(answer):
    return bytes(3) + answer            # a socket, a connect, a send; then the wait


def tcp(answer):
    # a socket, a connect, the wait for it, its error, a send; the wait and
    # the answer; the length received, a wait, the message received
    return bytes(5) + answer + bytes(3)


SILENT = bytes([0])                     # nothing until the time is up
GONE = bytes([2])                       # the receive fails: nobody at the port
A = rec(1, bytes([10, 1, 2, 3]))
A6 = rec(28, bytes([0x20, 1, 0xd, 0xb8] + [0] * 11 + [7]))
CNAME = rec(5, b"\x03foo\xc0\x0c")
NS1 = "nameserver 127.0.0.1\n"
LONG = ".".join(["x" * 63] * 4)         # 255 letters and dots: more than a question holds
LONGEST = "n" * 63 + "." + "m" * 63 + "." + "o" * 63 + "." + "p" * 61

# name -> (the input, what is said of it)
NAMED = {
    "a name's addresses, IPv6 first":
        (case("Plain.TEST", NS1, script=udp(echo([A])) + udp(echo([A6]))),
         "127.0.0.1%0 udp A plain.test | 127.0.0.1%0 udp AAAA plain.test | "
         "0 s: 2001:db8:0:0:0:0:0:7 10.1.2.3"),
    "an IPv6 address nothing leads to comes last":
        (case("plain.test", NS1, script=udp(echo([A])) + udp(echo([A6])) +
              bytes([0, 0, 0, 0xFD])),
         "127.0.0.1%0 udp A plain.test | 127.0.0.1%0 udp AAAA plain.test | "
         "0 s: 10.1.2.3 2001:db8:0:0:0:0:0:7"),
    "... and first where nothing leads to the other either":
        (case("plain.test", NS1, script=udp(echo([A])) + udp(echo([A6])) +
              bytes([0, 0xFD, 0, 0xFD])),
         "127.0.0.1%0 udp A plain.test | 127.0.0.1%0 udp AAAA plain.test | "
         "0 s: 2001:db8:0:0:0:0:0:7 10.1.2.3"),
    "a server is waited for 30 seconds at most":
        (case("dead.test.", NS1 + "options timeout:99 attempts:1\n", script=udp(SILENT)),
         "127.0.0.1%0 udp A dead.test | 30 s: none"),
    "... which 31 is more than":
        (case("dead.test.", NS1 + "options timeout:31 attempts:1\n", script=udp(SILENT)),
         "127.0.0.1%0 udp A dead.test | 30 s: none"),
    "... and 29 is not":
        (case("dead.test.", NS1 + "options timeout:29 attempts:1\n", script=udp(SILENT)),
         "127.0.0.1%0 udp A dead.test | 29 s: none"),
    "5 seconds where the file does not say, twice round":
        (case("dead.test.", NS1, script=udp(SILENT) + udp(SILENT)),
         "127.0.0.1%0 udp A dead.test | 127.0.0.1%0 udp A dead.test | 10 s: none"),
    "a server that is not there is not waited for":
        (case("gone.test.", NS1 + "nameserver 127.0.0.2\noptions attempts:1\n",
              script=udp(GONE) + udp(echo([A])) + udp(echo())),
         "127.0.0.1%0 udp A gone.test | 127.0.0.2%0 udp A gone.test | "
         "127.0.0.2%0 udp AAAA gone.test | 0 s: 10.1.2.3"),
    "an answer that did not fit is asked for over TCP":
        (case("big.test.", NS1 + "options no-aaaa\n",
              script=udp(echo([A6], flags=3)) + tcp(echo([A, CNAME]))),
         "127.0.0.1%0 udp A big.test | 127.0.0.1%0 tcp A big.test | 0 s: 10.1.2.3"),
    "a zone that is an interface's name, of 15 letters":
        (case("z.test.", "nameserver fe80::1%abcdefghijklmno\noptions no-aaaa\n",
              script=udp(echo([A]))),
         "fe80:0:0:0:0:0:0:1%7 udp A z.test | 0 s: 10.1.2.3"),
    "... and of 16, which is no interface's and no number":
        (case("z.test.", "nameserver fe80::1%abcdefghijklmnop\noptions no-aaaa\n",
              script=udp(echo([A]))),
         "fe80:0:0:0:0:0:0:1%0 udp A z.test | 0 s: 10.1.2.3"),
    "a name longer than a question holds is asked of nobody":
        (case(LONG, NS1 + "search " + "d" * 253 + " sub.test\n"), "0 s: none"),
    "... which the hosts file may have all the same":
        (case(LONG, NS1 + "search sub.test\n", hosts="10.9.9.9 " + LONG + "\n"),
         "0 s: 10.9.9.9"),
    "... nor one of 256, under a domain as long as one may be":
        (case("y" * 256, NS1 + "search " + "d" * 253 + "\n"), "0 s: none"),
    "... nor one of 300":
        (case("y" * 300, NS1 + "search " + "d" * 253 + "\n"), "0 s: none"),
    "... nor one of 254, which is one too many with no dot after it":
        (case(LONGEST + "p", NS1 + "search " + "d" * 253 + "\n"), "0 s: none"),
    "a domain longer than a name is one the search ends at":
        (case(LONGEST + "p", NS1 + "search " + "d" * 254 + " sub.test\n"), "0 s: none"),
    "a label of 64 is asked of nobody":
        (case("l" * 64 + ".test.", NS1), "0 s: none"),
    "the longest name that is asked about, under the longest domain":
        (case(LONGEST,
              NS1 + "search " + "d" * 253 + "\noptions ndots:9 attempts:1 no-aaaa\n",
              script=udp(echo([A]))),
         "127.0.0.1%0 udp A " + LONGEST +
         " | 0 s: 10.1.2.3"),
    "an address is its own":
        (case("0x7f.1", NS1), "0 s: 127.0.0.1"),
    "what is no name":
        (case("a b", NS1), "0 s: no name"),
}

# answers, each cut at every length
SWEPT = [
    [A], [A6], [CNAME, A], [A, A6, A],
    [rec(1, bytes([1, 2, 3, 4]), name=b"\x03abc\x04test\x00")],
    [rec(16, b"")], [rec(1, b"")], [rec(28, bytes(4))],
    [rec(1, bytes([1, 2, 3, 4]), rclass=3), A],
    [rec(1, bytes([1, 2, 3, 4]), name=b"\x00")],
    [rec(1, bytes([1, 2, 3, 4]), name=b"\x03abc\xc0")],
    [rec(1, bytes([1, 2, 3, 4]), length=5)],
    [rec(28, bytes(16), length=0xFFFF)],
]


def swept():
    q = 12 + len(b"\x01s\x04test\x00") + 4
    for records in SWEPT:
        whole = q + sum(len(r) for r in records)
        for more in (0, 1, 250):
            for cut in range(whole + 1):
                over_tcp = tcp(echo(records, count=len(records) + more, mode=7, cut=cut))
                yield case("s.test.", NS1 + "options use-vc attempts:1 no-aaaa\n",
                           script=over_tcp)
                yield case("s.test.", NS1 + "options attempts:1 no-aaaa\n",
                           script=udp(echo(records, count=len(records) + more, mode=7, cut=cut)))
        # a stream that says another length than it sends
        for said in (0, 1, 11, 12, q - 1, q, q + 1, whole - 1, whole + 1, 0xFFFF):
            yield case("s.test.", NS1 + "options use-vc attempts:1 no-aaaa\n",
                       script=tcp(echo(records, said=said)))


SEEDS = [
    case("short", NS1 + "search sub.test one.test\noptions timeout:1 attempts:2\n",
         own="host.own.test",
         script=udp(echo(rcode=3)) + udp(echo([CNAME, A])) + udp(echo())),
    case("localhost", NS1, hosts="127.0.0.1\tlocalhost # x\n::1 localhost ip6-localhost\n"
         "fe80::1%lo bad\n"),
    case("big.test", "nameserver ::1\nnameserver fe80::53%lo\nnameserver 0x7f.1\n"
         "options ndots:2 timeout:1 attempts:9 no-tld-query\ndomain a.test b\n",
         script=udp(echo(flags=3)) + tcp(echo([A]))),
    case("a.b.c.", "nameserver 1.2.3\nnameserver ::ffff:1.2.3.4\nsearch . .x.test x.\n"
         "options ndots:-1 timeout:99999999999999999999 attempts: 3\n",
         script=udp(bytes([3, 0, 40]) + bytes(range(40))) + udp(echo([A], mode=4, flags=0x81,
                                                                    rcode=0x85))),
    case("x", "", own="wasi.own.test", there=(0, 0, 1),
         script=udp(echo([A, A6, rec(1, bytes([1, 2, 3, 4]), name=b"\x03abc\x00", rclass=3)]))),
    case("%41bc.TEST", "search " + " ".join("d%d.test" % i for i in range(20)) + "\n",
         hosts="1.2.3.4 abc.test ABC.TEST\n", own=""),
    case("a" * 63 + "." + "b" * 63 + "." + "c" * 63 + "." + "d" * 61,
         NS1 + "search " + "e" * 200 + "\n", script=udp(echo(rcode=2)) * 6),
    case("[::1]", NS1), case("1.2.3.4.5", NS1), case("::ffff:1.2.3.4", NS1),
    case("1:2:3:4:5:6:7:8:9", NS1), case("[1:2:3:4:5:6:7:8:9]", NS1), case("1::2:3:4:5:6:7:8:9", NS1),
    case("1:2:3:4:5:6:7:1.2.3.4", NS1), case("0x7f.0x0.0x0.0x1.0x1", NS1), case("%zz.%4", NS1),
    case("who.test", "nameserver fe80::53%1\nnameserver fe80::53%4294967296\n"
         "nameserver 127.0.0.1.\noptions use-vc\n", script=tcp(echo([A])) + tcp(echo([A6]))),
]


def inputs():
    out = [(name, data) for name, (data, _) in NAMED.items()]
    out += [("", data) for data in SEEDS]
    out += [("", data) for data in swept()]
    # bytes changed at random: the same ones every run
    rng = random.Random(20261214)
    sources = [data for _, data in out]
    for _ in range(30000):
        b = bytearray(rng.choice(sources))
        for _ in range(rng.choice((1, 1, 1, 2, 3, 8))):
            how, at = rng.randrange(4), rng.randrange(len(b))
            if how == 0:
                b[at] = rng.randrange(256)
            elif how == 1:
                b[at] ^= 1 << rng.randrange(8)
            elif how == 2:
                del b[at:at + rng.choice((1, 1, 2, 4, 16))]
            else:
                b[at:at] = bytes(rng.randrange(256) for _ in range(rng.choice((1, 1, 2, 4))))
            if not b:
                b = bytearray(8)
        out.append(("", bytes(b)))
    return out


def write_batch(path, items):
    with open(path, "wb") as f:
        for name, data in items:
            n = name.encode()
            f.write(struct.pack("<H", len(n)) + n + struct.pack("<I", len(data)) + data)


def main():
    os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    items = inputs()
    if len(sys.argv) == 3 and sys.argv[1] == "--batch":
        write_batch(sys.argv[2], items)
        return 0
    if not os.path.exists(EXE):
        print("dns: no %s, skipping (run `make asan`)" % EXE)
        return 0
    if any(os.path.getmtime(src) > os.path.getmtime(EXE) for src in SOURCES):
        print("dns: %s is older than what it is built from -- run `make asan`" % EXE)
        return 1
    work = os.path.join(BUILD, "testrun", "dns")
    os.makedirs(work, exist_ok=True)
    batch = os.path.join(work, "batch")
    write_batch(batch, items)
    env = dict(os.environ, ASAN_OPTIONS="abort_on_error=1:detect_leaks=0",
               UBSAN_OPTIONS="abort_on_error=1:print_stacktrace=1")
    # The simulated server never sleeps.  Under the full nightly load the
    # batch can spend ten minutes waiting for a CPU on macOS.
    try:
        r = hostbuild.run_limited([EXE, batch], 600 if hostbuild.WINDOWS else 60, env=env)
    except subprocess.TimeoutExpired as e:
        cpu = "" if e.cpu is None else ", %.1f s of CPU" % e.cpu
        print("FAIL[dns]: timed out after %.1f s%s" % (e.clock, cpu))
        return 1
    bad = 0
    if r.returncode:
        bad += 1
        print("FAIL[dns]: exit %d" % r.returncode)
        print("".join("    " + line + "\n" for line in r.stderr.splitlines()[:24]), end="")
        at = [line for line in r.stderr.splitlines() if line.startswith("dns_test: stopped in input ")]
        if at:
            k = int(at[-1].split()[-1]) - 1
            one = os.path.join(work, "failed")
            write_batch(one, [("the input it stopped in", items[k][1])])
            print("    (input %d of %d; alone in %s, which %s runs)" % (k + 1, len(items), one, EXE))
    else:
        said = dict(line.split(": ", 1) for line in r.stdout.splitlines()[:-1])
        for name, (_, want) in NAMED.items():
            if said.get(name) != want:
                bad += 1
                print("FAIL[dns/%s]:\n    said:   %s\n    wanted: %s" % (name, said.get(name), want))
        last = r.stdout.splitlines()[-1] if r.stdout else ""
        counts = [int(w) for w in last.replace(",", " ").split() if w.isdigit()]
        # all of them run, and not past what they are for: questions asked,
        # many of them over TCP, names found
        if len(counts) != 5 or counts[0] != len(items) or \
                any(c < least for c, least in zip(counts[1:], (10000, 5000, 100, 100))):
            bad += 1
            print("FAIL[dns]: %d inputs, and the program says: %s" % (len(items), last))
    if bad:
        print("dns: failures above")
        return 1
    print("dns: %d inputs clean under the sanitizers, %d of them saying what they should (%s)"
          % (len(items), len(NAMED), last))
    return 0


if __name__ == "__main__":
    sys.exit(main())
