#!/usr/bin/env python3
"""A name server for the resolver of the WASI 0.2 host on Linux
(rt/wasip2dns.inc), which is asked here what it would otherwise ask the
network: servers at 127.0.0.1, 127.0.0.2 and -- where the machine has the
address -- ::1, port 53, over UDP and TCP.  And a fourth at fe80::53, an
address of the loopback's own that this gives it where it may (as root
with CAP_NET_ADMIN, in a network of the container's own): a server that
only a zone finds.

    fakedns.py READY-FILE LOG-FILE

READY-FILE is written when both listen.  On SIGTERM the questions that were
asked are written to LOG-FILE, one a line (`server transport type name`,
and what was wrong with the question, where something was), and the server
ends.

What each name answers is in ZONE below.  A name under quiet.test is not
answered, the servers say they fail for one under fail.test and refuse one
under refuse.test, and of one under halffail.test the first says it fails
and the others say nothing; any other name that is not in ZONE does not
exist.
"""
import errno
import fcntl
import signal
import socket
import struct
import sys
import threading
import time

A, AAAA, CNAME = 1, 28, 5
NOERROR, FORMERR, SERVFAIL, NXDOMAIN, NOTIMP, REFUSED = 0, 1, 2, 3, 4, 5


def wire(name):
    out = b""
    for label in name.rstrip(".").split("."):
        out += bytes([len(label)]) + label.encode()
    return out + b"\0"


def rr(name, rtype, rdata):
    return wire(name) + struct.pack(">HHIH", rtype, 1, 60, len(rdata)) + rdata


def a(name, text):
    return rr(name, A, socket.inet_aton(text))


def aaaa(name, text):
    return rr(name, AAAA, socket.inet_pton(socket.AF_INET6, text))


def a_of_the_question(text):
    # the name not said again: a pointer to the question's
    return b"\xc0\x0c" + struct.pack(">HHIH", A, 1, 60, 4) + socket.inet_aton(text)


# the longest label, the longest name, and a long one that is somebody's
# under sub.test: fakedns.sh's own
LABEL63 = "a" * 63 + ".test"
NAME253 = ".".join(["a" * 31] * 7) + "." + "a" * 29
DEEP = ".".join(["b" * 31] * 6)


def message(query, rcode=NOERROR, answers=(), cut=False, ident=None):
    flags = 0x8180 | rcode | (0x0200 if cut else 0)
    head = (query[:2] if ident is None else ident) + struct.pack(
        ">HHHHH", flags, 1, len(answers), 0, 0)
    return head + query[12:] + b"".join(answers)


# name -> what a server does with a question about it: a function of
# (server, transport, type, query) giving the messages to send, in order.
def records(table):
    def answer(server, transport, rtype, query):
        return [message(query, answers=table.get(rtype, ()))]
    return answer


def nothing(server, transport, rtype, query):
    return []


def big(server, transport, rtype, query):
    if rtype != A:
        return [message(query)]
    all_of_them = [a("big.test", "10.2.0.%d" % i) for i in range(1, 41)]
    if transport == "tcp":
        return [message(query, answers=all_of_them)]
    # what fits, said to be cut -- and cut in the middle of a record
    whole = message(query, answers=all_of_them[:20], cut=True)
    return [whole[:-7]]


def first_fails(name, code):
    def answer(server, transport, rtype, query):
        if server == 0:
            return [message(query, rcode=code)] if code is not None else []
        return [message(query, answers=[a(name, "10.8.8.8")] if rtype == A else [])]
    return answer


def wrong_then_right(server, transport, rtype, query):
    # answers under another id, in the one byte and in the other
    ans = [a("wrongid.test", "10.3.3.3")] if rtype == A else []
    return [message(query, answers=[a("wrongid.test", "6.6.6.6")],
                    ident=bytes([query[0] ^ 0xFF, query[1]])),
            message(query, answers=[a("wrongid.test", "6.6.6.5")],
                    ident=bytes([query[0], query[1] ^ 0xFF])),
            message(query, answers=ans)]


def garbage_then_right(server, transport, rtype, query):
    ans = [a("garbage.test", "10.4.4.4")] if rtype == A else []
    loop = query[:2] + struct.pack(">HHHHH", 0x8180, 1, 1, 0, 0) + query[12:] + \
        b"\xc0\x0c" + struct.pack(">HHIH", A, 1, 60, 400) + b"\x01\x02\x03\x04"
    question = query[:2] + struct.pack(">HHHHH", 0x0100, 1, 0, 0, 0) + query[12:]
    return [b"", b"\x00", query[:2], query[:2] + b"\x81\x80\x00\x09\x00\x09\x00\x00\x00\x00",
            query[:2] + b"\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00\xc0\x0c" * 3,
            loop, question, message(query, answers=ans)]


def other_question_then_right(server, transport, rtype, query):
    # an answer to another question under this one's id, before the answer
    other = query[:12] + wire("elsewhere.test") + query[-4:]
    ans = [a("otherq.test", "10.11.11.11")] if rtype == A else []
    return [message(other, answers=[a("elsewhere.test", "6.6.6.7")]),
            message(query, answers=ans)]


def none_with_records(server, transport, rtype, query):
    # "no such name", and an address all the same
    return [message(query, rcode=NXDOMAIN,
                    answers=[a("nxdata.test", "6.6.6.8")] if rtype == A else [])]


def long_datagram(server, transport, rtype, query):
    # more than a datagram may hold, and not said to be cut
    if rtype != A:
        return [message(query)]
    return [message(query, answers=[a("bigudp.test", "10.12.0.%d" % i) for i in range(1, 41)])]


def half_broken_then_right(server, transport, rtype, query):
    # a record that is whole and one that says it is longer than the message:
    # nothing of such a message is the answer, the whole record neither
    ans = [a("halfbroken.test", "10.14.14.14")] if rtype == A else []
    bad = query[:2] + struct.pack(">HHHHH", 0x8180, 1, 2, 0, 0) + query[12:] + \
        a("halfbroken.test", "6.6.6.10") + \
        b"\xc0\x0c" + struct.pack(">HHIH", A, 1, 60, 99) + b"\x0a\x00\x00\x01"
    return [bad, message(query, answers=ans)]


def shouted(server, transport, rtype, query):
    # the question said back in capitals, as some servers do
    at = 12
    while query[at]:
        at += 1 + query[at]
    loud = query[:12] + query[12:at].upper() + query[at:]
    return [message(loud, answers=[a("upper.test", "10.16.16.16")] if rtype == A else [])]


def no_question_then_right(server, transport, rtype, query):
    # messages that say they hold no question, or 257, whose first bytes
    # are this question's all the same and whose next would be a record's
    ans = [a("noq.test", "10.15.15.15")] if rtype == A else []
    bad = [query[:2] + struct.pack(">HHHHH", 0x8180, count, 1, 0, 0) + query[12:] +
           b"\0" + struct.pack(">HHIH", rtype, 1, 60, 4 if rtype == A else 16) +
           (bytes([6, 6, 6, last]) if rtype == A else b"\x06" * 16)
           for count, last in ((0, 11), (257, 12))]
    return bad + [message(query, answers=ans)]


def whispered(server, transport, rtype, query):
    # the question said back in small letters, whatever it was asked in
    at = 12
    while query[at]:
        at += 1 + query[at]
    low = query[:12] + query[12:at].lower() + query[at:]
    return [message(low, answers=[a_of_the_question("10.26.26.26")] if rtype == A else [])]


def odd_label_then_right(server, transport, rtype, query):
    # a record whose name has a label of a kind there is none of: read as a
    # length it would lead to a record that holds together
    ans = [a("oddlabel.test", "10.30.30.30")] if rtype == A else []
    bad = query[:2] + struct.pack(">HHHHH", 0x8180, 1, 1, 0, 0) + query[12:] + \
        b"\x44" + b"x" * 0x44 + b"\0" + struct.pack(">HHIH", rtype, 1, 60, 4) + b"\x06\x06\x06\x0d"
    return [bad, message(query, answers=ans)]


def cut_over_tcp_too(server, transport, rtype, query):
    # an answer that says it was cut, over TCP as over UDP: over TCP it is
    # the answer
    if transport == "udp" or rtype != A:
        return [message(query, cut=transport == "udp" and rtype == A)]
    return [message(query, answers=[a("tctcp.test", "10.28.28.28")], cut=True)]


def cut_but_whole(server, transport, rtype, query):
    # an answer that says it was cut and whose records are whole: they are
    # not the answer, the ones over TCP are
    if rtype != A:
        return [message(query)]
    if transport == "udp":
        return [message(query, answers=[a("tcwhole.test", "6.6.6.14")], cut=True)]
    return [message(query, answers=[a("tcwhole.test", "10.29.29.29")])]


def broken_over_tcp(server, transport, rtype, query):
    # an answer that did not fit, and over TCP one that ends inside its record
    if transport == "udp":
        return [message(query, cut=True)]
    return [message(query, answers=[a_of_the_question("6.6.6.15")])[:-3]]


def late_at_first(server, transport, rtype, query):
    # the first server answers after three seconds, the second at once
    ans = [a("late.test", "10.27.0.%d" % (server + 1))] if rtype == A else []
    return [(3.0, message(query, answers=ans))] if server == 0 else [message(query, answers=ans)]


def fails_then_silent(server, transport, rtype, query):
    return [message(query, rcode=SERVFAIL)] if server == 0 else []


def says(code):
    def answer(server, transport, rtype, query):
        return [message(query, rcode=code)]
    return answer


def by_type(table):
    # a response code for the one type, records for the other
    def answer(server, transport, rtype, query):
        what = table.get(rtype, [])
        if isinstance(what, int):
            return [message(query, rcode=what)]
        return [message(query, answers=what)]
    return answer


def who(server, transport, rtype, query):
    # which server was asked: 10.20.0.1 the first, and so on
    return [message(query, answers=[a("who.test", "10.20.0.%d" % (server + 1))]
                    if rtype == A else [])]


def malformed_at_first(server, transport, rtype, query):
    # the first server says the question is none it can read
    if server == 0:
        return [message(query, rcode=FORMERR)]
    return [message(query, answers=[a("aform.test", "10.22.22.22")] if rtype == A else [])]


def only_broken(server, transport, rtype, query):
    # an answer whose record says it is longer than the message
    return [query[:2] + struct.pack(">HHHHH", 0x8180, 1, 1, 0, 0) + query[12:] +
            b"\xc0\x0c" + struct.pack(">HHIH", rtype, 1, 60, 99) + b"\x0a\x00\x00\x01"]


ZONE = {
    "plain.test": records({A: [a("plain.test", "10.1.2.3")],
                           AAAA: [aaaa("plain.test", "2001:db8::5")]}),
    "two.test": records({A: [a("two.test", "10.0.0.1"), a("two.test", "10.0.0.2")]}),
    "six.test": records({AAAA: [aaaa("six.test", "2001:db8::6")]}),
    "cname.test": records({A: [rr("cname.test", CNAME, wire("real.test")),
                               a("real.test", "10.7.7.7")],
                           AAAA: [rr("cname.test", CNAME, wire("real.test"))]}),
    "mapped.test": records({AAAA: [aaaa("mapped.test", "::ffff:1.2.3.4")]}),
    "nodata.test": records({}),
    # records of the wrong size, type and class beside the right one
    "odd.test": records({A: [rr("odd.test", A, b"\x0a\x00\x00"),
                             rr("odd.test", 16, b"\x04text"),
                             wire("odd.test") + struct.pack(">HHIH", A, 3, 60, 4) + b"\x09\x09\x09\x09",
                             a("odd.test", "10.10.10.10")],
                         AAAA: [rr("odd.test", AAAA, b"\x00" * 4)]}),
    # a record of another type that is as long as an address is
    "mixed.test": records({A: [rr("mixed.test", 99, b"\x06\x06\x06\x09"),
                               a("mixed.test", "10.13.13.13")],
                           AAAA: [rr("mixed.test", 99, b"\x06" * 16)]}),
    "upper.test": shouted,
    "noq.test": no_question_then_right,
    "halfbroken.test": half_broken_then_right,
    # for the order of a name's addresses: ones nothing here has a route
    # to, of both families; the loopback's beside them
    "both.test": records({A: [a("both.test", "10.1.2.4")],
                          AAAA: [aaaa("both.test", "2001:db8::7")]}),
    "reach.test": records({A: [a("reach.test", "10.1.2.5"), a("reach.test", "127.9.9.9")],
                           AAAA: [aaaa("reach.test", "2001:db8::9")]}),
    "loop.test": records({A: [a("loop.test", "127.9.9.8")],
                          AAAA: [aaaa("loop.test", "2001:db8::8"), aaaa("loop.test", "::1")]}),
    LABEL63: records({A: [a_of_the_question("10.18.18.18")]}),
    NAME253: records({A: [a_of_the_question("10.19.19.19")]}),
    DEEP + ".sub.test": records({A: [a_of_the_question("10.17.17.17")]}),
    "who.test": who,
    # a name of one label, which is somebody's
    "tld": records({A: [a("tld", "10.21.21.21")]}),
    # an alias for a name nobody says anything of
    "short.dangling.test": records({A: [rr("short.dangling.test", CNAME, wire("gone.test"))],
                                    AAAA: [rr("short.dangling.test", CNAME, wire("gone.test"))]}),
    # servers that fail for one type and answer for the other
    "afail.test": by_type({A: SERVFAIL, AAAA: [aaaa("afail.test", "2001:db8::a")]}),
    "sixfail.test": by_type({A: [a("sixfail.test", "10.23.23.23")], AAAA: SERVFAIL}),
    "arefused.test": by_type({A: REFUSED}),
    "aform.test": malformed_at_first,
    "notimp.test": first_fails("notimp.test", NOTIMP),
    "late.test": late_at_first,
    # what a server says to the one question and to the other, of a name
    # under a search domain
    "short.nodata6form.test": by_type({AAAA: FORMERR}),
    "short.refused6nodata.test": by_type({A: REFUSED}),
    "short.form.test": says(FORMERR),
    "short.nodata6nx.test": by_type({AAAA: NXDOMAIN}),
    "short.form4nodata.test": by_type({A: FORMERR}),
    "tcpbroken.test": broken_over_tcp,
    "short.tcpbroken.test": broken_over_tcp,
    "short.whisper.test": whispered,
    "oddlabel.test": odd_label_then_right,
    "tctcp.test": cut_over_tcp_too,
    "tcwhole.test": cut_but_whole,
    "big.test": big,
    "short.sub.test": records({A: [a("short.sub.test", "10.5.5.5")]}),
    "short.own.test": records({A: [a("short.own.test", "10.24.24.24")]}),
    "never.test": records({A: [a("never.test", "10.25.25.25")]}),
    "a.b": records({A: [a("a.b", "10.6.6.7")]}),
    "a.b.sub.test": records({A: [a("a.b.sub.test", "10.6.6.6")]}),
    "servfail.test": first_fails("servfail.test", SERVFAIL),
    "refused.test": first_fails("refused.test", REFUSED),
    "slow.test": first_fails("slow.test", None),
    "wrongid.test": wrong_then_right,
    "otherq.test": other_question_then_right,
    "nxdata.test": none_with_records,
    "bigudp.test": long_datagram,
    "garbage.test": garbage_then_right,
    "broken.test": only_broken,
    "silent.test": nothing,
}

log = []
ids = [None, None]
lock = threading.Lock()


def question(query):
    at, labels = 12, []
    while query[at]:
        labels.append(query[at + 1:at + 1 + query[at]].decode())
        at += 1 + query[at]
    rtype, rclass = struct.unpack(">HH", query[at + 1:at + 5])
    return ".".join(labels).lower(), rtype, rclass


def answers(server, transport, query):
    try:
        name, rtype, rclass = question(query)
    except (IndexError, struct.error, UnicodeDecodeError):
        return []
    wrong = ""
    if not query[2] & 1:
        wrong += " (recursion not asked for)"
    if query[4:12] != b"\0\1\0\0\0\0\0\0":
        wrong += " (not one question and nothing else)"
    if rclass != 1:
        wrong += " (not of the class IN)"
    with lock:
        # an id is a number nobody could have said before: three the same
        # in a row are not that
        if query[:2] == ids[0] == ids[1]:
            wrong += " (the id of the two questions before)"
        ids[0], ids[1] = ids[1], query[:2]
        log.append("%d %s %d %s%s" % (server, transport, rtype, name, wrong))
    handler = ZONE.get(name)
    if name.endswith(".quiet.test"):
        handler = nothing
    if name.endswith(".fail.test"):
        handler = says(SERVFAIL)
    if name.endswith(".refuse.test"):
        handler = says(REFUSED)
    if name.endswith(".halffail.test"):
        handler = fails_then_silent
    if handler is None:
        return [message(query, rcode=NXDOMAIN)]
    return handler(server, transport, rtype, query)


def serve_udp(server, sock):
    while True:
        query, peer = sock.recvfrom(4096)
        for m in answers(server, "udp", query):
            if isinstance(m, tuple):
                # (seconds, message): sent then, by a thread nothing waits for
                later = threading.Timer(m[0], sock.sendto, (m[1], peer))
                later.daemon = True
                later.start()
            else:
                sock.sendto(m, peer)


def serve_tcp(server, sock):
    while True:
        conn, _ = sock.accept()
        try:
            conn.settimeout(5)
            # as many questions as the connection brings
            while True:
                head = conn.recv(2)
                if len(head) < 2:
                    break
                (n,) = struct.unpack(">H", head)
                query = b""
                while len(query) < n:
                    part = conn.recv(n - len(query))
                    if not part:
                        break
                    query += part
                for m in answers(server, "tcp", query):
                    conn.sendall(struct.pack(">H", len(m)) + m)
        except OSError:
            pass
        conn.close()


def link_address(text):
    """The loopback given an address of a link's own; whether it has it."""
    lo = socket.if_nametoindex("lo")
    try:
        with socket.socket(socket.AF_INET6, socket.SOCK_DGRAM) as s:
            # SIOCSIFADDR, of a struct in6_ifreq: the address, its prefix, the interface
            fcntl.ioctl(s, 0x8916, socket.inet_pton(socket.AF_INET6, text) +
                        struct.pack("Ii", 64, lo))
    except OSError as e:
        if e.errno != errno.EEXIST:
            return 0
    return lo


def main():
    ready, logfile = sys.argv[1], sys.argv[2]
    lo = link_address("fe80::53")
    for server, host in enumerate(("127.0.0.1", "127.0.0.2", "::1", "fe80::53")):
        family = socket.AF_INET6 if ":" in host else socket.AF_INET
        linked = host.startswith("fe80")
        if linked and not lo:
            continue
        at = (host, 53, 0, lo) if linked else (host, 53)
        # (an address just given may not be the interface's yet)
        for tries in range(30 if linked else 1):
            try:
                u = socket.socket(family, socket.SOCK_DGRAM)
                u.bind(at)
                t = socket.socket(family, socket.SOCK_STREAM)
                t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                t.bind(at)
                break
            except OSError:
                u = None
                if family == socket.AF_INET:
                    raise
                time.sleep(0.1 if linked else 0)
        if u is None:
            continue
        t.listen(8)
        threading.Thread(target=serve_udp, args=(server, u), daemon=True).start()
        threading.Thread(target=serve_tcp, args=(server, t), daemon=True).start()

    def stop(*_):
        with lock:
            with open(logfile, "w") as f:
                f.write("".join(line + "\n" for line in log))
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    open(ready, "w").close()
    while True:
        signal.pause()


if __name__ == "__main__":
    main()
