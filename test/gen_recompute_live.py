"""test/cases_opt/recompute_live.wat: a spilled value made again, at each of its
reads, of registers that hold what it is made of (regalloc.inc
mark_recompute), after loops that write those registers.  The module's header
says what each function is; every answer is worked out here.

  python3 test/gen_recompute_live.py test/cases_opt/recompute_live.wat
"""
import sys

M64 = (1 << 64) - 1


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


def g(name):
    return "(local.get $%s)" % name


# x made of o and, where of two registers, of v0, which is live everywhere
FORMS = {
    "const": ("(i64.xor %s (i64.const 4080))" % g("o"), lambda o, v0: o ^ 4080),
    "first": ("(i64.add %s %s)" % (g("o"), g("v0")), lambda o, v0: o + v0),
    "second": ("(i64.sub %s %s)" % (g("v0"), g("o")), lambda o, v0: v0 - o),
}


class Wat:
    def __init__(self, name, groups):
        self.out = ["  (func (export \"%s\") (param $p i64) (param $m i64) (param $n i64) (result i64)" % name,
                    "    (local $s i64) (local $o i64) (local $x i64)"]
        self.out += ["    " + " ".join("(local $%s%d i64)" % (c, i) for i in range(n)) for c, n in groups]
        self.row = []

    def line(self, text):
        self.flush()
        self.out.append("    " + text)

    def set(self, name, value):
        """an assignment, three to a line"""
        self.row.append("(local.set $%s %s)" % (name, value))
        if len(self.row) == 3:
            self.flush()

    def flush(self):
        if self.row:
            self.out.append("    " + " ".join(self.row))
        self.row = []

    def mix(self, name):
        self.set("s", "(i64.xor (i64.mul %s (i64.const 3)) %s)" % (g("s"), g(name)))

    def end(self, nv):
        for i in range(nv):
            self.set("s", "(i64.add (i64.mul %s (i64.const 7)) %s)" % (g("s"), g("v%d" % i)))
        self.line(g("s") + ")")
        return self.out


def mix(s, a):
    return (s * 3 & M64) ^ a


def end(s, v):
    for a in v:
        s = s * 7 + a & M64
    return "i64:%d" % s64(s)


class Latch:
    """The head of a loop reads nz short values, which its latches make anew,
    and then makes o, in one of their registers, and x of it; one arm reads o
    and goes round, the other has more values at once than there are registers
    and leaves the loop, where x is read, o not (live: o as well)."""
    NV, NZ, READS, USES = 15, 3, 5, 1
    CALLS = ((5, 0, 1), (5, 2, 1), (5, 4, 2), (-7, 0x2c, 6))

    def __init__(self, name, form, live=False, nt=3):
        self.name, self.form, self.live, self.nt = name, form, live, nt

    def wat(self):
        nv, nz, nt = self.NV, self.NZ, self.nt
        w = Wat(self.name, (("v", nv), ("z", nz), ("u", (nz + 1) // 2), ("t", nt)))
        for i in range(nv):
            w.set("v%d" % i, "(i64.mul (local.get $p) (i64.const %d))" % (2 * i + 3))
        for i in range(nz):
            w.set("z%d" % i, "(i64.add (local.get $p) (i64.const %d))" % i)
        w.line("(loop $l")
        for i in range(nz):
            w.set("s", "(i64.add (i64.mul (local.get $s) (i64.const 5)) (local.get $z%d))" % i)
        for i in range(nv):
            w.mix("v%d" % i)
        w.set("o", "(i64.mul (local.get $s) (i64.const 11))")
        w.set("x", FORMS[self.form][0])

        def again(tail):
            for i in range((nz + 1) // 2):
                w.set("u%d" % i, "(i64.add (local.get $v%d) (local.get $n))" % i)
            for i in range(nz):
                w.set("z%d" % i, "(local.get $u%d)" % (i // 2))
            w.line("(br_if $l (i64.ne (local.tee $n (i64.sub (local.get $n) (i64.const 1))) (i64.const 0)))" + tail)

        w.line("(if (i32.wrap_i64 (i64.and (i64.shr_u (local.get $m) (local.get $n)) (i64.const 1))) (then")
        for _ in range(self.USES):
            w.mix("o")
        again(")")
        w.line("(else")
        for i in range(nt):
            w.set("t%d" % i, "(i64.mul (local.get $s) (i64.const %d))" % (i + 2))
        for r in range(self.READS):
            for i in range(nv):
                w.mix("v%d" % ((i * 7 + r) % nv))
        for i in range(nt):
            w.set("s", "(i64.add (local.get $s) (local.get $t%d))" % i)
        again("")
        w.set("s", "(i64.mul (local.get $s) (local.get $x))")
        if self.live:
            w.mix("o")
        w.line(")))")
        return w.end(nv)

    def answer(self, p, m, n):
        v = [p * (2 * i + 3) & M64 for i in range(self.NV)]
        z = [p + i & M64 for i in range(self.NZ)]
        s = 0
        while True:
            for a in z:
                s = s * 5 + a & M64
            for a in v:
                s = mix(s, a)
            o = s * 11 & M64
            x = FORMS[self.form][1](o, v[0]) & M64
            arm = m >> n & 1
            if arm:
                for _ in range(self.USES):
                    s = mix(s, o)
            else:
                t = [s * (i + 2) & M64 for i in range(self.nt)]
                for r in range(self.READS):
                    for i in range(self.NV):
                        s = mix(s, v[(i * 7 + r) % self.NV])
                s = s + sum(t) & M64
            z = [v[i // 2] + n & M64 for i in range(self.NZ)]
            n -= 1
            if n:
                continue
            if not arm:
                s = s * x & M64
                if self.live:
                    s = mix(s, o)
            return end(s, v)


class Lent:
    """o and x of it made ahead of a branch: one way reads o, often; the
    other's loop reads nv values, more than there are registers, one of them
    in o's, which nothing in the loop reads; behind it x is read, o not (live:
    o as well)."""
    NV, NT, READS, USES, INNER = 16, 8, 1, 19, 15
    CALLS = ((5, 0, 1), (5, 1, 1), (-7, 0, 6))

    def __init__(self, name, form, live=False):
        self.name, self.form, self.live = name, form, live

    def wat(self):
        w = Wat(self.name, (("v", self.NV), ("t", self.NT)))
        for i in range(self.NV):
            w.set("v%d" % i, "(i64.mul (local.get $p) (i64.const %d))" % (2 * i + 3))
        w.set("o", "(i64.mul (local.get $p) (i64.const 1000003))")
        w.set("x", FORMS[self.form][0])
        w.line("(if (i32.wrap_i64 (local.get $m)) (then")
        for _ in range(self.USES):
            w.mix("o")
        w.line(") (else (loop $l")
        for i in range(self.NT):
            w.set("t%d" % i, "(i64.mul (local.get $s) (i64.const %d))" % (i + 2))
        for r in range(self.READS):
            for i in range(self.INNER):
                w.mix("v%d" % i)
        for i in range(self.NT):
            w.set("s", "(i64.add (local.get $s) (local.get $t%d))" % i)
        w.line("(br_if $l (i64.ne (local.tee $n (i64.sub (local.get $n) (i64.const 1))) (i64.const 0))))")
        w.set("s", "(i64.mul (local.get $s) (local.get $x))")
        if self.live:
            w.mix("o")
        w.line("))")
        return w.end(self.NV)

    def answer(self, p, m, n):
        v = [p * (2 * i + 3) & M64 for i in range(self.NV)]
        o = p * 1000003 & M64
        x = FORMS[self.form][1](o, v[0]) & M64
        s = 0
        if m:
            for _ in range(self.USES):
                s = mix(s, o)
        else:
            for _ in range(n):
                t = [s * (i + 2) & M64 for i in range(self.NT)]
                for r in range(self.READS):
                    for i in range(self.INNER):
                        s = mix(s, v[i])
                s = s + sum(t) & M64
            s = s * x & M64
            if self.live:
                s = mix(s, o)
        return end(s, v)


FNS = [c("%s_%s" % (n, f), f) for n, c in (("latch", Latch), ("lent", Lent)) for f in FORMS]
FNS += [Latch("latch_live", "const", live=True, nt=8), Lent("lent_live", "first", live=True)]

HEAD = """\
;; A value left without a register, which is one cheap operation of others
;; that have one, is made again at each of its reads (regalloc.inc
;; mark_recompute): only where what it is made of is live there.  In a
;; function without live ranges -- one with too many of them, RANGE_BUDGET,
;; or any under WARMC_NO_HOLES -- a value's span may cover a read on a way on
;; which the value is dead, and its register then holds something else.
;; $latch_*: x is read behind a loop whose latch makes the moves of its way
;; round ahead of its branch, o read only in the loop's other arm, laid out
;; behind that; one of the moves writes o's register.  $lent_*: o's register
;; is lent to a value the loop ahead of x's read reads, and nothing loads a
;; dead o back.  x is o and a constant (*_const), or o and v0, o its first
;; register (*_first) or its second (*_second).  $latch_live, $lent_live
;; read o behind x as well: x is made again there where ranges tell, and
;; loaded where they do not.
;;
;; flags: WARMC_NO_HOLES=1 -O1
;; flags: WARMC_NO_HOLES=1 -O2
;; flags: WARMC_NO_HOLES=1 -O3
;; stats -O2 a64: recomputes=2 latch_hoists=8 vacates=1
;; stats WARMC_NO_HOLES=1 -O2 a64: recomputes=0 latch_hoists=7 vacates=4
"""


def main():
    out = [HEAD.rstrip("\n")]
    for f in FNS:
        out += [";; run: %s %s => %s" % (f.name, " ".join(map(str, c)), f.answer(*c)) for c in f.CALLS]
    out.append("(module")
    for f in FNS:
        out += f.wat()
    out[-1] += ")"
    text = "\n".join(out) + "\n"
    if len(sys.argv) > 1:
        open(sys.argv[1], "w").write(text)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
