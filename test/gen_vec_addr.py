"""test/cases_opt/vec_addr.wat: where the accesses of a vectorised loop are
(opt.c v_access_addr, v_goes_with, v_group_rise, and the bounds of
vectorize_one's guard).  An address is a sum that wraps in the memory's index
type and a static offset on top of it that does not: an access may trap where
the two, taken for one sum, lie inside the memory.  The module's header says
what each function is; every answer is worked out here, by running each loop
as wasm does.

  python3 test/gen_vec_addr.py test/cases_opt/vec_addr.wat
"""
import sys

M64 = (1 << 64) - 1
PAGES = 2
SIZE = PAGES << 16
FNV = 1099511628211
TRAP = "trap: out of bounds memory access"

LOAD = {1: "i32.load8_u", 2: "i32.load16_u", 4: "i32.load", 8: "i64.load"}
STORE = {1: "i32.store8", 2: "i32.store16", 4: "i32.store", 8: "i64.store"}


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


def num(t, v):
    """v as t's constant"""
    v = s64(v)
    return "(%s.const %d)" % (t, v if t == "i64" else (v + (1 << 31) & 0xffffffff) - (1 << 31))


class Acc:
    """an access of w bytes at base + i * step + off (mod 2^32 or 2^64), base
    being nothing, the argument p or the argument q, and at the static offset
    `extra` above that; a store writes k, or the sum of the round's loads, k
    more; a load is added up unless it is dead; other: of the memory $other.
    A step that is a tuple is a sum of i shifted by each of those numbers"""

    def __init__(self, step, off, extra, base=None, store=None, dead=False, other=False):
        self.shifts = step if isinstance(step, tuple) else None
        self.step, self.off, self.extra = step, off, extra
        self.base, self.store, self.dead, self.other = base, store, dead, other


def L(step, off, extra, **k):
    return Acc(step, off, extra, **k)


def S(step, off, extra, k=0x5b, **kw):
    return Acc(step, off, extra, store=k, **kw)


class Fn:
    """n rounds of a loop from i = i0, counting up or down by `by`, each run a
    (p, i0, n) or (p, i0, n, q).  What a round loads is added to the sum as
    many at a time as the slowest access has elements a round: one, or each
    on its own.  big: a 64-bit memory; long: a 32-bit one whose addresses are
    an i64 counter's, wrapped"""

    def __init__(self, name, w, accs, runs, down=False, big=False, by=1, long=False):
        self.name, self.w, self.accs, self.runs, self.down, self.big = name, w, accs, runs, down, big
        self.by, self.long = by, long
        for a in accs:
            if a.shifts:
                a.step = sum(1 << (sh & (63 if big or long else 31)) for sh in a.shifts)
        self.each = min(a.step for a in accs) > w
        self.copies = any(a.store is not None for a in accs) and any(a.store is None for a in accs)
        self.two = any(a.base == "q" for a in accs)

    # ---- as wasm ----------------------------------------------------------
    def wat(self):
        t = "i64" if self.big else "i32"
        ct = "i64" if self.long else t
        v = "i64" if self.w == 8 else "i32"
        body, terms = [], []
        for a in self.accs:
            e = "(local.get $i)"
            if a.shifts:
                es = ["(%s.shl %s (%s.const %d))" % (ct, e, ct, sh) for sh in a.shifts]
                e = es[0] if len(es) == 1 else "(%s.add %s %s)" % (ct, *es)
                if self.long:
                    e = "(i32.wrap_i64 %s)" % e
            elif a.step != 1:
                sh = a.step.bit_length() - 1
                e = ("(%s.shl %s (%s.const %d))" % (t, e, t, sh) if a.step == 1 << sh
                     else "(%s.mul %s %s)" % (t, e, num(t, a.step)))
            if a.base:
                e = "(%s.add (local.get $%s) %s)" % (t, a.base, e)
            if a.off:
                e = "(%s.add %s %s)" % (t, e, num(t, a.off))
            mem = " $other" if a.other else " $big" if self.big else ""
            at = "%s%s %s" % (mem, " offset=%d" % a.extra if a.extra else "", e)
            if a.store is not None:
                x = "(%s.const %d)" % (v, a.store)
                if self.copies:
                    x = "(%s.add (local.get $x) %s)" % (v, x)
                body.append("(%s%s %s)" % (STORE[self.w], at, x))
            elif a.dead:
                body.append("(drop (%s%s))" % (LOAD[self.w], at))
            else:
                terms.append("(%s%s)" % (LOAD[self.w], at))
        if not self.each:
            while len(terms) > 1:
                terms[:2] = ["(%s.add %s %s)" % (v, terms[0], terms[1])]
        if self.copies:
            body.insert(0, "(local.set $x %s)" % terms[0])
        else:
            body += ["(local.set $s (%s.add (local.get $s) %s))" % (v, t_) for t_ in terms]
        step = "sub" if self.down else "add"
        out = ["  (func (export \"%s\") (param $p %s) (param $i %s) (param $n %s)%s (result i64) (local $s %s) (local $x %s)"
               % (self.name, t, ct, ct, " (param $q %s)" % t if self.two else "", v, v),
               "    (local.set $n (%s.%s (local.get $i) %s))" % (
                   ct, step, "(local.get $n)" if self.by == 1 else "(%s.mul (local.get $n) (%s.const %d))" % (ct, ct, self.by)),
               "    (loop $l"]
        out += ["      " + b for b in body]
        out += ["      (br_if $l (%s.ne (local.tee $i (%s.%s (local.get $i) (%s.const %d))) (local.get $n))))"
                % (ct, ct, step, ct, self.by)]
        s = "(local.get $s)" if v == "i64" else "(i64.extend_i32_u (local.get $s))"
        i = "(local.get $i)" if ct == "i64" else "(i64.extend_i32_u (local.get $i))"
        h = "(i64.xor %s (i64.mul %s (i64.const 31)))" % (s, i)
        if any(a.store is not None for a in self.accs):
            h = "(i64.add %s (call $hash%s))" % (h, "64" if self.big else "32")
        return "\n".join(out + ["    " + h + ")"])

    # ---- and here ----------------------------------------------------------
    def answer(self, p, i0, n, q=0):
        mask = M64 if self.big else (1 << 32) - 1
        imask = M64 if self.long else mask
        mem = bytearray(FILL)
        vm = M64 if self.w == 8 else (1 << 32) - 1
        s, i = 0, i0 & imask
        for _ in range(n):
            x = 0
            for a in sorted(self.accs, key=lambda a: a.store is not None):
                at = ({None: 0, "p": p, "q": q}[a.base] + i * a.step + a.off & mask) + a.extra
                if at + self.w > SIZE:
                    return TRAP
                if a.store is not None:
                    mem[at:at + self.w] = (x + a.store & vm).to_bytes(8, "little")[:self.w]
                elif self.copies:
                    x += int.from_bytes(mem[at:at + self.w], "little")
                elif not a.dead:
                    s = s + int.from_bytes((OTHER if a.other else mem)[at:at + self.w], "little") & vm
            i = i + (-self.by if self.down else self.by) & imask
        h = s ^ i * 31 & M64
        if any(a.store is not None for a in self.accs):
            h += digest(mem)
        return "i64:%d" % s64(h)


def fill(a):
    return (a * 0x9E3779B1 & 0xffffffff) >> 23 & 0xff


FILL = bytes(fill(a) for a in range(SIZE))
OTHER = bytes(x ^ 0x5a for x in FILL)


def digest(mem):
    h = 0
    for at in range(0, SIZE, 8):
        h = (h ^ int.from_bytes(mem[at:at + 8], "little")) * FNV & M64
        h ^= h >> 29
    return h


HELPERS = """  (memory $m %(P)d)
  (memory $big i64 %(P)d)
  (memory $other %(P)d)
  (func $fill (local $i i32) (local $x i32)
    (loop $l
      (local.set $x (i32.shr_u (i32.mul (local.get $i) (i32.const 0x9E3779B1)) (i32.const 23)))
      (i32.store8 $m (local.get $i) (local.get $x))
      (i32.store8 $big (i64.extend_i32_u (local.get $i)) (local.get $x))
      (i32.store8 $other (local.get $i) (i32.xor (local.get $x) (i32.const 0x5a)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %(S)d)))))
  (start $fill)
""" % {"P": PAGES, "S": SIZE} + "".join("""  (func $hash%(B)s (result i64) (local $i i32) (local $h i64)
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load %(M)s)) (i64.const %(F)d)))
      (local.set $h (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const %(S)d))))
    (local.get $h))
""" % {"B": b, "M": m, "F": FNV, "S": SIZE}
    for b, m in (("32", "$m (local.get $i)"), ("64", "$big (i64.extend_i32_u (local.get $i))")))


def functions():
    out = []

    def fn(*a, **k):
        out.append(Fn(*a, **k))

    for big in (False, True):
        b = "b" if big else ""
        # one place: the sum starts, or ends, below the offset on top of it
        for w in (1, 2, 4, 8):
            fn(b + "up%d" % w, w, [L(w, -w, 4096)], [(0, 0, 70), (0, 1, 70)], big=big)
            fn(b + "dn%d" % w, w, [L(w, -3 * w, 4096)], [(0, 70, 69), (0, 70, 68)], down=True, big=big)
        fn(b + "upst", 4, [S(4, -4, 4096)], [(0, 0, 50), (0, 1, 50)], big=big)
        fn(b + "dnst", 2, [S(2, -2, 4096)], [(0, 60, 60 + 1), (0, 60, 60)], down=True, big=big)
        # from a pointer
        fn(b + "upp", 4, [L(4, 0, 16, base="p")], [(-8, 0, 40), (-8, 2, 40), (800, 0, 40), (SIZE - 176, 0, 40), (SIZE - 172, 0, 40)], big=big)
        fn(b + "dnp", 4, [L(4, 0, 16, base="p")], [(-8, 41, 41), (-8, 41, 40), (-8, 41, 42), (800, 41, 41)], down=True, big=big)
        fn(b + "copy", 1, [L(1, 0, 40, base="p"), S(1, 0, 900, base="p")], [(-20, 0, 64), (-20, 20, 64), (3, 0, 64)], big=big)
        fn(b + "dnp_far", 4, [L(4, 0, 4096, base="p")], [(-172, 41, 40), (-168, 41, 40), (-160, 41, 40), (0, 41, 40)], down=True, big=big)
        # a store at an offset, whose neighbour above the next round loads
        fn(b + "next_up", 4, [L(4, 0, 0, base="q"), S(4, 0, 256, base="p")], [(1024, 0, 48, 1024 + 252), (1024, 0, 48, 1024 + 256), (1024, 0, 48, 8192)], big=big)
        fn(b + "next_dn", 4, [L(4, 0, 0, base="q"), S(4, 0, 256, base="p")], [(1024, 47, 48, 1024 + 260), (1024, 47, 48, 1024 + 256), (1024, 47, 48, 8192)], down=True, big=big)
        # two places an iteration, each with a sum and an offset of its own
        fn(b + "two_sums", 4, [L(8, -4, 4096), L(8, 0, 4096)], [(0, 0, 33), (0, 1, 33)], big=big)
        fn(b + "two_high", 4, [L(8, 0, 0), L(8, -4, 8)], [(0, 0, 33), (0, 1, 33)], big=big)
        fn(b + "two_low", 4, [L(8, -4, 4), L(8, 4, 0)], [(0, 0, 33), (0, 1, 33)], big=big)
        fn(b + "two_down", 4, [L(8, -4, 4104), L(8, 0, 4104)], [(0, 33, 34), (0, 33, 33)], down=True, big=big)
        fn(b + "two_st", 8, [S(16, -8, 4096), S(16, -8, 4104)], [(0, 0, 21), (0, 1, 21)], big=big)
        fn(b + "two_over", 4, [L(8, 0, 0), L(8, 8, (M64 if big else 0xffffffff) - 3)], [(0, 1, 20)], big=big)
        if big:         # (and where it is the 64 bits all but 2^62)
            fn("btwo_far", 4, [L(8, 0, 0), L(8, 1 << 62, (3 << 62) + 4)], [(0, 1, 20)], big=big)
        # the two halves of a pair from two pointers, and from two memories
        fn(b + "two_ptrs", 4, [L(8, 0, 0, base="p"), L(8, 4, 0, base="q")], [(4096, 0, 41, 12288), (4096, 0, 41, 4096)], big=big)
        if not big:
            fn("two_mems", 4, [L(8, 0, 0, base="p"), L(8, 4, 0, base="p", other=True)], [(4096, 0, 41)])
        # two and three ways interleaved, beside a load of one
        fn(b + "ways2", 4, [L(8, -8, 4096), L(8, -8, 4100), L(4, 0, 9000)], [(0, 0, 37), (0, 1, 37)], big=big)
        fn(b + "ways2dn", 4, [L(8, -8, 4096), L(8, -8, 4100), L(4, 0, 9000)], [(0, 37, 38), (0, 37, 37)], down=True, big=big)
        fn(b + "ways3", 4, [L(12, -12, 4096), L(12, -12, 4100), L(12, -12, 4104), L(4, 0, 9000)], [(0, 0, 37), (0, 1, 37)], big=big)
        fn(b + "ways3dn", 4, [L(12, -12, 4096), L(12, -12, 4100), L(12, -12, 4104), L(4, 0, 9000)], [(0, 37, 38), (0, 37, 37)], down=True, big=big)
        # i and i * (2^32 / w + 1) step alike where i steps by w, but how far
        # apart they are is up to where i starts, 401 here: one element or
        # 1024 bytes, where the numbers added to the two say 2^32 / w more
        for w in (4,) if big else (2, 4, 8):
            turn = (1 << (64 if big else 32)) // w
            for name, d in (("ahead", w), ("behind", -w), ("far", 1024)):
                for down in (False, True):
                    fn(b + "co%d_%s%s" % (w, name, "_dn" if down else ""), w,
                       [L(1, 0, 0, base="p"), S(turn + 1, d - turn, 0, base="p")],
                       [(4096, 401, 50)], down=down, big=big, by=w)
        # what nothing reads, past the memory's end at the start alone
        fn(b + "dead", 4, [L(4, 0, 0, base="p", dead=True)], [(SIZE - 160, 41, 41), (SIZE - 160, 40, 40), (SIZE - 160, 39, 39)], down=True, big=big)
        fn(b + "dead3", 4, [L(12, 0, 0, base="p", dead=True), L(12, 4, 0, base="p", dead=True), L(12, 8, 0, base="p", dead=True), L(4, 0, 9000)],
           [(SIZE - 480, 40, 40), (SIZE - 480, 39, 39)], down=True, big=big)
        fn(b + "dead_half", 4, [L(8, 0, 0, base="p", dead=True), L(8, 4, 0, base="p"), L(4, 0, 9000)],
           [(SIZE - 320, 40, 40), (SIZE - 320, 39, 39)], down=True, big=big)

    # an index in 64 bits, of which a wrap keeps 32: a shift by 32 or more
    # leaves nothing there, by itself or beside another; and amounts taken
    # mod 64 or 32
    def long(name, w, accs, **k):
        fn(name, w, accs, [(4096, 1 << 32, 50)], long=True, **k)
    for w, lg in ((1, 0), (2, 1), (4, 2), (8, 3)):
        long("long%d" % w, w, [L((32 + lg,), 0, 0, base="p")])
        long("long%d_two" % w, w, [L((lg, 32 + lg), 0, 0, base="p")])
    long("long_st", 4, [S((34,), 0, 0, base="p")])
    long("long_dn", 4, [L((34,), 8, 0, base="p")], down=True)
    long("long_two_st", 2, [S((33, 1), 0, 6, base="p")])
    long("long_98", 4, [L((98,), 0, 0, base="p")])
    long("long_66", 4, [L((66,), 0, 0, base="p")])
    fn("short_34", 4, [L((34,), 0, 0, base="p")], [(4096, 3, 50)])
    fn("bshort_66", 4, [L((66,), 0, 0, base="p")], [(4096, 3, 50)], big=True)

    # accesses of one base that move at different speeds, some of them beside
    # one another when the loop starts
    speeds = {
        "pairs_and_one": (1, [L(2, 0, 10244), L(2, 1, 10244), L(1, 2, 10244), S(1, 0, 30000)]),
        "pairs_then_one": (4, [L(8, 0, 10240), L(8, 4, 10240), L(4, 8, 10240)]),
        "one_then_pairs": (4, [L(4, -4, 10240), L(8, 0, 10240), L(8, 4, 10240)]),
        "threes_and_one": (2, [L(6, 0, 10240), L(6, 2, 10240), L(6, 4, 10240), L(2, 6, 10240), S(2, 0, 30000)]),
        "threes_and_pairs": (4, [L(12, 0, 10240), L(12, 4, 10240), L(12, 8, 10240), L(8, 12, 10240), L(8, 16, 10240), L(4, 0, 9000)]),
        "fours_and_one": (1, [L(4, 0, 10240), L(4, 1, 10240), L(4, 2, 10240), L(4, 3, 10240), L(1, 4, 10240), L(1, -1, 10240), S(1, 0, 30000)]),
    }
    for name, (w, accs) in speeds.items():
        fn(name, w, accs, [(0, 0, 100)])
        fn(name + "_dn", w, accs, [(0, 100, 100)], down=True)
    return out


HEAD = """;; Where the accesses of a vectorised loop are (opt.c v_access_addr,
;; v_goes_with, v_group_rise and the bounds of vectorize_one's guard).  An
;; access's address is a sum that wraps in the memory's index type, and its
;; static offset on top of it, which does not wrap: i - 1 in front of an
;; offset traps for an i of 0, though the two taken for one sum lie inside
;; the memory, where the vector loop read and wrote.  Each function is n
;; rounds of a loop from i up or down; it adds up what it loads, and hashes
;; the memory where it stores.  From test/gen_vec_addr.py, which works out
;; every answer.  Those whose names start with b are of a 64-bit memory.
;;
;;   up* dn*     one access of 1 to 8 bytes, (i - 1) * w or (i - 3) * w and an
;;               offset, up from a sum below 0 or down to one, and not
;;   upst dnst   a store
;;   upp dnp dnp_far copy
;;               from a pointer: just below the end of the 32 bits, inside
;;               the memory, and past its end
;;   next_*      a store at an offset from p and a load from q, one place
;;               ahead of it: each round loads what the one before stored
;;   two_*       two places beside one another, each a sum and an offset of
;;               its own: the low one's sum the least, the high one's, down,
;;               stored; two_over, whose high one's offset is the 32 bits
;;               less 4, at which it traps wherever it is, and two_far, whose
;;               sum and offset come to 2^64 together; and pairs that are
;;               none, of two pointers and of two memories
;;   ways*       two and three ways interleaved, whose first element is the
;;               one that traps
;;   co*         a load at i and a store at i * (2^32 / s + 1), of a counter
;;               that steps by s, 2, 4 or 8: as far a round as one another,
;;               and how far apart is up to where i starts: the store one
;;               element ahead of the load, one behind it, or 1024 bytes on
;;   long* short_34 bshort_66
;;               the index an i64 shifted and wrapped: by 32 or more, which
;;               leaves nothing of it, by itself or beside a shift that does
;;               (*_two), and amounts past the type's width
;;   dead*       loads nothing reads, past the memory's end in the first
;;               rounds alone, which the vector loop runs: their trap stays,
;;               of one place, of three ways, and of one way of two
;;   pairs_* one_then_pairs threes_* fours_*
;;               accesses of one base that move at different speeds and lie
;;               beside one another where the loop starts: a[2i], a[2i + 1]
;;               and a[i + 2] are no three places of one vector
;;
;; stats -O2 a64: vectorised=%(VEC)s
;; stats -O2 -fno-fold a64: vectorised=%(VEC)s
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-dce
;; flags: -O2 -fno-fold
;;
"""


def main(path):
    fns = functions()
    lines = []
    for f in fns:
        for run in f.runs:
            args = " ".join("%d" % x for x in run)
            lines.append(";; run: %s %s => %s" % (f.name, args, f.answer(*run)))
    vec = sys.argv[2] if len(sys.argv) > 2 else "65"
    with open(path, "w") as fh:
        fh.write(HEAD % {"VEC": vec} + "\n".join(lines) + "\n(module\n" + HELPERS
                 + "\n".join(f.wat() for f in fns) + ")\n")


if __name__ == "__main__":
    main(sys.argv[1])
