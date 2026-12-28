"""test/cases_opt/vec_arrays.wat: vectorised loops over arrays (opt.c
vectorize_one, v_elem_index, I_ELEM_PTR) and loops whose loads run ahead of
their stores (v_loads_lead).  The module's header says what each function is;
every answer is worked out here, by running each loop as wasm does.

  python3 test/gen_vec_arrays.py test/cases_opt/vec_arrays.wat
"""
import random
import struct
import sys

M32, M64 = (1 << 32) - 1, (1 << 64) - 1
FNV = 1099511628211
OOB = "trap: out of bounds array access"
NULL = "trap: null reference"
MEM = "trap: out of bounds memory access"
PAGE = 65536

# storage type: its bytes, the type of its values, what a load is called
TYPES = {"i8": (1, "i32"), "i16": (2, "i32"), "i32": (4, "i32"), "i64": (8, "i64"),
         "f32": (4, "f32"), "f64": (8, "f64")}
NONE, SAME = -1, -2     # an array's length: no array; the one before it again


class Trap(Exception):
    pass


def s32(v):
    v &= M32
    return v - (1 << 32) if v >> 31 else v


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


def fit(vt, v):
    """v as a value of type vt: an integer mod 2^32 or 2^64, or a float"""
    if vt == "i32":
        return v & M32
    if vt == "i64":
        return v & M64
    return struct.unpack("<f", struct.pack("<f", v))[0] if vt == "f32" else float(v)


def bits(st, v):
    """what an element of storage type st holding v looks like, unsigned"""
    if st == "f32":
        return struct.unpack("<I", struct.pack("<f", v))[0]
    if st == "f64":
        return struct.unpack("<Q", struct.pack("<d", v))[0]
    return v & (1 << 8 * TYPES[st][0]) - 1


def first(st, j, seed):
    """element j of a new array"""
    x = (j * j * 37 + j * 0x9E3779B1 + seed * 0x01000193) & M32
    if st in ("f32", "f64"):
        return float((x >> 20) - 2048)
    if st == "i64":
        return x * 0x100000001B3 & M64
    return bits(st, x >> 7)


def konst(vt, v):
    return "(%s.const %s)" % (vt, s32(v) if vt == "i32" else s64(v) if vt == "i64" else repr(float(v)))


INT = {"add": lambda a, b: a + b, "sub": lambda a, b: a - b, "mul": lambda a, b: a * b,
       "and": lambda a, b: a & b, "or": lambda a, b: a | b, "xor": lambda a, b: a ^ b}
CMP = {"eq": lambda a, b: a == b, "ne": lambda a, b: a != b, "lt": lambda a, b: a < b,
       "gt": lambda a, b: a > b, "le": lambda a, b: a <= b, "ge": lambda a, b: a >= b}


class Loop:
    """n rounds of a loop from i = i0, up or down by `by`: st is the arrays'
    storage type, or one for each by its name; body a list of

      ("set", A, step, off, e)    A[i * step + off] = e
      ("sum", op, e)              s = s op e
      ("if", c, body)
      ("store", step, off, e)     to linear memory, at i * step + off
      ("let", e)                  x = e

    and e one of

      ("get", A, step, off[, "s"])   an element; the narrow ones unsigned, or signed
      ("k", v)  ("i",)  ("s",)  ("x",)  ("load", step, off)
      (op, e, e)                  an operation, or a comparison of the values
      ("sel", c, e, e)

    of arrays a, b and c, whose lengths a run gives: (i0, n, la, lb, lc[, p]).
    An index off may be a pair, (off, "p"): the argument p on top of it.
    test: where the counter is tested against the end: at the "top" as a for
    loop does, or at the "bottom", behind the first round, or there for being
    any other number, "ne", or as a number without a sign, "low", which counting
    down is past 0; "seen": at the bottom, and each round tests the index of
    every element first, of a, b and c, and leaves the loop for one out of
    bounds; wide: the counter an i64, wrapped to index; known: the module knows
    its one run, and with it what is in bounds"""

    def __init__(self, name, st, body, runs, down=False, by=1, test="top", wide=False, known=False):
        self.name, self.body, self.runs = name, body, runs
        self.st = st if isinstance(st, dict) else dict.fromkeys("abc", st)
        self.vt = TYPES[self.st["a"]][1]
        self.down, self.by, self.test, self.wide = down, by, test, wide
        text = repr(body)
        self.arrays = [x for x in "abc" if "'%s'" % x in text]
        self.known = known
        self.p = "'p'" in text
        self.mem = "'store'" in text
        self.seen = sorted(self.places(body), key=str) if test == "seen" else []

    def places(self, e):
        """the elements the rounds read or write whatever they find"""
        if not isinstance(e, (list, tuple)) or not e or e[0] == "if":
            return set()
        return set().union(*map(self.places, e), {(e[1], e[2], e[3])} if e[0] in ("get", "set") else ())

    # ---- as wasm ----------------------------------------------------------
    def index(self, step, off):
        off, p = off if isinstance(off, tuple) else (off, None)
        e = "(i32.wrap_i64 (local.get $i))" if self.wide else "(local.get $i)"
        if step != 1:
            e = ("(i32.shl %s (i32.const %d))" % (e, step.bit_length() - 1) if step & step - 1 == 0
                 else "(i32.mul %s (i32.const %d))" % (e, step))
        if p:
            e = "(i32.add %s (local.get $p))" % e
        return "(i32.add %s %s)" % (e, konst("i32", off)) if off else e

    def ex(self, e, vt=None):
        vt, op = vt or self.vt, e[0]
        if op == "get":
            st = self.st[e[1]]
            sfx = "_s" if len(e) > 4 else "_u" if st in ("i8", "i16") else ""
            return "(array.get%s $%s (local.get $%s) %s)" % (sfx, st, e[1], self.index(e[2], e[3]))
        if op == "k":
            return konst(vt, e[1])
        if op == "i":
            return "(local.get $i)" if vt == "i32" else "(i64.extend_i32_u (local.get $i))"
        if op in "sx":
            return "(local.get $%s)" % op
        if op == "load":
            return "(%s.load%s %s)" % (vt, {1: "8_u", 2: "16_u"}.get(TYPES[self.st["a"]][0], ""), self.index(e[1], e[2]))
        if op == "sel":
            return "(select %s %s %s)" % (self.ex(e[2]), self.ex(e[3]), self.ex(e[1]))
        if op == "cvt":
            return "(f32.convert_i32_s %s)" % self.ex(e[1], "i32")
        if op in CMP:
            op += "" if vt[0] == "f" or op in ("eq", "ne") else "_s"
        return "(%s.%s %s %s)" % (vt, op, self.ex(e[1]), self.ex(e[2]))

    def code(self, body, ind):
        out = []
        for s in body:
            if s[0] == "set":
                vt = TYPES[self.st[s[1]]][1]
                out.append("(array.set $%s (local.get $%s) %s %s)" % (
                    self.st[s[1]], s[1], self.index(s[2], s[3]), self.ex(s[4], vt)))
            elif s[0] == "sum":
                out.append("(local.set $s %s)" % self.ex((s[1], ("s",), s[2])))
            elif s[0] == "let":
                out.append("(local.set $x %s)" % self.ex(s[1]))
            elif s[0] == "store":
                out.append("(%s.store%s %s %s)" % (self.vt, {1: "8", 2: "16"}.get(TYPES[self.st["a"]][0], ""),
                                                   self.index(s[1], s[2]), self.ex(s[3])))
            else:
                out += ["(if %s (then" % self.ex(s[1])] + self.code(s[2], "  ")
                out[-1] += "))"
        return [ind + x for x in out]

    def wat(self):
        ct = "i64" if self.wide else "i32"
        ps = " ".join("(param $%s (ref null $%s))" % (x, self.st[x]) for x in self.arrays)
        step = "(local.set $i (%s.%s (local.get $i) (%s.const %d)))" % (ct, "sub" if self.down else "add", ct, self.by)
        out = ["  (func $%s %s (param $i %s) (param $e %s)%s (result i64) (local $s %s) (local $x %s)" % (
            self.name, ps, ct, ct, " (param $p i32)" if self.p else "", self.vt, self.vt)]
        if self.test == "top":
            out += ["    (block $x (loop $l",
                    "      (br_if $x (%s.%s_s (local.get $i) (local.get $e)))" % (ct, "le" if self.down else "ge")]
            out += self.code(self.body, "      ") + ["      " + step, "      (br $l)))"]
        else:
            seen = ["      (br_if $x (i32.ge_u %s (array.len (local.get $%s))))" % (self.index(k, off), x) for x, k, off in self.seen]
            low = self.test == "low"
            out += ["    (block $x (loop $l"] + seen + self.code(self.body, "      ")
            out += ["      " + step, "      (br_if $l (%s.%s (local.get $i) %s))))" % (
                ct, "ne" if self.test == "ne" else "lt_u" if low else "gt_s" if self.down else "lt_s",
                konst(ct, self.runs[0][1]) if low and self.down else "(local.get $e)")]
        s = {"i32": "(i64.extend_i32_u %s)", "i64": "%s", "f32": "(i64.extend_i32_u (i32.reinterpret_f32 %s))",
             "f64": "(i64.reinterpret_f64 %s)"}[self.vt] % "(local.get $s)"
        i = "(local.get $i)" if self.wide else "(i64.extend_i32_u (local.get $i))"
        out.append("    (i64.xor %s (i64.mul %s (i64.const 31))))" % (s, i))
        # the caller: the arrays made, the loop run, what it left added up
        nums = " ".join("(%s $%s %s)" % ("local" if self.known else "param", x, ct if x in "in" else "i32")
                        for x in ("i", "n", "la", "lb", "lc", "p"))
        out += ["  (func (export \"%s\") %s(result i64)%s" % (self.name, "" if self.known else nums + " ", " " + nums if self.known else ""),
                "    " + " ".join("(local $%s (ref null $%s))" % (x, self.st[x]) for x in self.arrays) + " (local $h i64)"]
        if self.known:
            out += ["    (local.set $%s (%s.const %d))" % (x, ct if x in "in" else "i32", v)
                    for x, v in zip(("i", "n", "la", "lb", "lc", "p"), self.runs[0])]
        prev = None
        for x in self.arrays:
            new = self.made(x)
            if prev and self.st[prev] == self.st[x]:
                new = "(if (result (ref null $%s)) (i32.eq (local.get $l%s) (i32.const %d)) (then (local.get $%s)) (else %s))" % (
                    self.st[x], x, SAME, prev, new)
            out.append("    (local.set $%s %s)" % (x, new))
            prev = x
        end = "(%s.%s (local.get $i) %s)" % (ct, "sub" if self.down else "add", "(local.get $n)" if self.by == 1 else
                                             "(%s.mul (local.get $n) (%s.const %d))" % (ct, ct, self.by))
        out.append("    (local.set $h (call $%s %s (local.get $i) %s%s))" % (
            self.name, " ".join("(local.get $%s)" % x for x in self.arrays), end, " (local.get $p)" if self.p else ""))
        for x in self.arrays:
            out.append("    (local.set $h (call $hash_%s (local.get $%s) (local.get $h)))" % (self.st[x], x))
        if self.mem:
            out.append("    (local.set $h (call $hash_mem (local.get $h)))")
        return "\n".join(out + ["    (local.get $h))"])

    def made(self, x):
        """a new array, x: of a length the caller sees, or made elsewhere"""
        st, seed = self.st[x], ord(x) - 96
        if self.known:
            return "(call $init_%s (array.new_default $%s (local.get $l%s)) (i32.const %d))" % (st, st, x, seed)
        return "(call $new_%s (local.get $l%s) (i32.const %d))" % (st, x, seed)

    # ---- and here ----------------------------------------------------------
    def at(self, step, off):
        off, p = off if isinstance(off, tuple) else (off, None)
        return self.i * step + off + (self.pv if p else 0) & M32

    def val(self, e, vt=None):
        vt, op = vt or self.vt, e[0]
        if op == "get":
            st, arr, at = self.st[e[1]], self.arr[e[1]], self.at(e[2], e[3])
            if arr is None:
                raise Trap(NULL)
            if at >= len(arr):
                raise Trap(OOB)
            v = arr[at]
            if len(e) > 4 and v >> 8 * TYPES[st][0] - 1:
                v |= M32 << 8 * TYPES[st][0]
            return fit(TYPES[st][1], v)
        if op == "k":
            return fit(vt, e[1])
        if op == "i":
            return self.i & M32
        if op == "s":
            return self.s
        if op == "x":
            return self.x
        if op == "load":
            w, at = TYPES[self.st["a"]][0], self.at(e[1], e[2])
            if at + w > PAGE:
                raise Trap(MEM)
            return int.from_bytes(self.m[at:at + w], "little")
        if op == "sel":
            t, f, c = self.val(e[2]), self.val(e[3]), self.val(e[1])
            return t if c else f
        if op == "cvt":
            return fit("f32", float(s32(self.val(e[1], "i32"))))
        a, b = self.val(e[1]), self.val(e[2])
        if op in CMP:
            if vt[0] == "i":
                a, b = (s32(a), s32(b)) if vt == "i32" else (s64(a), s64(b))
            return CMP[op](a, b)
        if op == "min":
            return min(a, b)
        if op == "max":
            return max(a, b)
        return fit(vt, INT[op](a, b))

    def do(self, body):
        for s in body:
            if s[0] == "set":
                at, v = self.at(s[2], s[3]), self.val(s[4], TYPES[self.st[s[1]]][1])
                arr = self.arr[s[1]]
                if arr is None:
                    raise Trap(NULL)
                if at >= len(arr):
                    raise Trap(OOB)
                arr[at] = v if self.st[s[1]][0] == "f" else bits(self.st[s[1]], v)
            elif s[0] == "sum":
                self.s = self.val((s[1], ("s",), s[2]))
            elif s[0] == "let":
                self.x = self.val(s[1])
            elif s[0] == "store":
                w, at, v = TYPES[self.st["a"]][0], self.at(s[1], s[2]), self.val(s[3])
                if at + w > PAGE:
                    raise Trap(MEM)
                self.m[at:at + w] = (v & M64).to_bytes(8, "little")[:w]
            elif self.val(s[1]):
                self.do(s[2])

    def answer(self, run):
        i0, n, la, lb, lc, self.pv = run
        self.arr, prev = {}, None
        for x, ln in zip("abc", (la, lb, lc)):
            if x not in self.arrays:
                continue
            self.arr[x] = (prev if ln == SAME else None if ln == NONE else
                           [first(self.st[x], j, ord(x) - 96) for j in range(ln)])
            prev = self.arr[x]
        self.m = bytearray(FILL)
        self.s = self.x = fit(self.vt, 0)
        cm = M64 if self.wide else M32
        self.i, end = i0 & cm, (i0 - n * self.by if self.down else i0 + n * self.by) & cm
        sg = s64 if self.wide else s32
        more = lambda: (self.i != end if self.test == "ne" else self.i < (n if self.down else end) if self.test == "low" else
                        sg(self.i) > sg(end) if self.down else sg(self.i) < sg(end))
        def out():
            for x, step, off in self.seen:
                if self.arr[x] is None:
                    raise Trap(NULL)
                if self.at(step, off) >= len(self.arr[x]):
                    return True
            return False
        try:
            while self.test != "top" or more():
                if out():
                    break
                self.do(self.body)
                self.i = self.i + (-self.by if self.down else self.by) & cm
                if self.test != "top" and not more():
                    break
        except Trap as t:
            return str(t)
        h = bits("f32" if self.vt == "f32" else "f64" if self.vt == "f64" else "i64", self.s) ^ self.i * 31 & M64
        for x in self.arrays:
            h = digest([bits(self.st[x], v) for v in self.arr[x] or []], h)
        if self.mem:
            h = digest([int.from_bytes(self.m[a:a + 8], "little") for a in range(0, PAGE, 8)], h)
        return "i64:%d" % s64(h)


def digest(vals, h):
    for v in vals:
        h = (h ^ v) * FNV & M64
        h ^= h >> 29
    return h


FILL = bytes((a * 0x9E3779B1 & M32) >> 23 & 0xff for a in range(PAGE))


def helpers():
    out = ["  (memory 1)",
           "  (func $fill (local $i i32)",
           "    (loop $l",
           "      (i32.store8 (local.get $i) (i32.shr_u (i32.mul (local.get $i) (i32.const 0x9E3779B1)) (i32.const 23)))",
           "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d)))))" % PAGE,
           "  (start $fill)",
           "  (func $mix (param $h i64) (param $v i64) (result i64)",
           "    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const %d)))" % FNV,
           "    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))",
           "  (func $hash_mem (param $h i64) (result i64) (local $i i32)",
           "    (loop $l",
           "      (local.set $h (call $mix (local.get $h) (i64.load (local.get $i))))",
           "      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const %d))))" % PAGE,
           "    (local.get $h))"]
    x = ("(i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37))"
         " (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193)))")
    for st, (w, vt) in TYPES.items():
        el = {"i32": "(i32.shr_u %s (i32.const 7))", "i64": "(i64.mul (i64.extend_i32_u %s) (i64.const 0x100000001B3))",
              "f32": "(f32.convert_i32_s (i32.sub (i32.shr_u %s (i32.const 20)) (i32.const 2048)))",
              "f64": "(f64.convert_i32_s (i32.sub (i32.shr_u %s (i32.const 20)) (i32.const 2048)))"}[vt] % x
        get = "(array.get%s $%s (local.get $a) (local.get $j))" % ("_u" if w < 4 else "", st)
        raw = {"i32": "(i64.extend_i32_u %s)", "i64": "%s", "f32": "(i64.extend_i32_u (i32.reinterpret_f32 %s))",
               "f64": "(i64.reinterpret_f64 %s)"}[vt] % get
        out += ["  (func $new_%s (param $n i32) (param $seed i32) (result (ref null $%s))" % (st, st),
                "    (if (i32.eq (local.get $n) (i32.const %d)) (then (return (ref.null $%s))))" % (NONE, st),
                "    (call $init_%s (array.new_default $%s (local.get $n)) (local.get $seed)))" % (st, st),
                "  (func $init_%s (param $a (ref $%s)) (param $seed i32) (result (ref $%s)) (local $j i32)" % (st, st, st),
                "    (block $x (loop $l",
                "      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))",
                "      (array.set $%s (local.get $a) (local.get $j) %s)" % (st, el),
                "      (local.set $j (i32.add (local.get $j) (i32.const 1)))",
                "      (br $l)))",
                "    (local.get $a))",
                "  (func $hash_%s (param $a (ref null $%s)) (param $h i64) (result i64) (local $j i32)" % (st, st),
                "    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))",
                "    (block $x (loop $l",
                "      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))",
                "      (local.set $h (call $mix (local.get $h) %s))" % raw,
                "      (local.set $j (i32.add (local.get $j) (i32.const 1)))",
                "      (br $l)))",
                "    (local.get $h))"]
    return "\n".join(out) + "\n"


def renamed(t, to):
    """a body with its arrays called something else"""
    if isinstance(t, (list, tuple)):
        return type(t)(renamed(x, to) for x in t)
    return to.get(t, t) if isinstance(t, str) else t


def runs(*rs):
    return [tuple(r) + (0,) * (6 - len(r)) for r in rs]


def functions():
    out = []

    def fn(name, st, body, rs, **k):
        out.append(Loop(name, st, body, runs(*rs), **k))

    A, B = ("get", "a", 1, 0), ("get", "b", 1, 0)
    S = lambda e: (*e, "s")
    around = [(0, n, 90, 90) for n in (1, 3, 4, 15, 16, 17, 33, 64, 65, 90)]
    for st, (w, vt) in TYPES.items():
        k = ("k", 5)
        # one array into another, in place, and a sum; all of it and past the end
        fn("copy_" + st, st, [("set", "b", 1, 0, ("add", A, k))],
           around + [(0, 91, 90, 200), (0, 91, 200, 90), (0, 64, 90, SAME), (7, 60, 90, 90), (0, 8, NONE, 90), (0, 8, 90, NONE)])
        fn("inplace_" + st, st, [("set", "a", 1, 0, ("add", A, k))], [(0, 90, 90), (3, 87, 90), (3, 88, 90), (-1, 5, 90), (0, 7, 7)])
        fn("fill_" + st, st, [("set", "a", 1, 0, k)], [(0, 90, 90), (5, 81, 90), (89, 2, 90)])
        fn("sum_" + st, st, [("sum", "add", A)], [(0, 90, 90), (1, 90, 90), (0, 5, 90)])
        fn("down_" + st, st, [("set", "b", 1, 0, ("add", A, k))],
           [(89, 90, 90, 90), (89, 91, 90, 90), (90, 5, 90, 90), (40, 41, 90, SAME), (39, 40, 90, 40)], down=True)
        # the element ahead, and the one behind, up and down: only what is
        # read before it is written may be read a vector at a time
        for d in sorted({1, 3, 16 // w, 16 // w + 1}):
            for down in (False, True):
                i0 = 80 if down else 0
                ahead = [("set", "a", 1, 0, ("get", "a", 1, d))]
                behind = [("set", "a", 1, d, ("get", "a", 1, 0))]
                nm = "%s_%s_%d%s"
                fn(nm % ("ahead", st, d, "_dn" if down else ""), st, ahead, [(i0, 81 if down else 90 - d, 90), (i0, 7, 90)], down=down)
                fn(nm % ("behind", st, d, "_dn" if down else ""), st, behind, [(i0, 81 if down else 90 - d, 90 + d), (i0, 7, 90 + d)], down=down)
    for w in ("i8", "i16"):
        fn("signed_" + w, w, [("sum", "add", S(A))], [(0, 90, 90), (2, 80, 90)])
        fn("sget_" + w, w, [("set", "b", 1, 0, ("add", S(A), S(B)))], [(0, 90, 90, 90), (0, 90, 90, SAME)])

    # two arrays that may be one, the last element of one's places the first
    # of the other's, for as many rounds as a vector has lanes, and more
    for st in ("i32", "f64", "i8"):
        u = 16 // TYPES[st][0]
        for down in (False, True):
            for nm, x, y in (("meet", 0, u - 1), ("part", 0, u), ("meets", u - 1, 0), ("parts", u, 0)):
                fn("%s_%s%s" % (nm, st, "_dn" if down else ""), st, [("set", "b", 1, x, ("add", ("get", "a", 1, y), ("k", 1)))],
                   [(r - 1 if down else 0, r, 90, w) for r in (u, u + 1, 4 * u) for w in (SAME, 90) if r + u <= 90], down=down)

    # what a store ahead of, or behind, a load in the same round makes of it
    a1, a0 = ("get", "a", 1, 1), ("get", "a", 1, 0)
    two = [(0, 80, 90), (0, 9, 90), (0, 90, 90)]
    fn("store_first", "i32", [("set", "a", 1, 1, ("k", 9)), ("sum", "add", a1)], two)
    fn("load_first", "i32", [("sum", "add", a1), ("set", "a", 1, 1, ("k", 9))], two)
    fn("both_ahead", "i32", [("set", "a", 1, 0, ("add", a1, ("get", "a", 1, 2)))], two)
    fn("ahead_and_at", "i32", [("set", "a", 1, 0, ("add", a1, a0))], two)
    fn("prefix", "i32", [("set", "a", 1, 1, ("add", a1, a0))], two)
    fn("pair_ahead", "i32", [("set", "a", 2, 0, ("get", "a", 2, 2)), ("set", "a", 2, 1, ("get", "a", 2, 3))], [(0, 40, 90), (0, 44, 90), (0, 45, 90)])
    fn("pair_cross", "i32", [("set", "a", 2, 0, ("get", "a", 2, 1)), ("set", "a", 2, 1, ("get", "a", 2, 2))], [(0, 40, 90), (0, 45, 90)])
    fn("odd_ahead", "i32", [("set", "a", 2, 0, ("get", "a", 2, 3)), ("set", "a", 2, 1, ("get", "a", 2, 4))], [(0, 40, 90), (0, 43, 90)])
    fn("mem_ahead", "i32", [("store", 4, 0, ("load", 4, 4)), ("sum", "add", A)], [(0, 80, 90), (100, 60, 200)])
    fn("mem_behind", "i32", [("store", 4, 4, ("load", 4, 0)), ("sum", "add", A)], [(0, 80, 90), (100, 60, 200)])
    fn("mem_part", "i32", [("store", 4, 0, ("i",)), ("sum", "add", ("add", ("load", 4, 2), A))], [(0, 80, 90)])
    fn("mem_part_first", "i32", [("sum", "add", ("add", ("load", 4, 2), A)), ("store", 4, 0, ("i",))], [(0, 80, 90)])
    fn("mem_store_first", "i32", [("store", 4, 8, ("k", 3)), ("store", 4, 0, ("load", 4, 8)), ("sum", "add", A)], [(0, 80, 90)])

    # two arrays that may be one: apart, the same place, near one another
    near = [(0, 60, 90, 90), (0, 60, 90, SAME)]
    for d in (1, 2, 4, 5, 8, 40):
        fn("near%d" % d, "i32", [("set", "b", 1, d, ("add", A, ("k", 1)))], near)
        fn("nearb%d" % d, "i32", [("set", "b", 1, 0, ("add", ("get", "a", 1, d), ("k", 1)))], near)
        fn("nearp%d" % d, "i32", [("set", "b", 1, (0, "p"), ("add", A, ("k", 1)))],
           [(d, 40, 90, 90, 0, -d), (d, 40, 90, SAME, 0, -d), (0, 40, 90, SAME, 0, d), (0, 40, 90, 90, 0, d)])
    fn("three", "i16", [("set", "c", 1, 0, ("add", A, B))], [(0, 90, 90, 90, 90), (0, 90, 90, 90, SAME), (0, 90, 90, SAME, SAME), (0, 90, 90, 90, 89)])
    # two of them read or written side by side, which make a pair only where
    # they are one
    seen = [(0, 40, 90, 90, 90), (0, 40, 90, SAME, 90)]
    fn("beside", "i32", [("set", "c", 1, 0, ("sub", ("get", "a", 1, 1), B))], [(0, 60, 90, 90, 90), (0, 60, 90, SAME, 90), (0, 60, 90, 90, SAME)])
    fn("beside_dn", "i32", [("set", "c", 1, 0, ("sub", ("get", "a", 1, 1), B))], [(59, 60, 90, 90, 90), (59, 60, 90, SAME, 90)], down=True)
    fn("beside_get", "i32", [("set", "c", 1, 0, ("sub", ("get", "a", 2, 0), ("get", "b", 2, 1)))], seen, test="seen")
    fn("beside_set", "i32", [("set", "a", 2, 0, ("get", "c", 1, 0)), ("set", "b", 2, 1, ("add", ("get", "c", 1, 0), ("k", 1)))], seen, test="seen")
    # pairs written from the last to the first, and from place p on read one at
    # a time: the last round reads what the first has written, or the element
    # above it
    for st in ("i32", "i64", "i16"):
        u, x = 16 // TYPES[st][0], ("get", "a", 1, (0, "p"))
        fn("touch_" + st, st, [("set", "b", 2, 0, x), ("set", "b", 2, 1, ("add", x, ("k", 1)))],
           [(r - 1, r, 200, w, 0, 2 * r - 1 + d) for r in (u, 4 * u) for w in (SAME, 200) for d in (0, 1)], down=True, test="seen")

    # an index that is no small sum: from a number that wraps, wide, far
    fn("wraps", "i32", [("set", "b", 1, (0, "p"), ("add", ("get", "a", 1, (0, "p")), ("k", 1)))],
       [(-8, 60, 90, 90, 0, 8), (1 << 30, 60, 90, 90, 0, -(1 << 30)), (1 << 30, 91, 90, 90, 0, -(1 << 30)), (-8, 60, 90, 90, 0, 7)])
    fn("wraps_k", "i8", [("sum", "add", ("get", "a", 1, 8))], [(-8, 90, 90), (-9, 40, 90), (-8, 91, 90)])
    fn("wide", "i32", [("set", "b", 1, 0, ("add", A, ("k", 1)))], [((1 << 32) + 2, 60, 90, 90), (1 << 40, 90, 90, 90), (1 << 40, 91, 90, 90)], wide=True)
    fn("far", "i8", [("sum", "add", ("add", A, ("get", "a", 1, 70000)))], [(0, 90, 70090), (0, 91, 70090)])
    fn("too_far", "i64", [("sum", "add", ("get", "a", 1, (1 << 26) + 8))], [(-(1 << 26) - 8, 80, 90), (0, 1, 90)])
    fn("turn", "i32", [("sum", "add", ("add", A, ("get", "a", (1 << 30) + 1, 0)))], [(0, 1, 90), (4, 80, 90)], by=4)
    fn("steps", "i16", [("set", "a", 1, 0, ("k", 7)), ("set", "a", 1, 1, ("k", 8))], [(0, 45, 90), (1, 44, 90), (1, 45, 90)], by=2)

    # pairs, threes and fours
    fn("ways2", "f32", [("set", "b", 1, 0, ("mul", ("get", "a", 2, 0), ("get", "a", 2, 1)))], [(0, 45, 90, 45), (0, 45, 90, 44), (0, 46, 90, 90), (0, 45, 90, SAME)])
    fn("ways2st", "i32", [("set", "b", 2, 0, A), ("set", "b", 2, 1, ("add", A, ("k", 1)))], [(0, 45, 45, 90), (0, 45, 45, 89), (0, 45, 90, SAME)])
    fn("ways2dn", "i64", [("set", "b", 1, 0, ("sub", ("get", "a", 2, 0), ("get", "a", 2, 1)))], [(44, 45, 90, 45), (45, 45, 90, 90)], down=True)
    fn("ways3", "i8", [("sum", "add", ("add", ("add", ("get", "a", 3, 0), ("get", "a", 3, 1)), ("get", "a", 3, 2))), ("set", "b", 1, 0, ("get", "a", 3, 1))],
       [(0, 30, 90, 90), (0, 30, 89, 90)])
    fn("ways4", "i16", [("set", "b", 1, 0, ("add", ("add", ("get", "a", 4, 0), ("get", "a", 4, 1)), ("add", ("get", "a", 4, 2), ("get", "a", 4, 3))))],
       [(0, 30, 120, 90), (0, 30, 119, 90)])
    ways = {"k2": ("f32", [("set", "b", 1, 0, ("mul", ("get", "a", 2, 0), ("get", "a", 2, 1)))], [(0, 45, 90, 45), (1, 44, 90, 46)]),
            "k2st": ("i32", [("set", "b", 2, 0, A), ("set", "b", 2, 1, ("add", A, ("k", 1)))], [(0, 45, 45, 90)]),
            "k2st1": ("i8", [("set", "b", 2, 3, ("add", A, ("k", 1))), ("set", "b", 2, 4, A)], [(0, 40, 45, 83)]),
            "k2pair": ("i32", [("set", "a", 2, 0, ("add", ("get", "a", 2, 0), ("get", "a", 2, 1))),
                               ("set", "a", 2, 1, ("sub", ("get", "a", 2, 0), ("get", "a", 2, 1)))], [(0, 45, 90)]),
            "k3": ("i8", [("sum", "add", ("add", ("add", ("get", "a", 3, 0), ("get", "a", 3, 1)), ("get", "a", 3, 2))),
                          ("set", "b", 1, 0, ("get", "a", 3, 1))], [(0, 50, 150, 50)]),
            "k4": ("i16", [("set", "b", 1, 0, ("add", ("add", ("get", "a", 4, 0), ("get", "a", 4, 1)),
                                               ("add", ("get", "a", 4, 2), ("get", "a", 4, 3))))], [(0, 40, 160, 40)]),
            "k2of1": ("i32", [("sum", "add", ("get", "a", 2, 1))], [(0, 45, 90)]),
            "k_ahead": ("i32", [("set", "a", 2, 0, ("get", "a", 2, 2)), ("set", "a", 2, 1, ("get", "a", 2, 3))], [(0, 44, 90)]),
            "k_cross": ("i32", [("set", "a", 2, 0, ("get", "a", 2, 1)), ("set", "a", 2, 1, ("get", "a", 2, 2))], [(0, 44, 90)]),
            "k_odd": ("i32", [("set", "a", 2, 0, ("get", "a", 2, 3)), ("set", "a", 2, 1, ("get", "a", 2, 4))], [(0, 43, 90)]),
            "k_behind": ("i32", [("set", "a", 2, 2, ("get", "a", 2, 0)), ("set", "a", 2, 3, ("get", "a", 2, 1))], [(0, 44, 90)]),
            "k_same": ("i32", [("set", "b", 2, 0, ("get", "a", 2, 2)), ("set", "b", 2, 1, ("get", "a", 2, 3))], [(0, 44, 90, SAME)]),
            "k_turn": ("i32", [("sum", "add", ("add", A, ("get", "a", (1 << 30) + 1, 0)))], [(0, 20, 90)]),
            "k_neg": ("i32", [("set", "b", 1, 0, ("get", "a", -1, 89))], [(0, 90, 90, 90), (0, 90, 90, SAME)])}
    ways["k_swap"] = ("i32", [("set", "b", 2, 1, ("get", "a", 2, 0)), ("set", "b", 2, 0, ("get", "a", 2, 1))], [(0, 45, 90, 90), (0, 45, 90, SAME)])
    # what is written behind one store and read behind the next, which may
    # have been to the same array
    ways["k_again"] = ("i32", [("set", "a", 2, 0, ("k", 9)), ("set", "a", 2, 1, ("k", 8)), ("set", "b", 2, 0, ("k", 5)), ("set", "b", 2, 1, ("k", 6)),
                               ("set", "c", 1, 0, ("sub", ("get", "a", 2, 1), ("get", "a", 2, 2)))], [(0, 44, 90, 88, 44), (0, 44, 90, SAME, 44)])
    # of a pair's places those written that a number is below, or above: the
    # others keep what the loop has read there
    B = ("get", "b", 1, 0)
    for st in ("i32", "i16", "f64"):
        ways["k_ifs_" + st] = (st, [("if", ("lt", B, ("get", "a", 2, 0)), [("set", "a", 2, 0, B)]),
                                    ("if", ("gt", B, ("get", "a", 2, 1)), [("set", "a", 2, 1, B)])], [(0, 45, 90, 45)])
    for name, (st, body, rs) in ways.items():
        by = 4 if name == "k_turn" else 1
        for j, r in enumerate(rs):
            fn(name + ("_%d" % j if j else ""), st, body, [r], known=True, by=by, test="low")
        (_, n, *ls), rest = rs[0], [(i, n + 9, *ls) for i, n, *ls in rs] + [(0, 7, 5, 5, 5), (0, 8, 90, NONE, 9), (0, 90, 40, 41, 42)]
        fn("s" + name[1:], st, body, rs + rest, by=by, test="seen")
        if name not in ("k_turn", "k_neg"):
            fn(name + "_dn", st, body, [(n - 1, n, *ls)], known=True, down=True, test="low")
            fn("s" + name[1:] + "_dn", st, body, [(r[1] - 1, *r[1:]) for r in rs] + [(n + 5, n, *ls), (6, 7, 5, 5, 5)], down=True, test="seen")
    # an index from a number of its own beside one from none
    at = lambda *o: [("set", "b", 1, 0, ("mul", *(("get", "a", 2, x) for x in o)))]
    fn("s_base", "i32", at((0, "p"), 1), [(0, 40, 90, 40, 0, p) for p in (0, 1, 2, 6)], test="seen")
    fn("s_bases", "i32", at((0, "p"), (1, "p")), [(0, 40, 90, 40, 0, p) for p in (0, 1, 2, 8, 12, -1)], test="seen")
    fn("s_bases_dn", "i32", at((0, "p"), (1, "p")), [(39, 40, 90, 40, 0, p) for p in (0, 1, 2, 8, 9)], down=True, test="seen")
    fn("half", "i32", [("sum", "add", ("get", "a", 2, 1))], [(0, 45, 90), (0, 46, 91)])
    fn("quad", "f32", [("set", "a", 4, j, ("mul", ("get", "a", 4, j), ("k", 0.5 * j))) for j in range(4)], [(0, 22, 90), (0, 23, 90)])

    # a store or a load on a condition: of an array too short, or none, for
    # rounds in which nothing asks for it
    over = ("gt", A, ("k", 0x1000000))
    cond = [(0, 90, 90, 90), (0, 90, 90, 40), (0, 90, 90, 89), (0, 90, 90, NONE), (0, 90, 90, SAME)]
    never = [(0, 90, 90, 90), (0, 90, 90, 40), (0, 90, 90, 0), (0, 90, 90, NONE)]
    fn("if_store", "i32", [("if", over, [("set", "b", 1, 0, ("k", 3))])], cond)
    fn("if_never", "i32", [("if", ("gt", A, ("k", 0x7ffffff)), [("set", "b", 1, 0, ("k", 3))])], never)
    fn("if_never_dn", "i32", [("if", ("gt", A, ("k", 0x7ffffff)), [("set", "b", 1, -45, ("k", 3))])],
       [(89, 90, 90, 45), (89, 90, 90, 44), (89, 90, 90, 0), (89, 44, 90, 45)], down=True)
    fn("if_same", "i32", [("if", over, [("set", "a", 1, 0, ("k", 3))])], [(0, 90, 90), (0, 91, 90)])
    fn("if_both", "i32", [("set", "b", 1, 0, ("k", 1)), ("if", over, [("set", "b", 1, 0, ("k", 3))])], cond)
    fn("if_below", "f64", [("if", ("lt", A, ("k", 0)), [("set", "a", 1, 0, ("k", 0))])], [(0, 90, 90), (0, 89, 89)])
    fn("sel", "i32", [("set", "b", 1, 0, ("sel", over, A, ("k", 3)))], cond)
    fn("largest", "i32", [("let", A), ("sum", "sub", ("k", 0)), ("if", ("gt", ("x",), ("s",)), [("sum", "xor", ("xor", ("x",), ("s",)))])], [(0, 90, 90), (0, 5, 90)])

    # an array and linear memory in one loop
    fn("from_mem", "i32", [("set", "a", 1, 0, ("load", 4, 16))], [(0, 90, 90), (0, 91, 90), (PAGE // 4 - 60, 56, PAGE // 4), (PAGE // 4 - 60, 57, PAGE // 4)])
    fn("to_mem", "i8", [("store", 1, 0, ("add", A, ("k", 1)))], [(0, 90, 90), (0, 91, 90), (PAGE - 60, 60, PAGE), (PAGE - 60, 61, PAGE + 9)])

    # tested at the top, as a source language's loops are, and none at all
    ends = [(0, n, 90, 90) for n in (0, 1, 2, 16, 40, 90, 91)] + [(5, -5, 90, 90), (0, 0, NONE, NONE), (0, 1, NONE, 90), (-1, 9, 90, 90)]
    for t in ("top", "bottom", "ne"):
        few = [r for r in ends if r[1] > 0 or t != "ne"]
        fn(t + "_copy", "i32", [("set", "b", 1, 0, ("add", A, ("k", 1)))], few, test=t)
        fn(t + "_axpy", "f64", [("set", "b", 1, 0, ("add", B, ("mul", A, ("k", 0.5))))], few, test=t)
        fn(t + "_dot", "i32", [("sum", "add", ("mul", A, B))], few, test=t)
        fn(t + "_fill", "i8", [("set", "a", 1, 0, ("k", 1))], few, test=t)

    # and at random
    rnd = random.Random(20261227)
    for q in range(60):
        st = rnd.choice(list(TYPES))
        w = TYPES[st][0]
        fl = st[0] == "f"
        step = rnd.choice((1, 1, 1, 1, 2, 2, 3, 4))
        offs = (0, 0, 1, 2, 3, 16 // w, 16 // w + 1, 2 * (16 // w))
        names = rnd.choice(("a", "ab", "ab", "abc"))
        op = lambda: rnd.choice(("add", "sub", "mul") if fl else ("add", "sub", "mul", "and", "or", "xor"))

        def get():
            return ("get", rnd.choice(names), step, rnd.choice(offs))

        def expr(d):
            if d == 0 or rnd.random() < .3:
                return get() if rnd.random() < .8 else ("k", rnd.randrange(1, 9))
            return (op() if not fl else rnd.choice(("add", "sub")), expr(d - 1), expr(d - 1))
        body, off = [], rnd.choice(offs)
        dst = rnd.choice(names)
        for j in range(step if rnd.random() < .7 else 1):
            body.append(("set", dst, step, off + j, expr(2)))
        if rnd.random() < .3 and not fl:
            body.append(("sum", rnd.choice(("add", "xor", "or")), get()))
        if rnd.random() < .25:
            body = [("if", (rnd.choice(("lt", "ge", "ne")), get(), ("k", rnd.randrange(0, 200))), body)]
        used = [x for x in "abc" if "'%s'" % x in repr(body)]       # (the first of them a)
        body, names = renamed(body, dict(zip(used, "abc"))), "abc"[:len(used)]
        down = rnd.random() < .3
        n = rnd.choice((33, 40, 64, 70))
        size = n * step + 2 * (16 // w) + 4
        rs = []
        for la, lb, lc in ((size, size, size), (size, SAME, size), (size, SAME, SAME), (size, size - rnd.randrange(1, 40), size)):
            rs.append((n - 1 if down else 0, n, la, lb, lc))
        if len(names) == 1:
            rs = rs[:1] + [(n - 1 if down else 0, n, size - 30, 0, 0)]
        fn("rnd%d" % q, st, body, rs, down=down, test=rnd.choice(("top", "seen", "bottom", "seen")))
    return out


# Functions of a shape of their own, with the answers below them.
OWN = """  ;; an element read, the loop, the element again
  (func (export "reread") (param $n i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $x i32)
    (local.set $a (call $new_i32 (i32.const 90) (i32.const 1)))
    (local.set $x (array.get $i32 (local.get $a) (i32.const 2)))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.sub (local.get $x) (array.get $i32 (local.get $a) (i32.const 2))))
  ;; a loop around, that reads an element no store of its own changes
  (func (export "around") (param $n i32) (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (call $new_i32 (i32.const 90) (i32.const 1)))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (local.get $r)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; the same of a loop whose rounds all are vectors
  (func (export "reread_all") (result i32) (local $a (ref null $i32)) (local $i i32) (local $x i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 2) (i32.const 11))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 64))))
    (array.get $i32 (local.get $a) (i32.const 2)))
  (func (export "around_all") (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (local.get $r))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 64))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; the same of a loop whose rounds are one round of vectors, which is no loop
  ;; then and has the passes ahead of the vectors run again
  (func (export "reread_once") (param $x i32) (result i32) (local $a (ref null $i32)) (local $i i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 2) (local.get $x))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))
    (array.get $i32 (local.get $a) (i32.const 2)))
  (func (export "around_once") (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 3) (local.get $r))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; an array the loop runs past, with nothing behind it
  (func $within (param $a (ref null $i32)) (param $b (ref null $i32)) (param $n i32) (local $i i32) (local $m i32)
    (local.set $m (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (local.get $i))
      (if (i32.lt_u (local.get $i) (local.get $m)) (then (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "within") (param $n i32) (param $m i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $i32))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (local.set $b (array.new_default $i32 (local.get $m)))
    (call $within (local.get $a) (local.get $b) (local.get $n))
    (i64.add (call $hash_i32 (local.get $b) (i64.const 0)) (i64.extend_i32_u (array.get $i32 (local.get $a) (i32.sub (local.get $n) (i32.const 1))))))
  ;; the same, with the array of another type behind it that the loop writes
  ;; whole
  (func $next_to (param $a (ref null $f32)) (param $b (ref null $i32)) (param $n i32) (local $i i32) (local $m i32)
    (local.set $m (array.len (local.get $a)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $b) (local.get $i) (local.get $i))
      (if (i32.lt_u (local.get $i) (local.get $m)) (then (array.set $f32 (local.get $a) (local.get $i) (f32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "next_to") (param $n i32) (param $m i32) (result i64) (local $a (ref null $f32)) (local $b (ref null $i32))
    (local.set $a (array.new_default $f32 (i32.add (local.get $m) (i32.const 1))))
    (local.set $a (array.new_default $f32 (local.get $m)))
    (local.set $b (array.new_default $i32 (local.get $n)))
    (call $next_to (local.get $a) (local.get $b) (local.get $n))
    (call $hash_i32 (local.get $b) (i64.const 0)))
  ;; an array that is b or none, where b's length says that the index is in it:
  ;; read in the rounds in which b holds more than k, and in all
  (func $or_none (param $b (ref null $i32)) (param $z i32) (param $k i32) (result i32) (local $a (ref null $i32)) (local $n i32) (local $i i32) (local $s i32)
    (if (local.get $z) (then (local.set $a (local.get $b))))
    (local.set $n (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s)
        (if (result i32) (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (local.get $k))
          (then (array.get $i32 (local.get $a) (local.get $i))) (else (i32.const 0)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "or_none") (param $n i32) (param $z i32) (param $k i32) (result i32)
    (call $or_none (array.new $i32 (i32.const 3) (local.get $n)) (local.get $z) (local.get $k)))
  (func $or_none_all (param $b (ref null $i32)) (param $z i32) (result i32) (local $a (ref null $i32)) (local $n i32) (local $i i32) (local $s i32)
    (if (local.get $z) (then (local.set $a (local.get $b))))
    (local.set $n (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "or_none_all") (param $n i32) (param $z i32) (result i32)
    (call $or_none_all (array.new $i32 (i32.const 3) (local.get $n)) (local.get $z)))
  ;; a new array a round, from the one before it, which the collector moves
  (func (export "moves") (param $n i32) (param $r i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $i i32)
    (local.set $a (call $new_i32 (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.new_default $i32 (local.get $n)))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (local.get $r)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $a (local.get $b))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (call $hash_i32 (local.get $a) (i64.const 0)))
  ;; sixteen numbers made ahead of the loop that adds them to an array, on the
  ;; way there and where one round leaves it out: the array is older, and the
  ;; collector moves it
  (global $kept (mut (ref null $i32)) (ref.null $i32))
  (func (export "made") (param $r i32) (param $x i32) (result i64) (local $a (ref $i32)) (local $b (ref $i32)) (local $i i32)
    (local.set $a (array.new $i32 (i32.const 3) (i32.const 64)))
    (global.set $kept (local.get $a))
    (loop $o
      (local.set $b (array.new_fixed $i32 16 (local.get $x)%s))
      (if (i32.ne (local.get $r) (i32.const 3)) (then
        (local.set $i (i32.const 0))
        (loop $l
          (array.set $i32 (local.get $a) (local.get $i)
            (i32.add (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $b) (local.get $i))))
          (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (call $hash_i32 (global.get $kept) (i64.const 0)))
  ;; one object under two array types, one the other's subtype
  (func $types (param $a (ref null $i32)) (param $b (ref null $sub)) (param $n i32) (local $i i32)
    (loop $l
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.add (array.get $sub (local.get $b) (local.get $i)) (i32.const 1)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func (export "types") (param $n i32) (param $same i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $sub))
    (local.set $b (array.new $sub (i32.const 5) (i32.const 90)))
    (local.set $a (if (result (ref null $i32)) (local.get $same) (then (local.get $b)) (else (call $new_i32 (i32.const 90) (i32.const 1)))))
    (call $types (local.get $a) (local.get $b) (local.get $n))
    (call $hash_i32 (local.get $a) (i64.const 0)))
  ;; an array a struct holds, read from it in every round, behind a store of numbers
  (func $held (param $s (ref null $box)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (struct.get $box 0 (local.get $s)) (local.get $i)
        (i32.add (array.get $i32 (struct.get $box 0 (local.get $s)) (local.get $i)) (struct.get $box 1 (local.get $s))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "held") (param $n i32) (result i64) (local $s (ref null $box))
    (local.set $s (struct.new $box (call $new_i32 (i32.const 90) (i32.const 1)) (i32.const 11)))
    (call $held (local.get $s) (local.get $n))
    (call $hash_i32 (struct.get $box 0 (local.get $s)) (i64.const 0)))
  ;; rows of an array of arrays: c = a * b
  (func $rows (param $n i32) (param $seed i32) (result (ref $grid)) (local $g (ref $grid)) (local $i i32)
    (local.set $g (array.new_default $grid (local.get $n)))
    (loop $l
      (array.set $grid (local.get $g) (local.get $i) (call $new_f64 (local.get $n) (i32.add (local.get $seed) (local.get $i))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $g))
  (func (export "rows") (param $n i32) (result i64) (local $a (ref null $grid)) (local $b (ref null $grid)) (local $c (ref null $grid))
    (local $i i32) (local $j i32) (local $k i32) (local $x f64) (local $r (ref null $f64)) (local $q (ref null $f64)) (local $h i64)
    (local.set $a (call $rows (local.get $n) (i32.const 1)))
    (local.set $b (call $rows (local.get $n) (i32.const 100)))
    (local.set $c (call $rows (local.get $n) (i32.const 200)))
    (loop $li
      (local.set $k (i32.const 0))
      (local.set $r (array.get $grid (local.get $c) (local.get $i)))
      (loop $lk
        (local.set $x (array.get $f64 (array.get $grid (local.get $a) (local.get $i)) (local.get $k)))
        (local.set $q (array.get $grid (local.get $b) (local.get $k)))
        (local.set $j (i32.const 0))
        (loop $lj
          (array.set $f64 (local.get $r) (local.get $j)
            (f64.add (array.get $f64 (local.get $r) (local.get $j)) (f64.mul (local.get $x) (array.get $f64 (local.get $q) (local.get $j)))))
          (br_if $lj (i32.ne (local.tee $j (i32.add (local.get $j) (i32.const 1))) (local.get $n))))
        (br_if $lk (i32.ne (local.tee $k (i32.add (local.get $k) (i32.const 1))) (local.get $n))))
      (local.set $h (call $hash_f64 (local.get $r) (local.get $h)))
      (br_if $li (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
""" % "".join(" (i32.const %d)" % j for j in range(1, 16))


def own():
    ints = lambda n, seed=1: [first("i32", j, seed) for j in range(n)]
    out = [("reread 90", "i32:%d" % s32(ints(3)[2] - 77)), ("reread 2", "i32:0")]
    for n, r in ((90, 5), (3, 5)):
        a, s = ints(90), 0
        for k in range(r, 0, -1):
            s += a[3]
            a = [x + k if j < n else x for j, x in enumerate(a)]
        out.append(("around %d %d" % (n, r), "i32:%d" % s32(s)))
    out += [("reread_all", "i32:77"), ("around_all 5", "i32:%d" % (5 + 4 + 3 + 2))]
    out += [("reread_once 11", "i32:77"), ("around_once 5", "i32:%d" % (5 + 4 * 77))]
    for n, m in ((90, 90), (90, 40), (90, 0), (40, 90), (500000, 5), (500000, 300000)):
        out.append(("within %d %d" % (n, m), "i64:%d" % s64(digest([3 if j < n else 0 for j in range(m)], 0) + n - 1)))
    for n, m in ((16, 1), (17, 5), (40, 13), (90, 40), (90, 90)):
        out.append(("next_to %d %d" % (n, m), "i64:%d" % s64(digest(range(n), 0))))
    out += [("or_none 90 1 1", "i32:270"), ("or_none 90 1 5", "i32:0"), ("or_none 90 0 5", "i32:0"), ("or_none 90 0 1", NULL), ("or_none 0 0 1", "i32:0"),
            ("or_none_all 90 1", "i32:270"), ("or_none_all 90 0", NULL)]
    for n, r in ((90, 7), (3000, 9000)):
        out.append(("moves %d %d" % (n, r), "i64:%d" % s64(digest([x + r * (r + 1) // 2 & M32 for x in ints(n)], 0))))
    for r, x in ((2, 7), (1000000, 9)):
        out.append(("made %d %d" % (r, x), "i64:%d" % s64(digest(
            [3 + (r - (r >= 3)) * (x if j == 0 else j if j < 16 else 0) & M32 for j in range(64)], 0))))
    out.append(("types 80 0", "i64:%d" % s64(digest([6 if 1 <= j <= 80 else x for j, x in enumerate(ints(90))], 0))))
    out.append(("types 80 1", "i64:%d" % s64(digest([5 + min(j, 80) if j <= 80 else 5 for j in range(90)], 0))))
    out.append(("held 90", "i64:%d" % s64(digest([x + 11 & M32 for x in ints(90)], 0))))
    out.append(("held 91", OOB))
    for n in (1, 2, 9, 24):
        g = lambda seed: [[first("f64", j, seed + i) for j in range(n)] for i in range(n)]
        a, b, c, h = g(1), g(100), g(200), 0
        for i in range(n):
            for k in range(n):
                for j in range(n):
                    c[i][j] += a[i][k] * b[k][j]
            h = digest([bits("f64", x) for x in c[i]], h)
        out.append(("rows %d" % n, "i64:%d" % s64(h)))
    return out


HEAD = """;; Vectorised loops over arrays (opt.c vectorize_one: v_elem_index, the guard's
;; element pointers, I_ELEM_PTR), and loops whose loads run ahead of their
;; stores, over arrays and memory (v_loads_lead).  Each function is n rounds of
;; a loop from i, up or down, over arrays of the lengths la, lb and lc, where -1
;; is no array and -2 the one before it again; it hashes what the arrays hold in
;; the end.  From test/gen_vec_arrays.py, which works out every answer.
;;
;;   copy_* inplace_* fill_* sum_* down_* signed_* sget_*
;;               each type of element: into another array, or the same one, to
;;               the last element and past it, and of no array
;;   ahead_* behind_*
;;               the element d ahead of the one written, and d behind, up and
;;               down: behind the way the loop goes it is what a round before
;;               wrote
;;   store_first load_first both_ahead ahead_and_at prefix pair_* odd_* mem_*
;;   meet* part*
;;               a load and a store of one place in one round, in either order,
;;               pairs whose places cross or meet in part, and the same of
;;               linear memory
;;   near* three two arrays or three that may be one: at the same place, and few
;;               elements apart, by a number and by the argument p
;;   beside*     two arrays read or written side by side, a pair if they were one
;;   touch_*     pairs written going down, the highest of which, or the element
;;               above them, is what the last round reads
;;   wraps* wide far too_far turn steps
;;               an index that is a sum of 32 bits, of an i64 counter, and with
;;               numbers in it that in bytes are more than 32 bits hold
;;   ways* half quad k* s*
;;               pairs, threes and fours; the k ones of arrays and rounds the
;;               module knows, with nothing left to check, the s ones leaving
;;               the loop themselves ahead of the first index past an end; both
;;               up and down, the s_base ones at an index from p
;;   if_* sel largest
;;               a store on a condition, of an array too short, or none at all,
;;               for the rounds in which nothing asks for it
;;   from_mem to_mem
;;               an array and linear memory, either of them too short
;;   top_* bottom_* ne_*
;;               the test for the end at the top, for rounds that are none too,
;;               and at the bottom
;;   rnd*        one to four stores, and loads, at random
;;   reread* around*
;;               an element read ahead of the loop, or in one around it, and
;;               again when the loop has written it, _all in rounds that make
;;               whole vectors, _once one round of them
;;   within next_to
;;               a loop that runs past the end of an array: with nothing behind
;;               it, or an array of another type that the loop writes
;;   or_none*    an array that is another or none, in bounds by the other's
;;               length, read on a condition or always
;;   moves       arrays the collector moves between one loop and the next
;;   made        an array made on the way into the loop alone, beside one that
;;               the collector moves where it is made
;;   types       one object under two array types
;;   held rows   arrays in a struct, and in an array
;;
;; stats -O2 a64: vectorised=%(VEC)s
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-bce
;; flags: -O3 -fno-float-reassoc -fno-fma
;; flags: WARMC_GC_FIRST_KB=64 WARMC_GC_MIN_KB=64 -O2
;;
"""


def main(path):
    fns = functions()
    lines = []
    for f in fns:
        for run in f.runs:
            lines.append(";; run: %s%s => %s" % (f.name, "" if f.known else "".join(" %d" % x for x in run), f.answer(run)))
    for call, answer in own():
        lines.append(";; run: %s => %s" % (call, answer))
    vec = sys.argv[2] if len(sys.argv) > 2 else "0"
    types = "".join("  (type $%s (%sarray (mut %s))%s)\n" % (st, "sub (" if st == "i32" else "", st, ")" if st == "i32" else "") for st in TYPES)
    types += "  (type $sub (sub $i32 (array (mut i32))))\n  (type $box (struct (field (ref null $i32)) (field i32)))\n  (type $grid (array (mut (ref null $f64))))\n"
    with open(path, "w") as fh:
        fh.write(HEAD % {"VEC": vec} + "\n".join(lines) + "\n(module\n" + types + helpers()
                 + "\n".join(f.wat() for f in fns) + "\n" + OWN + ")\n")


if __name__ == "__main__":
    main(sys.argv[1])
