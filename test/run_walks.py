"""The time the walks over the ways into a block take, and over a function
that has very many of one thing.

What is known of a value that a block is handed is what is known of it on
every way in: how many copies of its sign it has, which of its bits may be
one, what it is at most, whether it steps up, what the branches on the way
say of it.  Each way hands on a value of the block before, which has ways in
of its own, so a walk that asks again on each of them is one of W to the
power of N questions for N tables of W ways in a row, however deep it may go;
and as a table's block stands in its target's list of predecessors once for
each way, one that goes through all its ways for each entry of the list takes
the square of their number.  Every compile here has the CPU time any has
(6 s) and 300 MB of memory, and its answers are those of a model of the
module:

  sign     7 tables of 13 ways, each swapping two signed bytes or not, one of
           them extended after: its sign's copies (ir.c ir_sign_ge)
  copies   a table of 9000 ways that swaps two signed bytes or not, extended
           300 times after: the same
  bits     as copies, of bytes that 900 masks follow: the bits that may be
           one (ir.c kb_compute)
  switch   a loop with 3000 ways round, each swapping two of six values, two
           of them extended in each: the same
  bounds   1000 functions, each with five tables of four ways that swap two
           bytes or not, and two arrays read by both: their greatest value
           (ir.c ir_value_max)
  counter  a loop's counter, stepped up or not by four tables of 24000 ways,
           as an array's index (opt.c bv_mono)
  facts    two tables of 9000 ways in a loop, half of them to a block that
           tests what it is handed: what each way says of it (opt.c kw_in)
  known    as facts, of values a test before the table has bounded

And a pass that goes through the function for each of the things it is about,
or through all of them for each, takes the square of their number, unseen
until a program has thousands of them in one function.  These take the
compiler a fraction of its time, and ten times all of it or more where one
of them does:

  array    20000 writes of one array at a value plus as many constants: what
           each says of the index of the next (opt.c rp_facts)
  arrays   10000 arrays, all of them live while 1200 more are made: the
           collector's list of roots at each (isel_core.inc add_gcroot,
           module_data.c sort_roots)
  tests    850 tests of one value in a row: a way out of one is decided at
           all that follow (opt.c pass_thread)
  loops    3200 loops in a row that run in vectors: which blocks are a
           loop's (opt.c vs_loop), who reads what it makes (readers_of), and
           the order of the blocks after each (ir.c order_spliced)
  ifs      2000 such loops that each keep a value with an if, which becomes a
           select, and leave by a test of their own too: the same, of a loop
           that has lost blocks and has two ways out to one
  refused  900 loops, every second of which is no vectors, as shows when its
           body has been made: what was made of it, and whether it is asked
           again after each of the others (opt.c pass_vectorize)
  bytes    8000 byte shuffles, no two alike, that take two instructions
           each or a table: which two (isel.c sh_plan, and isel_x64.c
           xs_plan, for which every host makes the x86-64 object too)
  states   20 states of a machine over 1000 locals, each reading them all and
           naming the next: which blocks are listed as readers when each of
           them is put back into SSA form (opt.c td_repair).  With all that
           the blocks out of reach read, at each, the lists are 500 MB

Usage: python3 test/run_walks.py [NAME ...]
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_gosp
import hostbuild

ROOT = os.path.dirname(HERE)
BUILD = os.environ.get("BUILD", "build")
WARMC = os.environ.get("WARMC_BIN") or os.path.join(ROOT, BUILD, "warmc")
CPU_LIMIT = 6.0
MEM_LIMIT = 300
M32 = 0xffffffff

MEM = bytes((i * i * 37 + i * 91 + 0x85) & 0xff for i in range(96))


def byte(p):
    return MEM[p] if p < len(MEM) else 0


def u16(p):
    return byte(p) | byte(p + 1) << 8


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def module(funcs):
    return ("(module\n  (memory 1)\n  (data (i32.const 0) \"%s\")\n  (type $A (array (mut i32)))\n%s)\n"
            % ("".join("\\%02x" % b for b in MEM), "".join(funcs)))


def swaps(k, ways, index):
    """a table of so many ways, every second of which swaps $x and $y"""
    return ("    (block $o%d (block $s%d (br_table %s %s))\n"
            "      (local.get $x) (local.set $x (local.get $y)) (local.set $y))\n"
            % (k, k, " ".join("$%s%d" % ("os"[w % 2], k) for w in range(ways)), index))


def swapped(i, ways):
    """whether the way index i takes swaps: past them all, the last does"""
    return min(i, ways - 1) & 1


TWO = "(param $p i32) (result i32) (local $x i32) (local $y i32) (local $s i32)\n"


def sign():
    f = ('  (func (export "sign") ' + TWO +
         "    (local.set $x (i32.load8_s (local.get $p)))\n"
         "    (local.set $y (i32.load8_s offset=1 (local.get $p)))\n" +
         "".join(swaps(k, 13, "(i32.and (i32.load8_u offset=%d (local.get $p)) (i32.const 15))" % (k + 2))
                 for k in range(7)) +
         "    (i32.extend16_s (i32.xor (local.get $x) (i32.const 0x55))))\n")

    def model(p):
        x, y = sx(byte(p), 8), sx(byte(p + 1), 8)
        for k in range(7):
            if swapped(byte(p + k + 2) & 15, 13):
                x, y = y, x
        return sx(x ^ 0x55, 16)
    return [f], [("sign", (p,), model(p)) for p in (0, 1, 5, 20, 33, 70)]


WIDE = 9000
WIDE_INDEX = "(i32.and (i32.load16_u offset=2 (local.get $p)) (i32.const 0x3fff))"


def wide(name, load, uses):
    """two bytes, swapped or not by a table of WIDE ways, and what is made
    of them after"""
    return ('  (func (export "%s") ' % name + TWO +
            "    (local.set $x (%s (local.get $p)))\n"
            "    (local.set $y (%s offset=1 (local.get $p)))\n" % (load, load) +
            swaps(0, WIDE, WIDE_INDEX) + uses + "    (local.get $s))\n")


def wide_pair(x, y, p):
    return (y, x) if swapped(u16(p + 2) & 0x3fff, WIDE) else (x, y)


def copies():
    uses = 300
    f = wide("copies", "i32.load8_s", "".join(
        "    (local.set $s (i32.add (local.get $s) (i32.extend16_s (i32.xor (local.get $x) (i32.const %d)))))\n"
        % (q + 1) for q in range(uses)))

    def model(p):
        x, _ = wide_pair(sx(byte(p), 8), sx(byte(p + 1), 8), p)
        return sx(sum(sx(x ^ (q + 1), 16) for q in range(uses)), 32)
    return [f], [("copies", (p,), model(p)) for p in (0, 1, 2, 9, 31, 64)]


def bits():
    masks = 900
    f = wide("bits", "i32.load8_u", "".join(
        "    (local.set $s (i32.add (local.get $s) (i32.and (local.get $x) (i32.const %d))))\n"
        % (7 * q + 1) for q in range(masks)) +
             "    (local.set $s (i32.add (local.get $s) (i32.extend16_s (local.get $y))))\n")

    def model(p):
        x, y = wide_pair(byte(p), byte(p + 1), p)
        return sx(sum(x & (7 * q + 1) for q in range(masks)) + y, 32)
    return [f], [("bits", (p,), model(p)) for p in (0, 1, 2, 9, 31, 64)]


def switch():
    ways, v = 3000, "abcdef"
    pick = []
    for k in range(ways):
        a, b, c = v[k % 6], v[(k * 5 + 1) % 6], v[(k * 3 + 2) % 6]
        pick.append((a, v[(k + 1) % 6] if a == b else b, c))
    f = ['  (func (export "switch") (param $n i32) (result i32) (local $s i32)%s\n'
         % "".join(" (local $%s i32)" % x for x in v)]
    f += ["    (local.set $%s (i32.load8_s offset=%d (local.get $n)))\n" % (x, i) for i, x in enumerate(v)]
    f.append("    (loop $l\n")
    for k, (a, b, c) in enumerate(pick):
        f.append("      (local.get $%s) (local.get $%s) (local.set $%s) (local.set $%s)\n"
                 "      (local.set $%s (i32.xor (local.get $%s) (local.get $%s)))\n" % (a, b, a, b, c, c, a))
        f += ["      (local.set $s (i32.add (local.get $s) (i32.extend16_s (local.get $%s))))\n" % v[(k + e) % 6]
              for e in range(2)]
        f.append("      (br_if $l (i32.and (i32.load8_u (local.tee $n (i32.add (local.get $n) (i32.const 1))))"
                 " (i32.const %d)))\n" % (1 << k % 8))
    f.append("    )\n    (local.get $s))\n")

    def model(n):
        x, s, k = {c: sx(byte(n + i), 8) for i, c in enumerate(v)}, 0, 0
        while k < ways:
            a, b, c = pick[k]
            x[a], x[b] = x[b], x[a]
            x[c] ^= x[a]
            s += sx(x[v[k % 6]], 16) + sx(x[v[(k + 1) % 6]], 16)
            n += 1
            k = 0 if byte(n) & (1 << k % 8) else k + 1
        return sx(s, 32)
    return ["".join(f)], [("switch", (n,), model(n)) for n in (0, 7, 40, 90, 200)]


def bounds():
    count = 1000
    funcs = []
    for i in range(count):
        funcs.append('  (func (export "b%d") ' % i +
                     TWO.replace("\n", " (local $a (ref null $A)) (local $b (ref null $A))\n") +
                     "    (local.set $a (array.new $A (i32.const 3) (i32.const 256)))\n"
                     "    (local.set $b (array.new $A (i32.const 5) (i32.const 256)))\n"
                     "    (local.set $x (i32.load8_u (local.get $p)))\n"
                     "    (local.set $y (i32.load8_u offset=1 (local.get $p)))\n" +
                     "".join(swaps(k, 4, "(i32.load8_u offset=%d (local.get $p))" % (k + 2)) for k in range(5)) +
                     "    (local.set $s (i32.add (local.get $x) (i32.const %d)))\n" % i +
                     "".join("    (local.set $s (i32.add (local.get $s) (array.get $A (local.get $%s) (local.get $%s))))\n"
                             % (a, x) for a in "ab" for x in "xy") +
                     "    (local.get $s))\n")

    def model(i, p):
        x, y = byte(p), byte(p + 1)
        for k in range(5):
            if swapped(byte(p + k + 2), 4):
                x, y = y, x
        return x + i + 2 * (3 + 5)
    return funcs, [("b%d" % i, (p,), model(i, p)) for i, p in ((0, 0), (1, 13), (599, 40), (count - 1, 77))]


def counter():
    tables, ways = 4, 24000
    f = ('  (func (export "counter") (param $n i32) (param $p i32) (result i32)\n'
         "    (local $i i32) (local $j i32) (local $s i32) (local $a (ref $A))\n"
         "    (local.set $a (array.new_default $A (i32.const 100)))\n"
         "    (block $q (loop $r\n"
         "      (br_if $q (i32.ge_s (local.get $j) (i32.const 100)))\n"
         "      (array.set $A (local.get $a) (local.get $j) (i32.mul (local.get $j) (local.get $j)))\n"
         "      (local.set $j (i32.add (local.get $j) (i32.const 1)))\n"
         "      (br $r)))\n"
         "    (block $out (loop $l\n"
         "      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))\n"
         "      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))\n"
         "      (local.set $p (i32.add (local.get $p) (i32.const 1)))\n"
         "      (local.set $j (local.get $i))\n" +
         "".join("      (local.set $j (block $t%d (result i32) (drop (block $u%d (result i32)\n"
                 "          (br_table %s (local.get $j) (i32.and (i32.load16_u offset=%d (local.get $p)) (i32.const 0x7fff)))))\n"
                 "        (i32.add (local.get $i) (i32.const %d))))\n"
                 % (k, k, " ".join(["$t%d" % k] * ways + ["$u%d" % k]), k, k + 1) for k in range(tables)) +
         "      (local.set $i (local.get $j)) (br $l)))\n"
         "    (local.get $s))\n")

    def model(n, p):
        i = s = 0
        while i < n:
            if i >= 100:
                return "trap: out of bounds array access"
            assert p < len(MEM), "no byte past the data steps the counter"
            s += i * i
            p += 1
            j = i
            for k in range(tables):
                if u16(p + k) & 0x7fff >= ways:
                    j = i + k + 1
            i = j
        return sx(s, 32)
    return [f], [("counter", (n, p), model(n, p)) for n, p in ((0, 0), (3, 0), (40, 0), (25, 9), (12, 30))]


def facts_of(name, bounded):
    ways = 9000
    index = "(i32.and (i32.load16_u offset=%d (i32.add (local.get $p) (local.get $g))) (i32.const 0x3fff))"
    f = ('  (func (export "%s") ' % name + TWO.replace("\n", " (local $g i32) (local $a (ref null $A))\n") +
         "    (local.set $a (array.new_default $A (i32.const 1000)))\n" +
         ("    (local.set $x (i32.load16_u (local.get $p)))\n"
          "    (local.set $y (i32.load16_u offset=1 (local.get $p)))\n"
          "    (if (i32.gt_u (local.get $x) (i32.const 40000)) (then (return (i32.const -1))))\n"
          "    (if (i32.gt_u (local.get $y) (i32.const 40000)) (then (return (i32.const -2))))\n" if bounded else "") +
         "    (block $out (loop $l\n"
         "      (br_if $out (i32.ge_s (local.get $x) (i32.const 45000)))\n"
         "      (local.set $g (i32.add (local.get $g) (i32.const 1)))\n" +
         "".join("      (local.set $s (i32.add (local.get $s) (i32.rem_u (local.get $%s) (i32.const %d))))\n"
                 "      (array.set $A (local.get $a) (i32.rem_u (local.get $%s) (i32.const 999)) (local.get $s))\n"
                 % ("xy"[q % 2], q + 3, "yx"[q % 2]) for q in range(6)) +
         "".join("      (local.set $%s (block $t%d (result i32) (block $x%d (result i32) (br $t%d (block $u%d (result i32)\n"
                 "        (br_table %s (local.get $%s) %s)))) (drop) (i32.add (local.get $%s) (i32.const %d))))\n"
                 % (v, k, k, k, k,
                    " ".join("$t%d %s%d" % (k, "$u" if w % 2 else "$x", k) for w in range(ways // 2)),
                    v, index % (2 * k), w2, k + 1)
                 for k, (v, w2) in enumerate((("x", "y"), ("y", "x")))) +
         "      (br_if $l (i32.lt_s (local.get $g) (i32.const 50)))))\n"
         "    (i32.add (local.get $s) (array.get $A (local.get $a) (i32.const 5))))\n")

    def model(p):
        x = y = s = g = 0
        a = [0] * 1000
        if bounded:
            x, y = u16(p), u16(p + 1)
            if x > 40000:
                return -1
            if y > 40000:
                return -2
        while x < 45000:
            g += 1
            for q in range(6):
                s = (s + (y if q % 2 else x) % (q + 3)) & M32
                a[(x if q % 2 else y) % 999] = s
            for k in range(2):
                # the ways: $t, $x or $u by turns; $x alone hands on the other's
                i = min(u16(p + g + 2 * k) & 0x3fff, ways - 1)
                if i & 1 and not (i >> 1) & 1:
                    if k:
                        y = x + 2
                    else:
                        x = y + 1
            if g >= 50:
                break
        return sx(s + a[5], 32)
    return [f], [(name, (p,), model(p)) for p in (0, 3, 11, 17, 60, 80)]


def bytes_():
    n = 8000
    places = [[(a * k + b + (k >> 2) * c) % 32 for k in range(16)]
              for c in range(8) for a in range(1, 32) for b in range(32)][:n - 64]
    places += [[(k ^ q) % 16 if k & 1 else 16 + (k + q) % 16 for k in range(16)] for q in range(64)]
    f = ('  (func (export "bytes") (param $x i32) (result i32) (local $v v128) (local $w v128) (local $s v128)\n'
         "    (local.set $v (i8x16.splat (local.get $x)))\n"
         "    (local.set $v (i8x16.add (local.get $v) (v128.const i8x16 %s)))\n" % " ".join(map(str, range(16))) +
         "    (local.set $w (i8x16.add (local.get $v) (v128.const i8x16 %s)))\n" % " ".join(["16"] * 16) +
         "".join("    (local.set $s (i8x16.add (i8x16.shuffle %s (local.get $v) (local.get $w))"
                 " (i8x16.shl (local.get $s) (i32.const 1))))\n" % " ".join(map(str, p)) for p in places) +
         "    (i32x4.extract_lane 0 (local.get $s)))\n")

    def model(x):
        s = [0] * 16
        for p in places:
            s = [(x + j + 2 * q) & 255 for j, q in zip(p, s)]
        return sx(s[0] | s[1] << 8 | s[2] << 16 | s[3] << 24, 32)
    return [f], [("bytes", (x,), model(x)) for x in (0, 1, 77, 255)]


ARRAY_TRAP = "trap: out of bounds array access"


def array():
    n, size, at = 20000, 20050, range(0, 20000, 97)
    f = ('  (func (export "array") (param $x i32) (result i32) (local $s i32) (local $a (ref $A))\n'
         "    (local.set $a (array.new_default $A (i32.const %d)))\n" % size +
         "".join("    (array.set $A (local.get $a) (i32.add (local.get $x) (i32.const %d)) (i32.const %d))\n"
                 % (k, k * 7 % 1000 + 1) for k in range(n)) +
         "".join("    (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (i32.const %d))))\n" % k
                 for k in at) +
         "    (local.get $s))\n")

    def model(x):
        if x < 0 or x + n > size:
            return ARRAY_TRAP
        return sum((k - x) * 7 % 1000 + 1 for k in at if 0 <= k - x < n)
    return [f], [("array", (x,), model(x)) for x in (0, 1, size - n, size - n + 1, -1)]


def arrays():
    n, calls, short, size = 10000, 1200, 8, 9000
    f = ('  (type $B (array (mut (ref null $A))))\n'
         '  (func (export "arrays") (param $x i32) (result i32) (local $s i32) (local $i i32) (local $b (ref null $B))%s\n'
         % "".join(" (local $a%d (ref null $A))" % k for k in range(n)) +
         "    (local.set $b (array.new_default $B (i32.const %d)))\n    (loop $l\n"
         "      (array.set $B (local.get $b) (local.get $i)\n"
         "        (array.new $A (i32.add (local.get $x) (local.get $i)) (i32.const %d)))\n"
         "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d))))\n"
         % (n, short, n) +
         "".join("    (local.set $a%d (array.get $B (local.get $b) (i32.const %d)))\n" % (k, k) for k in range(n)) +
         "".join("    (array.set $B (local.get $b) (i32.const %d)"
                 " (array.new $A (i32.add (local.get $x) (i32.const %d)) (i32.const %d)))\n" % (k % 4, k, size)
                 for k in range(calls)) +
         "".join("    (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3))"
                 " (array.get $A (local.get $a%d) (local.get $x))))\n" % k for k in range(n)) +
         "    (local.get $s))\n")

    def model(x):
        s = 0
        for k in range(n):
            s = sx(s * 3 + x + k, 32)
        return s if 0 <= x < short else ARRAY_TRAP
    return [f], [("arrays", (x,), model(x)) for x in (0, 3, short - 1, short, -1)]


def tests():
    n, values = 850, 500
    f = ('  (func (export "tests") (param $x i32) (result i32) (local $s i32)\n' +
         "".join("    (if (i32.eq (local.get $x) (i32.const %d))\n"
                 "      (then (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (i32.const %d)))))\n"
                 % (q % values, q + 1) for q in range(n)) +
         "    (local.get $s))\n")

    def model(x):
        s = 0
        for q in range(n):
            if x == q % values:
                s = s * 3 + q + 1
        return s
    return [f], [("tests", (x,), model(x)) for x in (0, 5, 199, 200, values - 1, values, -1)]


def loops():
    n, at = 3200, 8192
    f = ('  (func (export "loops") (param $p i32) (param $n i32) (result i32) (local $s i32) (local $i i32)\n' +
         "".join("    (local.set $i (i32.const 0))\n    (loop $l\n" +
                 ("      (i32.store offset=%d (i32.shl (local.get $i) (i32.const 2)) (i32.add (local.get $s) (local.get $i)))\n"
                  % (at + k % 64 * 4) if k & 1 else
                  "      (local.set $s (i32.add (local.get $s) (i32.load offset=%d (i32.add (local.get $p)"
                  " (i32.shl (local.get $i) (i32.const 2))))))\n" % (k % 16)) +
                 "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))\n"
                 for k in range(n)) +
         "".join("    (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (i32.load offset=%d (i32.const 0))))\n"
                 % (at + 4 * k) for k in range(80)) +
         "    (local.get $s))\n")

    def model(p, m):
        s, w = 0, [0] * 200
        for k in range(n):
            for i in range(m):
                if k & 1:
                    w[k % 64 + i] = s + i
                else:
                    s += u16(p + k % 16 + 4 * i) | u16(p + k % 16 + 4 * i + 2) << 16
        for x in w[:80]:
            s = s * 3 + x
        return sx(s, 32)
    return [f], [("loops", a, model(*a)) for a in ((0, 1), (3, 4), (0, 19), (40, 11))]


def ifs():
    n = 2000
    f = ('  (func (export "ifs") (param $p i32) (param $n i32) (result i32)'
         " (local $s i32) (local $i i32) (local $v i32) (local $k i32)\n"
         "    (local.set $k (i32.add (local.get $n) (i32.const 5)))\n" +
         "".join("    (local.set $i (i32.const 0))\n    (block $q (loop $l\n"
                 "      (br_if $q (i32.ge_u (local.get $i) (local.get $k)))\n"
                 "      (local.set $v (i32.load offset=%d (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))\n"
                 "      (if (i32.gt_s (local.get $v) (local.get $s)) (then (local.set $s (local.get $v))))\n"
                 "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))\n"
                 "    (local.set $s (i32.sub (local.get $s) (i32.const %d)))\n" % (q % 16, 1000003 * (q % 90 + 1))
                 for q in range(n)) +
         "    (local.get $s))\n")

    def model(p, m):
        s = 0
        for q in range(n):
            for i in range(m):
                at = p + q % 16 + 4 * i
                s = max(s, sx(u16(at) | u16(at + 2) << 16, 32))
            s = sx(s - 1000003 * (q % 90 + 1), 32)
        return s
    return [f], [("ifs", a, model(*a)) for a in ((0, 1), (3, 4), (0, 19), (40, 11))]


def refused():
    n, at = 900, 8192
    f = ('  (func (export "refused") (param $p i32) (param $n i32) (result i32) (local $s i32) (local $i i32)\n' +
         "".join("    (local.set $i (i32.const 0))\n    (loop $l\n" +
                 ("      (i32.store offset=%d (i32.shl (local.get $i) (i32.const 2)) (i32.div_u (i32.load offset=%d"
                  " (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))) (i32.const %d)))\n"
                  % (at + k % 64 * 4, k % 16, k % 50 + 3) if k & 1 else
                  "      (local.set $s (i32.add (local.get $s) (i32.load offset=%d (i32.add (local.get $p)"
                  " (i32.shl (local.get $i) (i32.const 2))))))\n" % (k % 16)) +
                 "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))\n"
                 for k in range(n)) +
         "".join("    (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (i32.load offset=%d (i32.const 0))))\n"
                 % (at + 4 * k) for k in range(80)) +
         "    (local.get $s))\n")

    def model(p, m):
        s, w = 0, [0] * 200
        for k in range(n):
            for i in range(m):
                v = u16(p + k % 16 + 4 * i) | u16(p + k % 16 + 4 * i + 2) << 16
                if k & 1:
                    w[k % 64 + i] = v // (k % 50 + 3)
                else:
                    s += v
        for x in w[:80]:
            s = s * 3 + x
        return sx(s, 32)
    return [f], [("refused", a, model(*a)) for a in ((0, 1), (3, 4), (0, 19), (40, 11))]


def states():
    n, m = 1000, 20
    ops = ("add", "xor", "sub")
    f = ('  (func (export "states") (param $p i32) (param $n i32) (result i32) (local $s i32) ' +
         " ".join("(local $l%d i32)" % i for i in range(n)) + "\n" +
         "".join("    (local.set $l%d (i32.add (local.get $p) (i32.const %d)))\n" % (i, i * 7 + 1) for i in range(n)) +
         "    (block $q (loop $l\n      " + " ".join("(block $b%d" % k for k in reversed(range(m))) +
         "\n      (br_table " + " ".join("$b%d" % k for k in range(m)) + " (local.get $s)))\n" +
         "".join("".join("      (local.set $l%d (i32.%s (local.get $l%d) (local.get $l%d)))\n"
                         % (i, ops[(i + k) % 3], i, (i * 5 + k * 3 + 1) % n) for i in range(n)) +
                 "      (local.set $s (i32.const %d))\n"
                 "      (br_if $q (i32.eqz (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))\n"
                 "      (br $l)%s\n" % ((k * 7 + 3) % m, ")" if k < m - 1 else "") for k in range(m)) +
         "    ))\n    (local.set $s (i32.const 0))\n" +
         "".join("    (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (local.get $l%d)))\n" % i
                 for i in range(n)) +
         "    (local.get $s))\n")

    def model(p, c):
        v, k = [p + i * 7 + 1 & M32 for i in range(n)], 0
        while c:
            for i in range(n):
                y = v[(i * 5 + k * 3 + 1) % n]
                v[i] = (v[i] + y, v[i] ^ y, v[i] - y)[(i + k) % 3] & M32
            k, c = (k * 7 + 3) % m, c - 1
        s = 0
        for x in v:
            s = s * 3 + x & M32
        return sx(s, 32)
    return [f], [("states", a, model(*a)) for a in ((0, 1), (3, 4), (5, 33))]


SHAPES = {
    "sign": sign, "copies": copies, "bits": bits, "switch": switch, "bounds": bounds, "counter": counter,
    "facts": lambda: facts_of("facts", False), "known": lambda: facts_of("known", True),
    "array": array, "arrays": arrays, "tests": tests, "loops": loops, "ifs": ifs,
    "refused": refused, "bytes": bytes_, "states": states,
}
# what x86-64 selects instructions for by rules of its own
X64 = {"bytes"}


def most_memory():
    """the MB the largest of the programs run so far had, 0 where nobody says"""
    try:
        import resource
    except ImportError:                 # Windows
        return 0
    return resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss >> (20 if sys.platform == "darwin" else 10)


def compile_limited(args):
    """what is wrong with a compile that has CPU_LIMIT seconds of CPU and
    MEM_LIMIT MB, or None"""
    before = most_memory()
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        _, err = hostbuild.communicate_limited(p, CPU_LIMIT)
    except subprocess.TimeoutExpired as e:
        p.kill()
        p.communicate()
        cpu = getattr(e, "cpu", None)
        if cpu is not None and cpu < CPU_LIMIT:
            return ("the compile was not done after %g s of the clock, %.1f s of them on a CPU"
                    % (hostbuild.wall_limit(CPU_LIMIT), cpu))
        return "the compile ran past %g s of CPU" % CPU_LIMIT
    if p.returncode:
        return "warmc: " + err.strip()[:300]
    mb = most_memory()
    return "the compile had %d MB of memory" % mb if mb > max(MEM_LIMIT, before) else None


def main():
    names = sys.argv[1:] or list(SHAPES)
    unknown = [n for n in names if n not in SHAPES]
    if unknown:
        print("FAIL[walks] no shape %s" % unknown[0])
        return 1
    flags = gen_gosp.target_flags(BUILD)
    fails, runs = [], 0
    with tempfile.TemporaryDirectory() as tmp:
        for name in names:
            funcs, calls = SHAPES[name]()
            wat = os.path.join(tmp, name + ".wat")
            with open(wat, "w") as f:
                f.write(module(funcs))
            if name in X64:
                bad = compile_limited([WARMC, "-O2", "-c", "--target", "windows", "-o", os.path.join(tmp, "x64.obj"), wat])
                if bad:
                    fails.append("%s -O2 for x86-64: %s" % (name, bad))
            for level in ("-O1", "-O2", "-O3"):
                exe = hostbuild.exe(os.path.join(tmp, name + level))
                bad = compile_limited([WARMC, level] + flags + ["-o", exe, wat])
                if bad:
                    fails.append("%s %s: %s" % (name, level, bad))
                    continue
                for fn, args, want in calls:
                    r = subprocess.run([exe, fn] + [str(a) for a in args], capture_output=True, text=True, timeout=30)
                    got = r.stdout.strip() if r.returncode == 0 else (r.stderr.strip().split("\n") or [""])[-1]
                    runs += 1
                    if want not in got if isinstance(want, str) else got != "i32:%d" % want:
                        fails.append("%s %s: %s%s is %s, not %s" % (name, level, fn, args, got[:80], want))
    for f in fails[:20]:
        print("FAIL[walks] " + f)
    if fails:
        return 1
    print("walks: %d shapes of very many of one thing compile in a compile's time, %d answers right"
          % (len(names), runs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
