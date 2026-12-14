#!/bin/bash
# The name resolver of the WASI 0.2 host on Linux (rt/wasip2dns.inc), asked
# inside a container whose /etc/hosts and /etc/resolv.conf this writes, and
# whose only name servers are test/wasip2/fakedns.py's, on the loopback:
#
#   fakedns.sh EXE [WASMTIME WASM]
#
# EXE is test/wasip2/sockets.c linked for Linux.  A part at a time, it
# prints what each name resolves to, and at the end every question the
# servers were asked and how often -- which says what was asked over which
# transport of which server, and what was never asked at all.
# test/run_wasi_linux.sh holds the output to test/wasip2/fakedns.expect.
#
# The container has no network but its loopback, and CAP_NET_ADMIN in it:
# fakedns.py gives the loopback an address of a link's own, for a server
# that only a zone finds.  In a container whose own name has a domain
# (wasi.own.test) the parts are those of a machine with such a name, and
# no others: test/wasip2/fakedns.own.expect.
#
# With a Linux wasmtime and the component, each part is run under it too,
# and the lines where glibc's resolver says something else follow the part
# (the questions are then both resolvers' and are left out).  glibc differs
# in four names: odd.test, where it takes an address from a record that is
# not of the class IN, and garbage.test, halfbroken.test and oddlabel.test,
# where it gives a server up at the first datagram that is no whole message
# and the host here waits for the answer that follows.
set -u
exe=$1
ref=${2:-}
wasm=${3:-}
here=$(cd "$(dirname "$0")" && pwd)
if [ "$(id -u)" != 0 ] || { [ ! -e /run/.containerenv ] && [ ! -e /.dockerenv ]; }; then
  echo "fakedns.sh: only as root in a container: it writes /etc/hosts and /etc/resolv.conf" >&2
  exit 2
fi
tmp=$(mktemp -d)

cat > /etc/hosts <<'H'
127.0.0.1	localhost localhost.localdomain
::1	localhost ip6-localhost
10.9.9.9	hosty Hosty.Local   # a comment
fe80::9%lo	hosty
not-an-address	hosty
10.9.9.10	other hosty.
10.9.9.11	hosty
::9	hosty
# 10.9.9.12	commented
10.9.9.13	semi;colon
010.9.9.14	nought
  10.9.9.15   indented
H
# a line as another system ends it, and the blanks that are no space or tab
printf '10.9.9.16\tcrlf\r\n10.9.9.17\vvt\fff\n' >> /etc/hosts
# names longer than any a server is asked about, which a hosts file may
# have all the same: of 255 letters and dots, and of 300
l63=$(printf 'x%.0s' $(seq 63))
long255="$l63.$l63.$l63.$l63"
long300=$(printf 'y%.0s' $(seq 300))
printf '10.9.9.18\t%s\n10.9.9.19\t%s\n' "$long255" "$long300" >> /etc/hosts
conf() { printf '%s\n' "$@" > /etc/resolv.conf; }

python3 "$here/fakedns.py" "$tmp/ready" "$tmp/log" & server=$!
for _ in $(seq 100); do [ -e "$tmp/ready" ] && break; sleep 0.1; done
[ -e "$tmp/ready" ] || { echo "fakedns.sh: the name servers did not come up" >&2; exit 2; }

how=resolve   # or order: each name's addresses as they come, not sorted
ask() {   # the names
  env -i "$exe" --allow-ip-name-lookup -- $how "$@" 2>&1
}
both() {   # the names: what the host says, and glibc where that is something else
  ask "$@" | tee "$tmp/own"
  if [ -n "$ref" ]; then
    env -i "$ref" run -S allow-ip-name-lookup "$wasm" $how "$@" >"$tmp/ref" 2>&1
    diff "$tmp/own" "$tmp/ref" | sed -n 's/^> /  glibc: /p'
  fi
}
part() {   # a title, then the names
  echo "== $1"; shift
  both "$@"
}
try() {   # resolv.conf's lines, --, the names: the lines are the title
  local lines=()
  while [ "$1" != -- ]; do lines+=("$1"); shift; done
  shift
  conf "${lines[@]}"
  ( IFS='|'; echo "-- ${lines[*]}" )
  both "$@"
}
finish() {
  kill "$server"; wait "$server" 2>/dev/null
  if [ -z "$ref" ]; then
    echo "== the questions: how often, of which server, over what, the type, the name"
    LC_ALL=C sort "$tmp/log" | uniq -c
  fi
  rm -rf "$tmp"
  exit 0
}
O="options timeout:1 attempts:1"
N="nameserver 127.0.0.1"

case $(uname -n) in *.*)
  # A machine whose own name has a domain, and a resolv.conf that says
  # nothing of where to search: there.
  echo "== the machine's name is $(uname -n)"
  try "$N" "$O" -- short tld
  try "$N" "search" "$O" -- short
  try "$N" "domain one.test" "$O" -- short
  # ... and a name of one label was searched for, so it is not asked about
  # as it is where the file says so
  try "$N" "$O no-tld-query" -- tld
  finish
esac

conf "# a comment" "nameserver 127.0.0.1" "nameserver 127.0.0.2 ; another" \
     "search sub.test" "options timeout:1 attempts:1"
part "the hosts file, then two servers and a search list" \
  localhost hosty HOSTY hosty.local hosty. other nohost 10.1.1.1 \
  comment commented semi "semi;colon" nought indented crlf vt ff \
  "$long255" "$long300" "${long255%x}z" "${long300%y}z" \
  plain.test PLAIN.TEST plain.test. two.test six.test cname.test mapped.test nodata.test \
  odd.test mixed.test big.test bigudp.test nx.test short a.b servfail.test refused.test \
  slow.test wrongid.test otherq.test nxdata.test garbage.test halfbroken.test noq.test \
  upper.test notimp.test oddlabel.test tctcp.test tcwhole.test tcpbroken.test

conf "nameserver 127.0.0.1" "nameserver 127.0.0.2" "domain nowhere.test" "search sub.test" \
     "options ndots:2 timeout:1 attempts:2"
part "ndots 2: a name of one dot is searched for first" a.b short plain.test

# What a server says to the one question and to the other: one that fails
# for both is passed over, one that answers either has answered -- and one
# that answers after its time has not.
conf "nameserver 127.0.0.1" "nameserver 127.0.0.2" "search sub.test" "$O"
part "a server that fails for one type, refuses one, cannot read the question, is late" \
  afail.test sixfail.test arefused.test aform.test late.test

# ---- resolv.conf, line by line.  who.test is 10.20.0.N of the Nth server:
# 127.0.0.1, 127.0.0.2, ::1, and fe80::53 on the loopback.
echo "== what a nameserver line is"
try "nameserver 127.0.0.2" "$O" -- who.test
try "nameserver	127.0.0.2" "$O" -- who.test
try "  nameserver 127.0.0.2" "$O" -- who.test
try "NAMESERVER 127.0.0.2" "$O" -- who.test
try "# nameserver 127.0.0.2" "$O" -- who.test
try "; nameserver 127.0.0.2" "$O" -- who.test
try "nameserver" "nameserver 127.0.0.2 #x" "$O" -- who.test
printf 'nameserver 127.0.0.2\r\n%s\n' "$O" > /etc/resolv.conf
part "(a line as another system ends it)" who.test
printf 'nameserver 127.0.0.2' > /etc/resolv.conf
part "(a file that ends without a line's end)" who.test
: > /etc/resolv.conf
part "(an empty file)" who.test
rm -f /etc/resolv.conf
part "(no file)" who.test

echo "== an IPv4 server, as inet_aton reads one"
for a in 127.2 127.0.2 2130706434 0x7f.0.0.2 0X7F.0.0.2 0x7F000002 017700000002 127.0.0.002 \
         0177.0.0.0x2; do
  try "nameserver $a" "$O" -- who.test
done
# what is none takes none of the three places: the third server after it
# is the only one that is there (nobody is at 127.0.0.9, and the machine
# says so at once) -- a number one more than its place holds, and one that
# would be 127.0.0.1 with what does not fit left off
for a in 127.0.0.1. 127.0.0.1x "127.0.0.1;x" 127.0.0.1%lo 127.0.0.1.0 \
         127.0.0.256 127.0.65536 127.16777216 4294967296 256.0.0.1 \
         127.0.0.257 127.0.65537 127.16777217 4294967297 18446744075840258049 383.0.0.1 \
         0x 08 0x7g 127..1 .127.1 -127.1 "[127.0.0.1]"; do
  try "nameserver $a" "nameserver 127.0.0.9" "nameserver 127.0.0.9" "nameserver 127.0.0.2" \
      "$O" -- who.test
done
# ... and a fourth server is none
try "nameserver 127.0.0.9" "nameserver 127.0.0.9" "nameserver 127.0.0.9" "nameserver 127.0.0.2" \
    "$O" -- who.test

echo "== an IPv6 server, and its zone"
try "nameserver ::1" "$O" -- who.test
try "nameserver ::1%lo" "$O" -- who.test
try "nameserver ::1%nosuchif0" "$O" -- who.test
try "nameserver ::1%" "$O" -- who.test
try "nameserver [::1]" "$O" -- who.test
try "nameserver ::ffff:127.0.0.2" "$O" -- who.test
# an address of a link's own is one with the link: by its name, or its number
lo=$(cat /sys/class/net/lo/ifindex)
try "nameserver fe80::53%lo" "$O" -- who.test
echo "-- nameserver fe80::53%(the loopback's number)|$O"
conf "nameserver fe80::53%$lo" "$O"; both who.test
echo "-- nameserver fe80::53%0(the loopback's number)|$O"
conf "nameserver fe80::53%0$lo" "$O"; both who.test
try "nameserver fe80::53" "$O" -- who.test
try "nameserver fe80::53%0" "$O" -- who.test
try "nameserver fe80::53%nosuchif0" "$O" -- who.test
try "nameserver fe80::53%lo0123456789abcdef" "$O" -- who.test
try "nameserver fe80::53%lo%lo" "$O" -- who.test
echo "-- nameserver fe80::53%(the loopback's number)x|$O"
conf "nameserver fe80::53%${lo}x" "$O"; both who.test
echo "-- nameserver fe80::53%(the loopback's number and 2^32)|$O"
conf "nameserver fe80::53%$((4294967296 + lo))" "$O"; both who.test
echo "-- nameserver fe80::53%(the loopback's number and 2^64)|$O"
conf "nameserver fe80::53%$(python3 -c "print(2**64 + $lo)")" "$O"; both who.test

conf "nameserver ::1%lo" "options timeout:1 attempts:1"
part "a server by its zone's name" plain.test
conf "nameserver 300.1.1.1" "nameserver" "nameserver 127.0.0.2x" "nameserver 127.0.0.2" \
     "nameserver 127.0.0.1" "nameserver ::1" "nameserver 127.0.0.9" \
     "options timeout:1 attempts:1"
part "lines that name no server, and a fourth that does" plain.test who.test

echo "== the options"
S="search sub.test"
try "$N" "$S" "$O ndots:2" -- a.b
try "$N" "$S" "$O" "options ndots:2" -- a.b
try "$N" "$S" "options	timeout:1	attempts:1	ndots:2" -- a.b
try "$N" "$S" " $O ndots:2" -- a.b
try "$N" "$S" "optionsndots:2 timeout:1 attempts:1" -- a.b
try "$N" "$S" "$O NDOTS:2" -- a.b
try "$N" "$S" "$O ndots:2 ndots:1" -- a.b
try "$N" "$S" "$O ; ndots:2" -- a.b
try "$N" "$S" "$O # ndots:2" -- a.b
# a number as atoi reads it
try "$N" "$S" "$O ndots:2x" -- a.b
try "$N" "$S" "$O ndots: 2" -- a.b
try "$N" "$S" "$O ndots:+2" -- a.b
try "$N" "$S" "$O ndots:" -- a.b short
try "$N" "$S" "$O ndots:16" -- a.b
try "$N" "$S" "$O ndots:-1" -- a.b
try "$N" "$S" "$O ndots:-14" -- a.b
try "$N" "$S" "$O ndots:-15" -- a.b
try "$N" "$S" "$O ndots:-16" -- a.b short
try "$N" "$S" "$O ndots:4294967297" -- a.b
try "$N" "$S" "$O ndots:4294967298" -- a.b
try "$N" "$S" "$O ndots:9223372036854775807" -- a.b
try "$N" "$S" "$O ndots:9223372036854775808" -- a.b
try "$N" "$S" "$O ndots:-9223372036854775808" -- a.b
try "$N" "$S" "$O ndots:-9223372036854775809" -- a.b
# no attempt is none: never.test is somebody's, and nobody is asked
try "$N" "options timeout:1 attempts:0" -- never.test
try "$N" "options timeout:1 attempts:-1" -- never.test
try "$N" "options timeout:1 attempts:1x" -- plain.test
# as many times round as it says, five at most, and two where it says
# nothing: the questions of a name the server refuses are counted below
try "$N" "options timeout:1" -- two.refuse.test.
try "$N" "options timeout:1 attempts:9" -- count.refuse.test.
try "$N" "options timeout:0 attempts:1" -- plain.test
try "$N" "options timeout:-1 attempts:1" -- plain.test
try "$N" "$O no-aaaa" -- plain.test six.test
try "$N" "$O no-aaaax" -- plain.test
try "$N" "$O no-aaa" -- plain.test
try "$N" "$O use-vc" -- two.test
try "$N" "$O use-vcs" -- cname.test
try "$N" "search one.test" "$O" -- tld
try "$N" "search one.test" "$O no-tld-query" -- tld tld. a.b
try "$N" "search one.test" "$O no_tld_query" -- tld
try "$N" "search one.test" "$O no-tld-queryx" -- tld
try "$N" "search one.test" "$O no-tld" -- tld
try "$N" "search one.test" "$O ndots:2 no-tld-query" -- a.b
# ... of a name that was searched for: this machine's own has no domain,
# and with no list there was no search
try "$N" "$O no-tld-query" -- tld

echo "== the search list"
try "$N" "search one.test" "search sub.test" "$O" -- short
try "$N" "search sub.test" "search one.test" "$O" -- short
try "$N" "search sub.test" "search" "$O" -- short
try "$N" "search sub.test" "domain" "$O" -- short
# ... nor is a line with blanks after the word and nothing else
try "$N" "search sub.test" "search  " "$O" -- short
try "$N" "search sub.test" "domain 	" "$O" -- short
try "$N" "search one.test" "domain sub.test" "$O" -- short
try "$N" "domain sub.test" "search one.test" "$O" -- short
try "$N" "domain sub.test one.test" "$O" -- short
try "$N" "domain one.test sub.test" "$O" -- short
try "$N" " search sub.test" "$O" -- short
try "$N" "searchsub.test" "$O" -- short
try "$N" "search	one.test	sub.test" "$O" -- short
try "$N" "search one.test;x #x sub.test" "$O" -- short
try "$N" "search SUB.TEST" "$O" -- short SHORT
try "$N" "search WHISPER.TEST" "$O" -- short
try "$N" "search sub.test." "$O" -- short short.
try "$N" "search .sub.test" "$O" -- short
# the root in the list: the name as it is, asked there and not again
try "$N" "search . sub.test" "$O" -- short tld
try "$N" "search sub.test ." "$O ndots:2" -- a.b
try "$N" "search . one.test" "$O" -- rootonce
try "$N" "search .. sub.test" "$O" -- short
conf "nameserver 127.0.0.1" "search one.test two.test three.test sub.test" \
     "options timeout:1 attempts:1"
part "a search list of four" nx.test short
conf "nameserver 127.0.0.1" \
     "search one.test two.test three.test four.test five.test six.test seven.test sub.test" \
     "options timeout:1 attempts:1"
part "a search list of eight" short
# The search goes on past a domain whose servers say they failed, and ends
# at one they refuse, at one where the name is an alias of nothing -- which
# is the name found -- and at one nobody answers about.
try "$N" "search fail.test sub.test" "$O" -- short
try "$N" "nameserver 127.0.0.2" "search halffail.test sub.test" "$O" -- short
try "$N" "search refuse.test sub.test" "$O" -- short
try "$N" "search dangling.test sub.test" "$O" -- short
# ... and what a server says to the one question and to the other: nothing
# of the one type and that the other is no question, that it refuses the
# one and has nothing of the other, that neither is a question, nothing of
# the one type and no such name to the other
try "$N" "search nodata6form.test sub.test" "$O" -- short
try "$N" "search refused6nodata.test sub.test" "$O" -- short
try "$N" "search form.test sub.test" "$O" -- short
try "$N" "search nodata6nx.test sub.test" "$O" -- short
# ... that the one is no question and nothing of the other
try "$N" "search form4nodata.test sub.test" "$O" -- short
# ... and an answer that did not fit, and over TCP does not hold together
try "$N" "search tcpbroken.test sub.test" "$O" -- short
# A domain the name cannot be asked about under ends the search: one that
# is itself longer than a name, and one the name is too long for -- a name
# that is somebody's under the domain after it.
deep=$(printf 'b%.0s' $(seq 31))
deep=$deep.$deep.$deep.$deep.$deep.$deep
conf "nameserver 127.0.0.1" "search sub.test" "options timeout:1 attempts:1"
part "a long name under a domain" "$deep"
conf "nameserver 127.0.0.1" "search $(printf 'e%.0s' $(seq 60)).test sub.test" \
     "options timeout:1 attempts:1"
part "... and under one it is too long for first" "$deep" short
conf "nameserver 127.0.0.1" "search $(printf 'd%.0s' $(seq 254)).test sub.test" \
     "options timeout:1 attempts:1"
part "a search domain longer than a name" short

# The order of a name's addresses: what can be reached from here first --
# in this container the loopback's, of both families -- and of those the
# IPv6 ones first; the rest in the order of the answers.
conf "nameserver 127.0.0.1" "options timeout:1 attempts:1"
how=order
part "the order of the addresses" localhost hosty both.test reach.test loop.test two.test
how=resolve

# Names that are no addresses and no names either: asked about as they are
# where a question can hold them, and not at all where none can.
conf "nameserver 127.0.0.1" "options timeout:1 attempts:1"
long=$(printf 'a%.0s' $(seq 31))
long254=$long.$long.$long.$long.$long.$long.$long.${long:0:30}
part "what only looks like an address, and what no question can hold" \
  1.2.3.4.. 0x1g 1.2.3.-4 1.2.3.4a 1.2.3.a4 1.2.3.0xg 1.e2 %2e - . .. \
  "$long$long$long" "$long254" "$long254.$long"
# ... and the longest that one can: a label of 63, a name of 253 -- with a
# dot after it or none
part "the longest label and the longest name" \
  "$long$long.test" "$long${long}a.test" "$long${long}ab.test" \
  "${long254:0:253}" "${long254:0:253}." "$long254."

# Servers that say nothing, or nothing that holds together: each asked
# `attempts` times, and a search that ends where nobody answers.  The
# three wait at the same time.
conf "nameserver 127.0.0.1" "search quiet.test sub.test" "options timeout:1 attempts:2"
echo "== silence"
ask silent.test. > "$tmp/1" & ask broken.test. > "$tmp/2" & ask short > "$tmp/3" &
wait %2 %3 %4
cat "$tmp/1" "$tmp/2" "$tmp/3"

# What is an address, what is a name and what is neither: the lookup part
# of the program, whose every name but the machine's own is one of the
# first or the last kind -- here, where taking one for a name would show
# among the questions.
conf "nameserver 127.0.0.1" "options timeout:1 attempts:1"
echo "== addresses, and what is no name"
env -i "$exe" --allow-ip-name-lookup -- lookup 2>&1

# A program not let to look names up asks nobody.
echo "== not allowed"
env -i "$exe" -- resolve plain.test 2>&1
env -i "$exe" --inherit-network --allow-ip-name-lookup=n -- resolve plain.test 2>&1

finish
