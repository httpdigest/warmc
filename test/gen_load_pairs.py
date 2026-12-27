"""test/cases_opt/load_pairs.wat: two loads of neighbouring places off one
index, made one ldp where the first stands (isel_ops.inc maybe_pair), with
something between them.  The second load is the index's last read, so its
result may get the index's register: what stands between and reads the index
must then keep the loads apart (pair_reads).  The module's header says what
each function is; every answer is worked out here, by running each function
as wasm does.

  python3 test/gen_load_pairs.py test/cases_opt/load_pairs.wat
"""
import sys

M32 = (1 << 32) - 1
M64 = (1 << 64) - 1
FILL = bytes((i * 37 + 11 ^ i >> 5) & 0xff for i in range(2048))
DONE = 4        # so many of the others are done with ahead of the two loads
OUT = 3000      # where a function leaves what it has besides its result


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


# an i32 operation: its answer
OPS = {
    "add": lambda a, b: a + b, "sub": lambda a, b: a - b, "xor": lambda a, b: a ^ b,
    "and": lambda a, b: a & b, "or": lambda a, b: a | b, "mul": lambda a, b: a * b,
    "shl": lambda a, b: a << (b & 31), "shr_u": lambda a, b: a >> (b & 31),
}


class Fn:
    """x, y -> the second of two loads, of w bytes at x + o1 and x + o2; what
    the first one read, the values made between the two and a hash of n others
    go to OUT.

    early: values made ahead of those others, (name, op, a, b), f one that
    becomes part of its reader;
    between: made between the two loads;
    after: made after them.  An operand is a name or a constant."""

    def __init__(self, name, w, n, early, between, after=(), o1=0, o2=None):
        self.name, self.w, self.n = name, w, n
        self.early, self.between, self.after = early, between, after
        self.o1, self.o2 = o1, o1 + w if o2 is None else o2

    # ---- as wasm ----------------------------------------------------------
    def wat(self, slot):
        t = "i64" if self.w == 8 else "i32"

        def opd(a):
            return "(i32.const %d)" % a if isinstance(a, int) else "(local.get $%s)" % a

        def made(vals):
            return ["(local.set $%s (i32.%s %s %s))" % (d, op, opd(a), opd(b)) for d, op, a, b in vals]

        def hashed(i):
            # read twice, so that the values made early are the cheapest to spill
            return ("(local.set $s (i64.add (i64.mul (i64.xor (local.get $s) (local.get $r%d))"
                    " (i64.const 31)) (local.get $r%d)))" % (i, i))

        out = ["  (func $%s (param $x i32) (param $y i32) (result %s)" % (self.name, t),
               "    (local $a %s) (local $b %s) (local $s i64)" % (t, t)
               + "".join(" (local $%s i32)" % v[0] for v in self.early + self.between + list(self.after)),
               "   " + "".join(" (local $r%d i64)" % i for i in range(self.n))]
        body = ["(local.set $x (i32.and (local.get $x) (i32.const 0x3f8)))"]
        body += made(self.early)
        body += ["(local.set $r%d (i64.load offset=%d (local.get $x)))" % (i, 96 + 16 * i) for i in range(self.n)]
        body += [hashed(i) for i in range(DONE)]
        # the second load's address, made ahead of the pair; the store at y
        # may be where it loads from, so it is no answer to that load
        body += ["(i32.store offset=%d (local.get $x) (local.get $y))" % self.o2,
                 "(i32.store offset=2048 (i32.and (local.get $y) (i32.const 0xffc)) (local.get $y))"]
        body += ["(local.set $a (%s.load offset=%d (local.get $x)))" % (t, self.o1)]
        body += made(self.between)
        body += ["(local.set $b (%s.load offset=%d (local.get $x)))" % (t, self.o2)]
        body += made(self.after)
        body += ["(%s.store (i32.const %d) (local.get $a))" % (t, OUT)]
        body += ["(i32.store (i32.const %d) (local.get $%s))" % (OUT + 8 + 4 * k, v[0])
                 for k, v in enumerate(self.between + list(self.after))]
        body += [hashed(i) for i in range(DONE, self.n)]
        body += ["(i64.store (i32.const %d) (local.get $s))" % (OUT + 24)]
        out += ["    " + b for b in body] + ["    (local.get $b))"]
        out += ["  (func (export \"%s\") (param $x i32) (param $y i32) (result i64)" % self.name,
                "    (call $all %s))" % (
                    ("%s" if self.w == 8 else "(i64.extend_i32_u %s)")
                    % "(call_indirect (type $t%d) (local.get $x) (local.get $y) (i32.const %d))"
                    % (self.w, slot))]
        return "\n".join(out)

    # ---- and here ----------------------------------------------------------
    def answer(self, x, y):
        mem = bytearray(FILL) + bytearray(8192 - len(FILL))
        x &= 0x3f8
        y &= M32
        v = {"x": x, "y": y}

        def made(vals):
            for d, op, a, b in vals:
                g = [k if isinstance(k, int) else v[k] for k in (a, b)]
                v[d] = OPS[op](*g) & M32

        def load(at, w):
            return int.from_bytes(mem[at:at + w], "little")

        def store(at, x, w):
            mem[at:at + w] = x.to_bytes(w, "little")

        made(self.early)
        others = [load(x + 96 + 16 * i, 8) for i in range(self.n)]
        store(x + self.o2, y, 4)
        store(2048 + (y & 0xffc), y, 4)
        v["a"] = load(x + self.o1, self.w)
        made(self.between)
        b = load(x + self.o2, self.w)
        made(self.after)
        store(OUT, v["a"], self.w)
        for k, d in enumerate(self.between + list(self.after)):
            store(OUT + 8 + 4 * k, v[d[0]], 4)
        s = 0
        for r in others:
            s = (s ^ r) * 31 + r & M64
        store(OUT + 24, s, 8)
        for k in range(4):
            b = b * 31 + load(OUT + 8 * k, 8) & M64
        return "i64:%d" % s64(b)


Y = [("z", "add", "y", 1)]                  # y is wanted after the loads too
N = 18                                      # more than there are registers for

FNS = [
    # recomputed from x between the loads
    Fn("add", 4, N, [("v", "add", "x", 16)], [("t", "add", "v", "y")]),
    Fn("sub", 4, N, [("v", "sub", "x", 32)], [("t", "mul", "v", "y")]),
    Fn("and", 4, N, [("v", "and", "x", 0x1f0)], [("t", "mul", "v", "y")]),
    Fn("or", 4, N, [("v", "or", "x", 0xc00)], [("t", "mul", "v", "y")]),
    Fn("xor", 4, N, [("v", "xor", "x", 0xff0)], [("t", "mul", "v", "y")]),
    Fn("shl", 4, N, [("v", "shl", "x", 5)], [("t", "mul", "v", "y")]),
    Fn("shr", 4, N, [("v", "shr_u", "x", 3)], [("t", "mul", "v", "y")]),
    Fn("add64", 8, N, [("v", "add", "x", 16)], [("t", "add", "v", "y")]),
    Fn("down", 4, N, [("v", "add", "x", 16)], [("t", "add", "v", "y")], o1=12, o2=8),
    Fn("down64", 8, N, [("v", "add", "x", 16)], [("t", "add", "v", "y")], o1=24, o2=16),
    Fn("first", 4, N, [("v", "sub", "x", "y")], [("t", "mul", "v", "y")], Y),
    Fn("second", 4, N, [("v", "sub", "y", "x")], [("t", "mul", "v", "y")], Y),
    Fn("rhs", 4, N, [("v", "add", "x", 16)], [("t", "sub", "y", "v")]),
    Fn("late", 4, N, [("v", "add", "x", 16)], [("u", "mul", "y", "y"), ("t", "xor", "u", "v")]),
    Fn("both", 4, N, [("v", "add", "x", 16), ("w", "sub", "x", 32)], [("t", "mul", "v", "w")]),
    Fn("shifted", 4, N, [("v", "add", "x", 16), ("f", "shl", "v", 3)], [("t", "add", "y", "f")]),
    # x read there, by an instruction and by a shift ahead made part of one
    Fn("direct", 4, N, [], [("t", "mul", "x", "y")]),
    Fn("folded", 4, N, [("f", "shl", "x", 3)], [("t", "add", "y", "f")]),
    # one ldp
    Fn("p_none", 4, N, [], []),
    Fn("p_other", 4, N, [], [("t", "mul", "y", "y")]),
    Fn("p_far", 4, N, [("v", "add", "y", 16)], [("t", "mul", "v", "y")], Y),
    Fn("p_far64", 8, N, [("v", "add", "y", 16)], [("t", "mul", "v", "y")], Y),
    Fn("p_live", 4, N, [("v", "add", "x", 16)], [("t", "mul", "v", "y")], [("z", "add", "x", "y")]),
    Fn("p_live64", 8, N, [("v", "add", "x", 16)], [("t", "mul", "v", "y")], [("z", "add", "x", "y")]),
]


def module(fns):
    out = ["(module",
           "  (type $t4 (func (param i32 i32) (result i32)))",
           "  (type $t8 (func (param i32 i32) (result i64)))",
           "  ;; the table is anybody's to change: what is called through it is not",
           "  ;; made part of its caller",
           "  (table (export \"table\") funcref (elem %s))" % " ".join("$" + f.name for f in fns),
           "  (memory 1)",
           "  (data (i32.const 0) \"%s\")" % "".join("\\%02x" % b for b in FILL),
           "  ;; b, and what a function left at OUT",
           "  (func $all (param $b i64) (result i64) (local $i i32)",
           "    (loop $l",
           "      (local.set $b (i64.add (i64.mul (local.get $b) (i64.const 31)) (i64.load offset=%d (local.get $i))))" % OUT,
           "      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 32))))",
           "    (local.get $b))"]
    return "\n".join(out + [f.wat(k) for k, f in enumerate(fns)]) + ")\n"


HEADER = """\
;; Two loads of neighbouring places off one index are one ldp, made where the
;; first stands (isel_ops.inc maybe_pair): what stands between them runs after
;; both.  The second load is the index's last read and its value is returned,
;; so it gets the index's register, and an instruction between the two that
;; reads the index has to keep them apart (pair_reads) -- as does one that
;; reads a value which is spilled and made again from the index at the read
;; (regalloc.inc mark_recompute): behind an ldp it would be made from what the
;; second load read.  From test/gen_load_pairs.py, which works out every
;; answer.
;;
;;   add sub and or xor shl shr
;;               v, made from the index x ahead of more values than there are
;;               registers for, and read between the loads alone
;;   add64 down down64
;;               loads of 64 bits, and the second load below the first
;;   first second
;;               v made from x and y, either way round
;;   rhs late both shifted
;;               v the reader's second operand, the second instruction's
;;               between the two, two such values, and one whose shift,
;;               made ahead, is part of the instruction that reads it
;;   direct folded
;;               x itself read between, and by such a shift
;;   p_*         one ldp: nothing between the loads, an instruction that
;;               reads neither x nor v, v made from another value, and v made
;;               from x that is read after the loads, which keeps its register
;;
;; stats -O1 a64: ldpairs=%d recomputes=%d
;;""" % (sum(f.name.startswith("p_") for f in FNS), sum(v[0] != "f" for f in FNS for v in f.early))


def main():
    runs = [";; run: %s %d %d => %s" % (f.name, x, y, f.answer(x, y))
            for f in FNS for x, y in ((16, 3), (0x3f8, -77))]
    with open(sys.argv[1], "w") as fh:
        fh.write("\n".join([HEADER] + runs) + "\n" + module(FNS))


if __name__ == "__main__":
    main()
