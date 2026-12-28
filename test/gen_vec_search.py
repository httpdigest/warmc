"""test/cases_opt/vec_search.wat: loops that look for an element up to a
bound, sixteen bytes at a time (opt.c vs_match, vs_match_unrolled, vs_emit).
The test at the bottom lets the loop run once wherever the bound lies, so the
vector loop's guard has to compare the two as that test does.  The module's
header says what each function is; every answer is worked out here.

  python3 test/gen_vec_search.py test/cases_opt/vec_search.wat
"""
import sys

M32 = (1 << 32) - 1
MIN = -(1 << 31)
SIZE = 1 << 16
AT, KEY = 2048, 7       # where the one element is that the loops look for
LOAD = {1: "i32.load8_u", 2: "i32.load16_u", 4: "i32.load"}


def s32(v):
    v &= M32
    return v - (1 << 32) if v >> 31 else v


class Fn:
    """a loop over elements of w bytes at p, from i, u of them a round, which
    goes on while i `rel` n; mirrored, the bound is the test's first operand,
    zero, i is 0 whatever the call says.  It answers the i it found the key
    at, or with bit 32 the one it ended at"""

    def __init__(self, name, w, u, rel, form=""):
        self.name, self.w, self.u, self.rel, self.form = name, w, u, rel, form

    def wat(self):
        get = "(local.get $%s)".__mod__
        out = ["  (func (export \"%s\") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)" % self.name]
        if self.form == "zero":
            out.append("    (local.set $i (i32.const 0))")
        out.append("    (loop $l")
        i = get("i") if self.w == 1 else "(i32.shl (local.get $i) (i32.const %d))" % (self.w // 2)
        q = "(i32.add (local.get $p) %s)" % i
        if self.u > 1:
            out.append("      (local.set $q %s)" % q)
            q = get("q")
        for k in range(self.u):
            at = "(i32.add %s (i32.const %d))" % (q, k) if k else q
            hit = "(i32.add (local.get $i) (i32.const %d))" % k if k else get("i")
            out.append("      (if (i32.eq (%s %s) (i32.const %d)) (then (return (i64.extend_i32_u %s))))"
                       % (LOAD[self.w], at, KEY, hit))
        out.append("      (local.set $i (i32.add (local.get $i) (i32.const %d)))" % self.u)
        if self.form == "mirrored":
            out.append("      (br_if $l (i32.%s (local.get $n) (local.get $i)))" % self.rel.replace("lt", "gt"))
        else:
            out.append("      (br_if $l (i32.%s (local.get $i) (local.get $n)))" % self.rel)
        out[-1] += ")"
        out += ["    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))"]
        return "\n".join(out)

    def answer(self, p, i, n):
        i, n = i & M32, n & M32
        while True:
            for k in range(self.u):
                at = p + (i + k) * self.w & M32
                if at + self.w > SIZE:
                    return "trap: out of bounds memory access"
                if at == AT:
                    return "i64:%d" % (i + k & M32)
            i = i + self.u & M32
            if not {"lt_s": s32(i) < s32(n), "lt_u": i < n, "ne": i != n}[self.rel]:
                return "i64:%d" % (i | 1 << 32)


def functions():
    fns = []
    for w, u in ((1, 1), (2, 1), (4, 1), (1, 2), (1, 4), (1, 16)):
        for rel in ("lt_s", "lt_u"):
            fns.append(Fn("%s%d%s" % (rel[-1], w, "x%d" % u if u > 1 else ""), w, u, rel))
    return fns + [Fn("sz1", 1, 1, "lt_s", "zero"),
                  Fn("sm1", 1, 1, "lt_s", "mirrored"), Fn("sm1x4", 1, 4, "lt_s", "mirrored"),
                  Fn("ne1", 1, 1, "ne"), Fn("ne1x4", 1, 4, "ne")]


def runs(f):
    """(p, i, n), v elements to a vector"""
    v = 16 // f.w
    key = lambda d: s32(AT - d * f.w)           # the key is element d
    if f.rel == "ne":
        out = [(key(v), 0, 3 * v), (key(8 + v), 8, 8 + v), (key(8 + v), 8, 9 + 2 * v - f.u)]
        # past the bound at the start, the loop goes round for it: 2^32 - 32
        # rounds, but the key is in the first forty
        return out + [(key(32 + v + 4), 32, 0)]
    out = [(key(v), 0, -5), (key(v), 0, v), (key(2 * v), 0, 2 * v), (key(v), 0, v + 1), (key(3 * v), 0, 200)]
    if f.form != "zero":
        out.append((key(v + f.u), f.u, f.u - 1))
    if f.rel == "lt_s":
        out += [(key(2 * v), 0, MIN), (SIZE - 40, 0, -1)]
        if f.form != "zero":
            out += [(key(-v), -2 * v, 5), (key(-3 * v), -4 * v, -v)]
    if f.u > 1:
        # across 2^31: a signed bound below the start, an unsigned one above;
        # and from the least number to the most, an unsigned bound below
        out += [(key(MIN - 32 + v), MIN - 32, MIN + 32), (key(MIN + 2 * v), MIN, -MIN - 1), (key(MIN + v), MIN, 5)]
    return [tuple(s32(x) for x in r) for r in out]


HEAD = """;; Searches for one element, sixteen bytes at a time (opt.c vs_match,
;; vs_match_unrolled, vs_emit).  The loop's test is at its bottom, so a bound
;; below the start ends it after a single round, and the vector loop's guard
;; has to find that out by the comparison the loop makes: a bound of -5 is
;; below a start of 0 for a signed one and four billion above it for an
;; unsigned one, and vectors looked at past the bound find what the loop
;; never reads, or run on to the memory's end.  Each function takes the
;; address of element 0, the first element to look at and the bound, and
;; answers the place it found the 7 at, the one there is, or with bit 32 the
;; place it ended at.  From test/gen_vec_search.py, which works out every
;; answer.
;;
;;   s1 s2 s4 u1 u2 u4
;;             elements of 1, 2 and 4 bytes, the test signed and unsigned
;;   *x2 *x4 *x16
;;             as many bytes looked at a round, as compilers unroll the loop
;;   sz1       from a constant 0
;;   sm1 sm1x4 the bound the test's first operand
;;   ne1 ne1x4 until the counter is the bound, all the way round if it must
;;   rows      a search in every other row of 40 bytes from p up to end: under
;;             an if in a loop that one value goes round as well, in which the
;;             search's ways out stay (vs_unmark); a number made of the places
;;             found
;;
;; stats -O2: vectorised=%d
;; flags: -O2 -fexact-trap
;;
"""


ROW = 40
ROWS = """
  (func (export "rows") (param $p i32) (param $end i32) (result i32) (local $i i32)
    (loop $o
      (if (i32.and (local.get $p) (i32.const 8))
        (then
          (local.set $i (i32.const 0))
          (block $hit
            (loop $l
              (br_if $hit (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const %d)))
              (br_if $l (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d)))))
          (i32.store (i32.const 0) (i32.add (i32.mul (i32.load (i32.const 0)) (i32.const 41)) (local.get $i)))))
      (br_if $o (i32.lt_u (local.tee $p (i32.add (local.get $p) (i32.const %d))) (local.get $end))))
    (i32.load (i32.const 0)))""" % (KEY, ROW, ROW)


def rows(p, end):
    n = 0
    for at in range(p, max(end, p + 1), ROW):
        if at & 8:
            n = n * 41 + (AT - at if at <= AT < at + ROW else ROW)
    return "i32:%d" % s32(n)


def main(path):
    fns = functions()
    lines = [";; run: %s %s => %s" % (f.name, " ".join(map(str, r)), f.answer(*r)) for f in fns for r in runs(f)]
    lines += [";; run: rows %d %d => %s" % (p, end, rows(p, end))
              for p, end in ((AT, AT), (AT + 8, AT), (AT - 37, AT + 1), (AT - 35, AT + 1), (AT - 97, AT + 40), (AT - 40, AT), (AT - 176, AT - 100))]
    with open(path, "w") as out:
        out.write(HEAD % (len(fns) + 1) + "\n".join(lines) + "\n(module\n  (memory 1)\n  (data (i32.const %d) \"\\%02x\")\n"
                  % (AT, KEY) + "\n".join(f.wat() for f in fns) + ROWS + ")\n")


if __name__ == "__main__":
    main(sys.argv[1])
