"""test/cases_opt/dead_stores.wat: a store and one over it, at one place that
their addresses spell in two ways, or with something between them.  The
module's header says what each function is; the answers are worked out here.

  python3 test/gen_dead_stores.py test/cases_opt/dead_stores.wat
"""
import struct
import sys

M32 = (1 << 32) - 1
SIZE = 65536
OOB = "out of bounds memory access"

HEAD = """\
;; A store that a later one writes over is dead (opt.c pass_memopt) where the
;; later one traps if it does, and with the same trap.
;;
;; Two addresses of one place may not be one for every q: q[8] is past any
;; memory where q + 8 wraps, and (q + 8)[0] is not.  toN stores N bits first
;; through the offset and then through the add, which leaves both; fromN the
;; other way round, where the first is dead.  Through q - 64, and with some of
;; it in each, first and second; chain has two dead.  With -fexact-trap the
;; later must not trap alone either: only an access of q itself before them
;; shows that q + 8 did not wrap (vouched).
;;
;; With what may trap another way between the two the first would trap ahead
;; of that, and is not dead: the functions from divu on store at q, do what
;; may trap for d, and store at q again.  From divc on what is between cannot
;; trap, or only as an access does, and the first store is dead still.
;;
;; At a constant address inside the memory's smallest size the first store has
;; no trap, and is dead whatever is between: the functions from first on, a
;; division between, are of such places, up to the last one (last..), and of
;; the next to it (past..), which are not.  Nor is one past the smallest size
;; that the memory was grown for (grown), nor one a call reads (peeked).
;; (far_long's address is past 2^64: it traps ahead of its store, which could
;; go for all that.)
;; test/gen_dead_stores.py makes the module and works out the answers.
;;
;; stats -O2: dead_stores=30
;; stats -O2 -fexact-trap a64: dead_stores=6
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-guard-pages
"""


class Trap(Exception):
    pass


def f32(bits):
    return struct.unpack("<f", struct.pack("<I", bits & M32))[0]


def s32(v):
    return (v & M32) - (1 << 32 if v & 1 << 31 else 0)


class Mem:
    def __init__(self):
        self.b = {}

    def place(self, q, c, i, w):
        a = ((q + c) & M32) + i
        if a + w > SIZE:
            raise Trap(OOB)
        return a

    def store(self, a, v, w):
        for k in range(w):
            self.b[a + k] = v >> 8 * k & 255

    def load(self, a, w):
        return sum(self.b.get(a + k, 0) << 8 * k for k in range(w))


def addr(c):
    return "(i32.add (local.get $q) (i32.const %d))" % c if c else "(local.get $q)"


# bits: store, what of the value goes in, load as an i32
WIDTH = {
    8: ("i32.store8", "(i32.const %d)", "(i32.load8_u %s %s)"),
    16: ("i32.store16", "(i32.const %d)", "(i32.load16_u %s %s)"),
    32: ("i32.store", "(i32.const %d)", "(i32.load %s %s)"),
    64: ("i64.store", "(i64.const %d)", "(i32.wrap_i64 (i64.load %s %s))"),
    128: ("v128.store", "(i32x4.splat (i32.const %d))", "(i32x4.extract_lane 0 (v128.load %s %s))"),
}
# name, width, the places written one after another as (added, offset)
PLACES = ([("to%d" % w, w, [(0, 8), (8, 0)]) for w in WIDTH]
          + [("from%d" % w, w, [(8, 0), (0, 8)]) for w in WIDTH]
          + [("down", 32, [(-64, 72), (8, 0)]), ("up", 32, [(8, 0), (-64, 72)]),
             ("half", 32, [(4, 4), (8, 0)]), ("whole", 32, [(8, 0), (4, 4)]),
             ("same", 32, [(8, 4), (8, 4)]), ("vouched", 8, [(0, 0), (8, 0), (0, 8)]),
             ("chain", 32, [(0, 8), (8, 0), (0, 8)]), ("unchained", 32, [(0, 8), (8, 0), (4, 4)])])
QS = {None: (0, -4), "to32": (0, SIZE - 12, SIZE - 11, -4, -8, -9),
      "from32": (0, SIZE - 11, -4, -8, -9), "down": (0, 8, 63, 64, -8), "up": (8, 64, 0),
      "half": (0, -4, -5, -8, -9), "whole": (0, -4, -5), "same": (0, -8, -9, SIZE - 16, SIZE - 15),
      "vouched": (0, -4, -8), "chain": (0, -4, -8), "unchained": (0, -4, -5, -8)}


def places(q, w, at, nowrap=False):
    """what the last place holds after the stores; nowrap: with one over
    another taken for at its place where nothing is taken off q, -O3's
    -faddr-nowrap"""
    m = Mem()
    try:
        for k, (c, i) in enumerate(at):
            if not nowrap or k + 1 == len(at) or min(c for c, _ in at) < 0:
                m.store(m.place(q, c, i, w // 8), k + 1, w // 8)
        return "i32:%d" % m.load(m.place(q, at[-1][0], at[-1][1], w // 8), min(w, 32) // 8)
    except Trap as t:
        return "trap: %s" % t


def place_fn(name, w, at):
    st, val, ld = WIDTH[w]
    out = "  (func (export \"%s\") (param $q i32) (result i32)\n" % name
    for k, (c, i) in enumerate(at):
        out += "    (%s offset=%d %s %s)\n" % (st, i, addr(c), val % (k + 1))
    return out + "    " + ld % ("offset=%d" % at[-1][1], addr(at[-1][0])) + ")\n"


def fail(text):
    raise Trap(text)


def div(d, signed):
    if d == 0:
        fail("integer divide by zero")
    if signed and d == -1:
        fail("integer overflow")
    return -(1 << 31) // d if signed and d > 0 else (1 << 31) // -d if signed else 100 // (d & M32)


def rem(d):
    return fail("integer divide by zero") if d == 0 else 100 % (d & M32)


def trunc(d):
    x = f32(d)
    return fail("invalid conversion to integer") if x != x else int(x)


OBJ = "(local $o (ref null $s)) (local.set $o (select (result (ref null $s)) (global.get $one) (ref.null $s) (local.get $d)))"
EQ = "(local $e eqref) (local.set $e (select (result eqref) (global.get $one) (ref.i31 (i32.const 5)) (local.get $d)))"
I31 = "(local $i i31ref) (local.set $i (select (result i31ref) (ref.i31 (i32.const 5)) (ref.null i31) (local.get $d)))"
ARR = "(local $a (ref null $v)) (local.set $a (select (result (ref null $v)) (global.get $arr) (ref.null $v) (local.get $d)))"
null = lambda v: lambda d: v if d else fail("null reference")
# name, what comes first, what it does as an i32, what that is for d, the
# values of d: one it traps for and others
BETWEEN = [
    ("divu", "", "(i32.div_u (i32.const 100) (local.get $d))", lambda d: div(d, False), (0, 7)),
    ("divs", "", "(i32.div_s (i32.const -2147483648) (local.get $d))", lambda d: div(d, True), (-1, 0, 2)),
    ("remu", "", "(i32.rem_u (i32.const 100) (local.get $d))", rem, (0, 7)),
    ("div64", "", "(i32.wrap_i64 (i64.div_u (i64.const 100) (i64.extend_i32_u (local.get $d))))",
     lambda d: div(d, False), (0, 7)),
    ("trunc", "", "(i32.trunc_f32_s (f32.reinterpret_i32 (local.get $d)))", trunc, (0x7fc00000, 0x41000000)),
    ("fieldget", OBJ, "(struct.get $s 0 (local.get $o))", null(3), (0, 1)),
    ("fieldset", OBJ, "(block (result i32) (struct.set $s 1 (local.get $o) (i32.const 4)) (i32.const 9))",
     null(9), (0, 1)),
    ("arrlen", ARR, "(array.len (local.get $a))", null(4), (0, 1)),
    ("elemget", "", "(array.get $v (global.get $arr) (local.get $d))",
     lambda d: 6 if 0 <= d < 4 else fail("out of bounds array access"), (4, 3)),
    ("elemset", "", "(block (result i32) (array.set $v (global.get $arr) (local.get $d) (i32.const 6)) (i32.const 9))",
     lambda d: 9 if 0 <= d < 4 else fail("out of bounds array access"), (4, 3)),
    ("i31get", I31, "(i31.get_s (local.get $i))", null(5), (0, 1)),
    ("nonnull", OBJ, "(ref.is_null (ref.as_non_null (local.get $o)))", null(0), (0, 1)),
    ("cast", EQ, "(ref.is_null (ref.cast (ref $s) (local.get $e)))",
     lambda d: 0 if d else fail("cast failure"), (0, 1)),
    ("tableget", "", "(ref.is_null (table.get $t (local.get $d)))",
     lambda d: 1 if 0 <= d < 4 else fail("out of bounds table access"), (4, 3)),
    ("tableset", "", "(block (result i32) (table.set $t (local.get $d) (ref.null func)) (i32.const 9))",
     lambda d: 9 if 0 <= d < 4 else fail("out of bounds table access"), (4, 3)),
    # nothing here can trap but as an access of the memory does
    ("divc", "", "(i32.div_u (local.get $d) (i32.const 7))", lambda d: d // 7, (70,)),
    ("truncsat", "", "(i32.trunc_sat_f32_s (f32.reinterpret_i32 (local.get $d)))",
     lambda d: int(f32(d)) if f32(d) == f32(d) else 0, (0x7fc00000,)),
    ("fieldgiven", "", "(struct.get $s 0 (global.get $one))", lambda d: 3, (0,)),
    ("fieldput", "", "(block (result i32) (struct.set $s 1 (global.get $one) (local.get $d)) (i32.const 9))",
     lambda d: 9, (0,)),
    ("elemput", "", "(block (result i32) (array.set $v (global.get $arr) (i32.const 1) (local.get $d)) (i32.const 9))",
     lambda d: 9, (6,)),
    ("global", "", "(block (result i32) (global.set $g (local.get $d)) (i32.const 9))", lambda d: 9, (0,)),
    ("elemdrop", "", "(block (result i32) (elem.drop $dropped) (i32.const 9))", lambda d: 9, (0,)),
    ("datadrop", "", "(block (result i32) (data.drop $dropped) (i32.const 9))", lambda d: 9, (0,)),
    ("loaded", "", "(i32.load offset=4 (local.get $q))", None, (0,)),
    ("stored", "", "(block (result i32) (i32.store offset=4 (local.get $q) (local.get $d)) (i32.const 9))", None, (8,)),
]


def between(op, q, d):
    name, _, _, f, _ = op
    m = Mem()
    try:
        p = m.place(q, 0, 0, 4)
        m.store(p, 1, 4)
        if name == "loaded":
            x = m.load(m.place(q, 0, 4, 4), 4)
        elif name == "stored":
            m.store(m.place(q, 0, 4, 4), d, 4)
            x = 9
        else:
            x = f(d)
        m.store(p, x & M32, 4)
        return "i32:%d" % s32(m.load(p, 4) + 100)
    except Trap as t:
        return "trap: %s" % t


def between_fn(op):
    name, first, what, _, _ = op
    return ("  (func (export \"%s\") (param $q i32) (param $d i32) (result i32) (local $x i32)%s\n"
            "    (i32.store (local.get $q) (i32.const 1))\n    (local.set $x %s)\n"
            "    (i32.store (local.get $q) (local.get $x))\n"
            "    (i32.add (i32.load (local.get $q)) (i32.const 100)))\n" % (name, first and " " + first, what))


# name, memory, width, constant address, offset
FAR32, FAR64 = (1 << 32) - 4, (1 << 64) - 4
CONSTANT = [("first", 0, 32, 0, 0), ("last", 0, 32, SIZE - 4, 0), ("past", 0, 32, SIZE - 3, 0),
            ("last_off", 0, 32, 16, SIZE - 20), ("past_off", 0, 32, 16, SIZE - 19), ("far_off", 0, 32, 8, FAR32),
            ("last8", 0, 8, SIZE - 1, 0), ("past8", 0, 8, SIZE, 0),
            ("last64", 0, 64, SIZE - 8, 0), ("past64", 0, 64, SIZE - 7, 0),
            ("last128", 0, 128, SIZE - 16, 0), ("past128", 0, 128, SIZE - 15, 0),
            ("last_long", 1, 32, 16, SIZE - 20), ("past_long", 1, 32, 16, SIZE - 19), ("far_long", 1, 32, 8, FAR64),
            ("grown", 2, 32, SIZE, 0), ("peeked", 0, 32, 64, 0)]


def constant(name, mem, w, c, off, d):
    if c + off + w // 8 > SIZE * (2 if name == "grown" else 1):
        return "trap: %s" % OOB
    if d == 0:
        return "trap: integer divide by zero"
    return "i32:%d" % (100 // d + (1 if name == "peeked" else 0) + 2)


def constant_fn(name, mem, w, c, off):
    st, val, ld = WIDTH[w]
    at = "%d offset=%d" % (mem, off)
    a = "(i%d.const %d)" % (64 if mem == 1 else 32, c)
    x = "(i32.div_u (i32.const 100) (local.get $d))"
    if name == "peeked":
        x = "(i32.add %s (call_indirect $f (type $p) (i32.const %d) (i32.const 0)))" % (x, c)
    return ("  (func (export \"%s\") (param $d i32) (result i32) (local $x i32)%s\n"
            "    (%s %s %s %s)\n    (local.set $x %s)\n    (%s %s %s %s)\n    (i32.add (local.get $x) %s))\n"
            % (name, " (drop (memory.grow 2 (i32.const 1)))" if name == "grown" else "",
               st, at, a, val % 1, x, st, at, a, val % 2, ld % (at, a)))


def main():
    runs, fns = [], []
    for name, w, at in PLACES:
        fns.append(place_fn(name, w, at))
        for q in QS.get(name, QS[None]):
            r, r3 = places(q, w, at), places(q, w, at, True)
            runs.append(";; run: %s %d => %s\n" % (name, q, r))
            if r3 != r:
                runs.append(";; run -O3: %s %d => %s\n" % (name, q, r3))
    for op in BETWEEN:
        fns.append(between_fn(op))
        for q in (32, SIZE - 3):
            for d in op[4]:
                runs.append(";; run: %s %d %d => %s\n" % (op[0], q, d, between(op, q, d)))
    for at in CONSTANT:
        fns.append(constant_fn(*at))
        for d in (0, 7):
            runs.append(";; run: %s %d => %s\n" % (at[0], d, constant(*at, d)))
    open(sys.argv[1], "w").write(HEAD + "".join(runs) + """(module
  (memory 1)
  (memory i64 1)
  (memory 1 2)
  (type $s (struct (field (mut i32)) (field (mut i32))))
  (type $v (array (mut i32)))
  (table $t 4 funcref)
  (elem $dropped func)
  (data $dropped "x")
  (global $g (mut i32) (i32.const 0))
  (global $one (ref $s) (struct.new $s (i32.const 3) (i32.const 0)))
  (global $arr (ref $v) (array.new $v (i32.const 6) (i32.const 4)))
  (type $p (func (param i32) (result i32)))
  (table $f (export "calls") funcref (elem $peek))
  (func $peek (type $p) (i32.load (local.get 0)))
""" + "".join(fns) + ")\n")


main()
