"""test/cases_opt/vec_ways.wat: vectorised loops that read and write elements
two by two, a[2i] and a[2i + 1] (opt.c vectorize_one's interleaved groups),
beside arrays of one element a round.  The module's header says what each
function is; every answer is worked out here, by running each loop as wasm
does.

  python3 test/gen_vec_ways.py test/cases_opt/vec_ways.wat
"""
import itertools
import re
import struct
import sys

M64 = (1 << 64) - 1
FNV = 1099511628211
SIZE = 1 << 15

# lanes: type, bytes, load, store, struct's letter, a compare's suffix
LANES = {
    "b": ("i32", 1, "i32.load8_u", "i32.store8", "B", "_u"),
    "h": ("i32", 2, "i32.load16_s", "i32.store16", "h", "_s"),
    "w": ("i32", 4, "i32.load", "i32.store", "i", "_s"),
    "l": ("i64", 8, "i64.load", "i64.store", "q", "_s"),
    "f": ("f32", 4, "f32.load", "f32.store", "f", ""),
    "d": ("f64", 8, "f64.load", "f64.store", "d", ""),
}
# each lane type's 1024 elements lie here: 512 numbers, none in 128 neighbours
# twice, and as many zeros
AT = {"b": 1024, "h": 2048, "w": 4096, "l": 8192, "f": 16384, "d": 24576}
COUNT = 512
# what the arrays d, e and g are: those elements from here on
OUT = {"d": 256, "e": 352, "g": 448}
MIXED, ZEROS = (0, 256, 90), (0, 600, 90)


def value(j):
    return j * 37 + 11 & 127


class Fn:
    """n rounds of `body` for i = 0, 1 ... or down to 0, on lanes of one type.
    a is the array at p, whose elements a0 a1 ... of a round are its `per`
    ones; b the one at q; d, e and g lie where OUT says.  They have `k` a
    round, b being b0 where that is 1.  A statement is VAR=ELEM, ELEM=VAR,
    ELEM=NUMBER, or `if VAR>NUMBER {...}`, `unless` for the opposite branch"""

    def __init__(self, name, lane, body, k=1, per=2, down=False, runs=((0, 0, 45),)):
        self.name, self.lane, self.body, self.k, self.per = name, lane, parse(body), k, per
        self.down, self.runs = down, runs

    def count(self, arr):
        return self.per * self.k if arr == "a" else self.k

    # ---- as wasm ----------------------------------------------------------
    def wat(self):
        t, w, load, store, _, sfx = LANES[self.lane]

        def at(e):
            arr, c = e[0], int(e[1:] or 0)
            n = self.count(arr) * w
            base = {"a": "(local.get $p)", "b": "(local.get $q)"}.get(arr) or \
                "(i32.const %d)" % (AT[self.lane] + OUT[arr] * w)
            i = "(i32.shl (local.get $i) (i32.const %d))" % (n.bit_length() - 1) if n > 1 else "(local.get $i)"
            return "%s(i32.add %s %s)" % ("offset=%d " % (c * w) if c else "", base, i)

        def val(v):
            return "(%s.const %s)" % (t, v) if re.match(r"-?\d", v) else "(local.get $%s)" % v

        def stmts(ss, ind):
            out = []
            for s in ss:
                if s[0] in ("if", "unless"):
                    c = "(%s.%s%s %s %s)" % (t, {">": "gt", "<": "lt"}[s[2]], sfx, val(s[1]), val(s[3]))
                    inner = stmts(s[4], ind + "  ")
                    if s[0] == "if":
                        out += ["%s(if %s (then" % (ind, c)] + inner
                        out[-1] += "))"
                    else:
                        out += ["%s(block $no (br_if $no %s)" % (ind, c)] + inner
                        out[-1] += ")"
                elif s[0] in "xyzw":
                    out.append("%s(local.set $%s (%s %s))" % (ind, s[0], load, at(s[1])))
                else:
                    out.append("%s(%s %s %s)" % (ind, store, at(s[0]), val(s[1])))
            return out

        out = ["  (func (export \"%s\") (param $p i32) (param $q i32) (param $n i32) (result i64)" % self.name,
               "    (local $i i32)%s" % "".join(" (local $%s %s)" % (v, t) for v in "xyzw"),
               "    (local.set $p (i32.add (i32.const %d) (i32.mul (local.get $p) (i32.const %d))))" % (AT[self.lane], w),
               "    (local.set $q (i32.add (i32.const %d) (i32.mul (local.get $q) (i32.const %d))))" % (AT[self.lane], w)]
        if self.down:
            out += ["    (local.set $i (i32.sub (local.get $n) (i32.const 1)))", "    (loop $l"] + stmts(self.body, "      ")
            out.append("      (br_if $l (i32.ge_s (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (i32.const 0))))")
        else:
            out += ["    (loop $l"] + stmts(self.body, "      ")
            out.append("      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))")
        return "\n".join(out + ["    (call $hash))"])

    # ---- and here ----------------------------------------------------------
    def answer(self, p, q, n):
        _, w, _, _, code, _ = LANES[self.lane]
        mem = bytearray(FILL)
        base = {"a": p, "b": q, **OUT}
        for i in reversed(range(n)) if self.down else range(n):
            var = {}

            def at(e):
                return AT[self.lane] + (base[e[0]] + i * self.count(e[0]) + int(e[1:] or 0)) * w

            def val(v):
                return var[v] if v in var else int(v)

            def run(ss):
                for s in ss:
                    if s[0] in ("if", "unless"):
                        x, y = val(s[1]), val(s[3])
                        if (x > y if s[2] == ">" else x < y) == (s[0] == "if"):
                            run(s[4])
                    elif s[0] in "xyzw":
                        var[s[0]] = struct.unpack_from("<" + code, mem, at(s[1]))[0]
                    else:
                        struct.pack_into("<" + code, mem, at(s[0]), val(s[1]))
            run(self.body)
        h = 0
        for at in range(0, SIZE, 8):
            h = (h ^ int.from_bytes(mem[at:at + 8], "little")) * FNV & M64
            h ^= h >> 29
        return "i64:%d" % (h - (1 << 64) if h >> 63 else h)


def parse(text):
    """a body: (VAR, ELEM), (ELEM, VAR or NUMBER), (if or unless, VAR, < or >, VAR or NUMBER, [statements])"""
    toks = re.findall(r"if|unless|[{}]|[a-z]\d*|-?\d+|[<>]", text)

    def block(j):
        out = []
        while j < len(toks) and toks[j] != "}":
            if toks[j] in ("if", "unless"):
                inner, end = block(j + 5)
                out.append((*toks[j:j + 4], inner))
                j = end + 1
            else:
                out.append((toks[j], toks[j + 1]))
                j += 2
        return out, j
    return block(0)[0]


def filled():
    mem = bytearray(SIZE)
    for j in range(COUNT):
        for c, at in AT.items():
            struct.pack_into("<" + LANES[c][4], mem, at + j * LANES[c][1], value(j))
    return bytes(mem)


FILL = filled()


def functions():
    out = []

    def fn(*a, **k):
        out.append(Fn(*a, **k))

    # a round's two loads and two stores of a pair in every order; d is
    # stored after the stores, so that no load can take what they stored
    # for what it reads
    part = {"0": "x=a0", "1": "y=a1", "s": "a0=5", "t": "a1=6"}
    for order in itertools.permutations("01st"):
        body = [part[c] for c in order]
        body.insert(max(order.index("s"), order.index("t")) + 1, "d0=9")
        fn("o" + "".join(order), "w", "; ".join(body + ["e0=x", "g0=y"]))
    late = "x=a0; a0=5; a1=6; d0=x; y=a1; e0=y"
    for c in LANES:
        if c != "w":
            fn("late_" + c, c, late)
    fn("late_dn", "w", late, down=True)
    fn("late_dn_b", "b", late, down=True)
    # two pairs a round, each of the four elements read late, and none
    store4 = "a0=5; a1=6; a2=5; a3=6"
    for c in range(4):
        body = ["%s=a%d" % (v, j) for j, v in enumerate("xyzw") if j != c]
        fn("two%d" % c, "w", "; ".join(body + [store4, "g0=9; g1=9; %s=a%d" % ("xyzw"[c], c), "d0=x; d1=z; e0=y; e1=w"]), k=2)
    fn("two", "w", "x=a0; y=a1; z=a2; w=a3; %s; d0=x; d1=z; e0=y; e1=w" % store4, k=2)

    # pairs stored on a condition, which holds for some of b, or for none
    # or all of it
    both = (MIXED, ZEROS)
    for c in LANES:
        fn("if_" + c, c, "x=b0; if x>63 {a0=x a1=9}", runs=both)
        fn("un_" + c, c, "x=b0; unless x>63 {a0=x a1=9}", runs=both)
    for c in "wb":
        fn("if_dn_" + c, c, "x=b0; if x>63 {a0=x a1=9}", down=True, runs=both)
    fn("if_swap", "w", "x=b0; if x>63 {a1=x a0=9}", runs=both)
    # each way on a condition of its own, or one of them on none
    fn("own", "w", "x=b0; y=e0; if x>63 {a0=x} if y<96 {a1=y}", runs=both)
    fn("own_un", "h", "x=b0; y=e0; unless x>63 {a0=x} unless y<32 {a1=9}", runs=both)
    fn("half0", "w", "x=b0; a1=x; if x>63 {a0=x}", runs=both)
    fn("half1", "w", "x=b0; a0=x; if x>63 {a1=x}", runs=both)
    # of what the pair holds: put in order, or changed over where b says
    for c in LANES:
        fn("sort_" + c, c, "x=a0; y=a1; z=b0; e0=z; if x>y {a0=y a1=x}", runs=(MIXED,))
    fn("turn", "l", "x=b0; y=a0; z=a1; unless x>63 {a0=z a1=y}", runs=both)
    # two pairs a round, and what is no pair
    fn("if_two", "w", "x=b0; y=b1; if x>63 {a0=x a1=x} if y>63 {a2=y a3=y}", k=2, runs=((0, 256, 45), (0, 600, 45)))
    fn("one", "w", "x=b0; if x>63 {a0=x}", per=1, runs=both)
    fn("one_two", "h", "x=b0; y=b1; if x>63 {a0=x} if y>63 {a1=y}", k=2, per=1, runs=((0, 256, 45), (0, 600, 45)))
    fn("one_four", "l", "x=b0; y=b1; z=b2; w=b3; if x>63 {a0=x} if y>63 {a1=y} if z>63 {a2=z} if w>63 {a3=w}", k=4, per=1,
       runs=((0, 256, 22), (0, 600, 22)))
    return out


HEAD = """;; Vectorised loops over elements two by two, a[2i] and a[2i + 1], beside
;; arrays of one element a round (opt.c vectorize_one).  Each function is n
;; rounds with a at element p and b at element q of its type's numbers, and
;; answers with a hash of the memory.  From test/gen_vec_ways.py, which works
;; out every answer.
;;
;;   o*        a pair's two loads, 0 and 1, and its two stores, s and t, in
;;             every order.  The vectors are all loaded before any is
;;             stored, which is right only if each way is, not the first
;;             alone: o0st1 reads a[2i + 1] after it was stored
;;   late_*    o0st1 for each type of lane, and downwards
;;   two*      two pairs a round, one element of the four read late, and none
;;   if_* un_* a pair stored where an element of b is above 63, or is not: for
;;             some elements, and for none or all of them.  Where nothing is
;;             stored both ways keep what they had, each its own
;;   own*      each way on a condition of its own; half*, one of them on none
;;   sort_* turn
;;             the pair put in order, or changed over where b says
;;   if_two one one_two one_four
;;             two pairs a round; one element, two and four that are no pairs,
;;             the four in two vectors
;;
;; stats -O2: vectorised=%(VEC)s
;; flags: -O2 -fexact-trap
;;
"""


def main(path):
    fns = functions()
    lines = [";; run: %s %s => %s" % (f.name, " ".join(map(str, r)), f.answer(*r)) for f in fns for r in f.runs]
    fill = "".join("      (%s (i32.add (i32.const %d) (i32.shl (local.get $j) (i32.const %d))) %s)\n" % (
        LANES[c][3], at, LANES[c][1].bit_length() - 1,
        {"i32": "%s", "i64": "(i64.extend_i32_u %s)", "f32": "(f32.convert_i32_u %s)", "f64": "(f64.convert_i32_u %s)"}
        [LANES[c][0]] % "(local.get $v)") for c, at in AT.items())
    helpers = """  (memory 1)
  (func $fill (local $j i32) (local $v i32)
    (loop $l
      (local.set $v (i32.and (i32.add (i32.mul (local.get $j) (i32.const 37)) (i32.const 11)) (i32.const 127)))
%s      (br_if $l (i32.lt_u (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const %d)))))
  (start $fill)
  (func $hash (result i64) (local $i i32) (local $h i64)
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (local.get $i))) (i64.const %d)))
      (local.set $h (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const %d))))
    (local.get $h))
""" % (fill, COUNT, FNV, SIZE)
    vec = sys.argv[2] if len(sys.argv) > 2 else "0"
    with open(path, "w") as fh:
        fh.write(HEAD % {"VEC": vec} + "\n".join(lines) + "\n(module\n" + helpers + "\n".join(f.wat() for f in fns) + ")\n")


if __name__ == "__main__":
    main(sys.argv[1])
