"""test/cases_opt/vec_ifs.wat: vectorised loops that keep a value with an if
(opt.c v_shape, vectorize_one's reductions, v_mask).  The module's header says
what each function is; wateval.py works out every answer.

  python3 test/gen_vec_ifs.py test/cases_opt/vec_ifs.wat VECTORISED
"""
import sys

import wateval

PRE = """  (type $i32 (array (mut i32)))
  (type $i8 (array (mut i8)))
  (type $i64 (array (mut i64)))
  (memory 1)
  (global $gi (mut (ref null $i32)) (ref.null $i32))
  (global $gb (mut (ref null $i8)) (ref.null $i8))
  (global $gl (mut (ref null $i64)) (ref.null $i64))
  ;; words of every kind at 1024, 4096 and in the arrays, whole numbers a
  ;; float holds at 16384 (f64) and 24576 (f32), and nothing at 32768
  (func $reset (local $i i32) (local $x i32)
    (global.set $gi (array.new_default $i32 (i32.const 256)))
    (global.set $gb (array.new_default $i8 (i32.const 256)))
    (global.set $gl (array.new_default $i64 (i32.const 256)))
    (loop $l
      (local.set $x (i32.mul (i32.add (local.get $i) (i32.const 77)) (i32.const 0x9E3779B1)))
      (i32.store offset=1024 (i32.shl (local.get $i) (i32.const 2)) (local.get $x))
      (i32.store offset=4096 (i32.shl (local.get $i) (i32.const 2)) (i32.mul (local.get $x) (local.get $x)))
      (array.set $i32 (global.get $gi) (local.get $i) (i32.xor (local.get $x) (i32.shr_u (local.get $x) (i32.const 9))))
      (array.set $i8 (global.get $gb) (local.get $i) (i32.shr_u (local.get $x) (i32.const 13)))
      (array.set $i64 (global.get $gl) (local.get $i) (i64.mul (i64.extend_i32_s (local.get $x)) (i64.const 0x100000F01)))
      (f64.store offset=16384 (i32.shl (local.get $i) (i32.const 3)) (f64.convert_i32_s (i32.rem_s (local.get $x) (i32.const 1000))))
      (f32.store offset=24576 (i32.shl (local.get $i) (i32.const 2)) (f32.convert_i32_s (i32.rem_s (local.get $x) (i32.const 100))))
      (i64.store offset=32768 (i32.shl (local.get $i) (i32.const 3)) (i64.const 0))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 256)))))
  (start $reset)
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $written (param $h i64) (result i64) (local $i i32)
    (loop $l
      (local.set $h (call $mix (local.get $h) (i64.load offset=32768 (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 640))))
    (local.get $h))
"""

I, K, S, C, V, W, U = ("(local.get $%s)" % x for x in "ikscvwu")


def at(base, sh, more=0):
    """element i of the memory at base, and `more` bytes on"""
    i = "(i32.shl %s (i32.const %d))" % (I, sh) if sh else I
    return "offset=%d (i32.add (local.get $p) %s)" % (base + more, i)


# what a loop reads: its type, the text of element i
ELEM = {
    "w": ("i32", "(i32.load %s)" % at(1024, 2)), "w2": ("i32", "(i32.load %s)" % at(4096, 2)),
    "b": ("i32", "(i32.load8_u %s)" % at(1024, 0)), "sb": ("i32", "(i32.load8_s %s)" % at(1024, 0)),
    "b2": ("i32", "(i32.load8_u %s)" % at(4096, 0)),
    "h": ("i32", "(i32.load16_u %s)" % at(1024, 1)), "sh": ("i32", "(i32.load16_s %s)" % at(1024, 1)),
    "d": ("i64", "(i64.load %s)" % at(1024, 3)), "d2": ("i64", "(i64.load %s)" % at(4096, 3)),
    "du": ("i64", "(i64.load32_u %s)" % at(1024, 2)), "db": ("i64", "(i64.load8_u %s)" % at(1024, 0)),
    "ai": ("i32", "(array.get $i32 (local.get $gi) (i32.add %s (local.get $p)))" % I),
    "ab": ("i32", "(array.get_u $i8 (local.get $gb) (i32.add %s (local.get $p)))" % I),
    "as": ("i32", "(array.get_s $i8 (local.get $gb) (i32.add %s (local.get $p)))" % I),
    "al": ("i64", "(array.get $i64 (local.get $gl) (i32.add %s (local.get $p)))" % I),
    "f": ("f64", "(f64.load %s)" % at(16384, 3)), "g": ("f32", "(f32.load %s)" % at(24576, 2)),
}


def op(o, x, y, t="i32"):
    return "(%s.%s %s %s)" % (t, o, x, y)


def c(v, t="i32"):
    return "(%s.const %s)" % (t, v)


def put(x, e):
    return "(local.set $%s %s)" % (x, e)


def when(cond, then, other=""):
    return "(if %s (then %s)%s)" % (cond, then, " (else %s)" % other if other else "")


def more(x, o, e, t="i32"):
    """x o= e"""
    return put(x, op(o, "(local.get $%s)" % x, e, t))


SHORT, LONG = (0, 36, 0, 0, 0), (62, 71, 3, 0, 0)


class Fns:
    def __init__(self):
        self.text, self.runs, self.stays = [], [], []

    def loop(self, name, elem, body, runs=None, s="i32", cc="i32", elem2=None, ends="", stays=False, first="", k="i32",
             after="", v=True):
        """For each n of n0 .. n1 - 1 a loop of n rounds that keeps s, e at the
        start, and c, 0: v is the element of `elem`, w one of `elem2`, and k a
        number the loop does not change.  runs: (n0, n1, first element, k, e).
        ends: tests that leave the loop, ahead of the body; stays: it is not
        vectorised.  All that is left of s and c is hashed, and what was
        written."""
        t = ELEM[elem][0]
        t2 = ELEM[elem2][0] if elem2 else t
        wide = {"i32": "(i64.extend_i32_s %s)", "i64": "%s", "f64": "(i64.reinterpret_f64 %s)",
                "f32": "(i64.extend_i32_u (i32.reinterpret_f32 %s))"}
        sets = {"i32": "(i32.wrap_i64 (local.get $%s))", "i64": "(local.get $%s)",
                "f64": "(f64.convert_i64_s (local.get $%s))", "f32": "(f32.convert_i64_s (local.get $%s))"}
        text = [put("v", ELEM[elem][1]) if v else "", put("w", ELEM[elem2][1]) if elem2 else ""] + ([body] if isinstance(body, str) else body)
        self.text.append("\n".join(
            ["  (func $%s (export \"%s\") (param $n i32) (param $last i32) (param $p i32) (param $k0 i64) (param $e i64) (result i64)"
             % (name, name),
             "    (local $h i64) (local $i i32) (local $k %s) (local $s %s) (local $c %s) (local $v %s) (local $w %s) (local $u %s)"
             % (k, s, cc, t, t2, s),
             "    (local $gi (ref $i32)) (local $gb (ref $i8)) (local $gl (ref $i64))",
             "    " + " ".join("(local.set $%s (ref.as_non_null (global.get $%s)))" % (g, g) for g in ("gi", "gb", "gl")),
             "    " + put("k", sets[k] % "k0"),
             "    (loop $each"] +
            ["      " + x for x in (put("s", sets[s] % "e"), put("c", c(0, cc)), put("u", c(0, s)), put("i", c(0)), first) if x] +
            ["      (block $done (loop $l", "        (br_if $done (i32.ge_s %s (local.get $n)))" % I] +
            ["        " + x for x in [ends] + text if x] +
            ["        " + more("i", "add", c(1)), "        (br $l)))"] +
            ["      " + put("h", "(call $mix (local.get $h) %s)" % wide[tt] % x)
             for tt, x in [(s, S), (cc, C)] + ([(s, U)] if after else [])] +
            ["      (br_if $each (i32.lt_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (local.get $last))))",
             "    (call $written (local.get $h)))"]))
        if stays:
            self.stays.append(name)
        self.runs += [(name, *r) for r in runs or [SHORT, LONG]]

    def apart(self, name, elem, body, elem2=None, first="", stays=False):
        """One loop of n rounds, with nothing beside it: a loop unrolled in the
        same function has equal instructions merged after the vectoriser has
        run.  Hashes s and some of what was written."""
        h = "(i64.extend_i32_s %s)" % S
        for j in range(3):
            for q in (0, 40, 88, 136):
                h = op("add", op("mul", h, c(1000003, "i64"), "i64"), "(i64.load (i32.const %d))" % (32768 + 160 * j + q), "i64")
        self.text.append("\n".join(
            ["  (func $%s (export \"%s\") (param $n i32) (param $p i32) (param $k i32) (result i64)" % (name, name),
             "    (local $i i32) (local $s i32) (local $c i32) (local $v %s) (local $w %s) (local $u i32)" % (ELEM[elem][0], ELEM[elem2 or elem][0])] +
            (["    " + first] if first else []) +
            ["    (loop $l"] + ["      " + x for x in [put("v", ELEM[elem][1]), put("w", ELEM[elem2][1]) if elem2 else ""] + body if x] +
            ["      (br_if $l (i32.lt_s (local.tee $i (i32.add %s (i32.const 1))) (local.get $n))))" % I, "    (i64.add %s (i64.extend_i32_s %s)))" % (h, C)]))
        if stays:
            self.stays.append(name)
        self.runs += [(name, 36, 0, 1), (name, 33, 3, -(1 << 30))]


REL = ["gt_s", "ge_s", "lt_s", "le_s", "gt_u", "ge_u", "lt_u", "le_u"]
LOW, TOP = -(1 << 31), (1 << 31) - 1


def functions():
    F = Fns()

    # --- the greatest and the least
    for r in REL:
        e = {"g": {"s": LOW, "u": 0}, "l": {"s": TOP, "u": -1}}[r[0]][r[-1]]
        runs = [(0, 40, 0, 0, e), (61, 72, 5, 0, e), (1, 20, 2, 0, 0x5bd1e995)]
        F.loop("best_" + r, "w", when(op(r, V, S), put("s", V)), runs)
        F.loop("best_m_" + r, "w", when(op(r, S, V), put("s", V)), runs)
        F.loop("best_else_" + r, "ai", when(op(r, S, V), "(nop)", put("s", V)), runs)
    # of 64-bit elements, which no min or max of vectors takes
    for el in ("d", "al"):
        for r in ("gt_s", "lt_s", "ge_u", "le_u"):
            e = {"gt_s": -(1 << 63), "lt_s": (1 << 63) - 1, "ge_u": 0, "le_u": -1}[r]
            F.loop("best_%s_%s" % (el, r), el, when(op(r, V, S, "i64"), put("s", V)),
                   [(0, 40, 0, 0, e), (61, 72, 5, 0, e), (1, 20, 2, 0, 0x5bd1e9955bd1e995)], s="i64")
    # of bytes and halves in the wider type they are read to, from a start
    # that is none of theirs too, and of what is read to 64 bits
    for el, starts in (("b", (0, 255, 300, -7)), ("sb", (-128, 127, 300, -300)), ("h", (0, 65535, 70000, -7)),
                       ("sh", (-32768, 32767, 70000, -70000)), ("ab", (0, 255, 300, -7)), ("as", (-128, 127, 300, -300))):
        for r in ("gt_s", "lt_s", "gt_u", "lt_u"):
            n = 0 if el[0] in "sab" and el != "sh" else 60
            F.loop("best_%s_%s" % (el, r), el, when(op(r, V, S), put("s", V)),
                   [(0, 40, n, 0, e) for e in starts] + [(120, 140, 1, 0, starts[r[0] == "l"])])
            F.loop("best_long_%s_%s" % (el, r), el, when(op(r, "(i64.extend_i32_s %s)" % V, S, "i64"), put("s", "(i64.extend_i32_s %s)" % V)),
                   [(0, 40, n, 0, e) for e in starts[1:3]], s="i64")
    # of which none is on the far side of the lane's 0
    for el, top in (("b", 128), ("sb", 128), ("h", 32768), ("sh", 32768)):
        for r in ("gt_s", "lt_s", "gt_u", "lt_u"):
            low = op("and", V, c(top - 1)) if el in "bh" else op("xor", V, op("shr_s", V, c(top.bit_length() - 1)))
            for n, x in (("high", op("or", V, c(top if el in "bh" else -top))), ("low", low)):
                F.loop("best_%s_%s_%s" % (n, el, r), el, [put("v", x), when(op(r, V, S), put("s", V))],
                       [(0, 40, 0, 0, {"g": LOW if r[-1] == "s" else 0, "l": TOP if r[-1] == "s" else -1}[r[0]])])
    for r in ("gt_s", "lt_s", "gt_u", "lt_u"):
        for sg in "su":
            x = "(i64.extend_i32_%s %s)" % (sg, V)
            F.loop("best_long_w_%s_%s" % (sg, r), "w", when(op(r, x, S, "i64"), put("s", x)),
                   [(0, 40, 0, 0, e) for e in (0, -1, 1 << 31, 1 << 40)], s="i64")
    F.loop("best_where_long", "w", when(op("gt_s", "(i64.extend_i32_s %s)" % V, S, "i64"), put("s", "(i64.extend_i32_s %s)" % V) + put("c", I)),
           [(0, 40, 0, 0, LOW)], s="i64", stays=True)
    # of a value of the element, of two elements' lesser, of two ifs, and with
    # what is not kept written
    F.loop("best_of", "w", [put("v", op("xor", op("mul", V, c(5)), K)), when(op("lt_s", S, V), put("s", V))],
           [(0, 40, 0, 0x1234567, LOW)])
    F.loop("best_least", "w", [when(op("lt_s", W, V), put("v", W)), when(op("lt_s", S, V), put("s", V))],
           [(0, 40, 0, 0, LOW)], elem2="w2")
    F.loop("best_two", "w", [when(op("gt_s", V, S), put("s", V)), when(op("gt_s", W, S), put("s", W))],
           [(0, 40, 0, 0, LOW), (3, 9, 1, 0, 0)], elem2="w2")
    F.loop("best_both", "w", [when(op("gt_s", V, S), put("s", V)), when(op("lt_u", V, C), put("c", V))],
           [(0, 40, 0, 0, LOW)], first=put("c", c(-1)))
    F.loop("best_where", "ai", when(op("gt_s", V, S), put("s", V) + put("c", I)), [(0, 40, 0, 0, LOW), (3, 9, 1, 0, 1 << 30)])
    F.loop("best_last", "ai", when(op("le_u", V, S), put("s", V) + put("c", I)), [(0, 40, 0, 0, -1)])

    # --- how many
    for n, (el, cond, runs) in {
            "w": ("w", op("gt_s", V, K), [(0, 36, 0, 0, 7), (62, 71, 3, 1 << 30, 0)]),
            "w_eq": ("w", op("eq", op("and", V, c(3)), K), [(0, 36, 0, 1, 7)]),
            "w_ne": ("w", op("ne", op("and", V, c(3)), K), [(0, 36, 0, 1, 7)]),
            "b": ("b", op("lt_u", V, K), [(0, 40, 0, 100, -7), (120, 150, 3, 128, 0), (120, 125, 3, 300, 0), (120, 125, 3, -1, 0)]),
            "b_ne": ("b", op("ne", V, K), [(0, 40, 0, 0xB1, -7), (120, 150, 3, 128, 0)]),
            "sb": ("sb", op("lt_s", V, K), [(0, 40, 0, -100, -7), (120, 150, 3, 28, 0), (120, 125, 3, 200, 0), (120, 125, 3, -200, 0)]),
            "h": ("h", op("ge_u", V, K), [(0, 40, 0, 30000, -7), (60, 90, 3, 128, 0)]),
            "ai": ("ai", op("le_s", V, K), [(0, 40, 0, 30000, -7), (60, 90, 3, LOW, 0)]),
            "ab": ("ab", op("eq", op("and", V, c(7)), K), [(0, 40, 0, 3, -7), (120, 150, 3, 0, 0)]),
            "as": ("as", op("gt_s", V, K), [(0, 40, 0, 3, -7), (120, 150, 3, -90, 0)])}.items():
        F.loop("count_" + n, el, when(cond, more("s", "add", c(1))), runs)
        F.loop("count_not_" + n, el, when(cond, "(nop)", more("s", "add", c(1))), runs)
        F.loop("count_down_" + n, el, when(cond, more("s", "sub", c(1))), runs)
        F.loop("count_long_" + n, el, when(cond, more("s", "add", c(1, "i64"), "i64")), runs, s="i64")
    F.loop("count_three", "w", when(op("gt_s", V, K), more("s", "add", c(3))))
    F.loop("count_three_b", "b", when(op("gt_s", V, K), more("s", "add", c(3))), [(0, 40, 0, 99, 0), (120, 150, 1, 9, 0)])
    F.loop("count_d", "d", when(op("gt_s", V, K, "i64"), more("s", "add", c(1, "i64"), "i64")), s="i64", k="i64")
    F.loop("count_al", "al", when(op("lt_s", V, K, "i64"), more("s", "sub", c(1, "i64"), "i64")), s="i64", k="i64")
    # an i32 beside elements of 64 bits
    low = "(i32.wrap_i64 %s)" % V
    F.loop("count_low", "d", when(op("gt_s", V, K, "i64"), more("s", "add", c(1))), k="i64")
    F.loop("count_low_not", "al", when(op("eq", op("and", V, c(3, "i64"), "i64"), K, "i64"), "(nop)", more("s", "add", c(1))), [(0, 36, 0, 1, 7)], k="i64")
    F.loop("count_low_ne", "d", when(op("ne", op("and", V, c(3, "i64"), "i64"), K, "i64"), more("s", "sub", c(1))), [(0, 36, 0, 1, 7)], k="i64")
    # an i32's own compare, for which there are no lanes of 64 bits
    F.loop("some_by_low", "d", when(op("lt_u", op("add", low, c(5)), c(1 << 30)), more("s", "add", V, "i64")), s="i64", stays=True)
    F.loop("some_low", "d", when(op("gt_s", V, K, "i64"), more("s", "add", low)), k="i64")
    F.loop("some_low_either", "d", when(op("ne", op("and", V, c(3, "i64"), "i64"), K, "i64"), more("s", "add", low),
                                        more("s", "add", op("xor", "(i32.wrap_i64 %s)" % W, c(77)))), [(0, 36, 0, 1, 7), (62, 71, 3, 2, 0)], k="i64", elem2="d2")
    F.loop("low_all", "d", [more("s", "xor", op("sub", low, op("or", "(i32.wrap_i64 %s)" % W, c(5))))], elem2="d2")
    F.loop("count_each", "w", when(op("gt_s", V, K), more("s", "add", c(1)), more("c", "add", c(1))))
    F.loop("count_or_sum", "w", when(op("gt_s", V, K), more("s", "add", c(1)), more("c", "add", V)))
    F.loop("count_and_sum", "ai", when(op("gt_s", V, K), more("s", "add", c(1)) + more("c", "add", V)))

    # --- the sum of some
    for o, inv in (("add", None), ("sub", None), ("xor", None), ("or", None), ("and", None)):
        e = {"and": -1}.get(o, 11)
        runs = [(0, 36, 0, 0, e), (62, 71, 3, 1 << 30, e), (1, 9, 40, -(1 << 30), e)]
        F.loop("some_%s" % o, "w", when(op("gt_s", V, K), more("s", o, V)), runs)
        F.loop("some_%s_not" % o, "ai", when(op("gt_s", V, K), "(nop)", more("s", o, V)), runs)
        F.loop("some_%s_other" % o, "w", when(op("gt_s", W, K), more("s", o, V)), runs, elem2="w2")
        F.loop("some_%s_either" % o, "w", when(op("gt_s", W, K), more("s", o, V), more("s", o, W)), runs, elem2="w2")
        F.loop("some_%s_long" % o, "d", when(op("gt_s", V, K, "i64"), more("s", o, V, "i64")), runs, s="i64", k="i64")
    # with 1, which only a sum counts
    for o, e in (("and", -1), ("or", 6), ("xor", 6)):
        F.loop("some_%s_one" % o, "w", when(op("gt_s", V, K), more("s", o, c(1))), [(0, 36, 0, 0, e), (62, 71, 3, 1 << 30, e), (4, 9, 1, TOP, e)])
    F.loop("plus_minus", "w", when(op("lt_s", V, K), more("s", "sub", V), more("s", "add", V)))
    F.loop("minus_minus", "w", when(op("lt_s", V, K), more("s", "sub", V), more("s", "sub", c(9))))
    F.loop("way_of_three", "w", when(op("lt_s", V, K), more("s", "add", V) + more("s", "sub", W) + more("s", "add", c(7)),
                                     more("s", "add", W)), elem2="w2")
    F.loop("way_of_six", "w", when(op("lt_s", V, K), "".join(more("s", "add", op("xor", V, c(j))) for j in range(6))), stays=True)
    F.loop("way_mixed", "w", when(op("lt_s", V, K), more("s", "add", V) + more("s", "xor", W)), elem2="w2", stays=True)
    F.loop("way_mixed_past", "w", [when(op("lt_s", V, K), more("s", "add", V)), more("s", "xor", W)], elem2="w2", stays=True)
    F.loop("ways_split", "w", when(op("lt_s", V, K), more("s", "add", V), more("s", "xor", W)), elem2="w2", stays=True)
    F.loop("ifs_two", "w", [when(op("gt_s", V, K), more("s", "add", V)), when(op("lt_s", W, K), more("s", "sub", W))], elem2="w2")
    F.loop("ifs_five", "w", [when(op("gt_s", V, c(j << 29)), more("s", "add", op("xor", V, c(j)))) for j in range(-2, 3)])
    # ifs within ifs, more of them than v_shape has room for
    four = lambda j, x: when(op("gt_s", x, c(j << 28)), "".join(more("s", o, op("xor", x, c(4 * j + q))) for q, o in enumerate(("add", "sub") * 2)))
    F.loop("ifs_many", "w", when(op("gt_s", V, K), "".join(four(j, V) for j in range(4)), "".join(four(j, W) for j in range(4))),
           elem2="w2", stays=True)
    # what is no loop of vectors keeps its branches
    F.loop("ifs_stay", "w", [when(op("gt_s", V, K), when(op("lt_s", W, K), more("s", "add", op("xor", V, W)))),
                             more("c", "add", op("rem_u", V, op("or", W, c(1))))], elem2="w2", stays=True)
    # what no vector does is found out late: a number that is read past the
    # loop is one of its own still, when a loop ahead of it is unrolled and
    # equal numbers are looked for again
    F.loop("number_past", "w", [put("c", c(77)), when(op("gt_s", V, S), put("s", V)), more("u", "add", op("shr_u", V, W))],
           elem2="w2", after="u", stays=True, first="(loop $up (br_if $up (i32.lt_s (local.tee $u %s) (local.get $n))))" % op("add", U, c(1)))
    F.loop("ifs_kept", "w", [when(op("gt_s", V, K), when(op("lt_s", W, K), put("c", op("xor", V, W)))),
                             more("s", "add", op("rem_u", V, op("or", W, c(1))))], elem2="w2", stays=True)
    F.loop("if_between", "w", [more("s", "add", V), when(op("gt_s", W, K), more("s", "add", W)), more("s", "sub", c(3))], elem2="w2")
    # summed in a wider type
    for el, t in (("w", "i64"), ("ai", "i64"), ("b", "i32"), ("sb", "i32"), ("h", "i32"), ("sh", "i32"), ("ab", "i64"), ("as", "i64"),
                  ("sh", "i64")):
        runs = [(0, 40, 0, 90, -5), (100, 140, 1, -20, 0)]
        for sg in "su" if t == "i64" and el in ("w", "ai") else "s":
            x = "(i64.extend_i32_%s %s)" % (sg, V) if t == "i64" else V
            F.loop("wide_%s_%s%s" % (el, t[1:], sg), el, when(op("gt_s", V, K), more("s", "add", x, t)), runs, s=t)
            F.loop("wide_%s_%s%s_not" % (el, t[1:], sg), el, when(op("gt_s", V, K), "(nop)", more("s", "sub", x, t)), runs, s=t)
    F.loop("wide_du", "du", when(op("gt_u", V, K, "i64"), more("s", "add", V, "i64")), [(0, 40, 0, 1 << 30, 0)], s="i64", k="i64")
    F.loop("wide_either", "w", when(op("gt_s", W, K), more("s", "add", "(i64.extend_i32_s %s)" % V, "i64"),
                                    more("s", "add", "(i64.extend_i32_s %s)" % W, "i64")), s="i64", elem2="w2")
    F.loop("wide_signs", "w", when(op("gt_s", W, K), more("s", "add", "(i64.extend_i32_s %s)" % V, "i64"),
                                   more("s", "add", "(i64.extend_i32_u %s)" % W, "i64")), s="i64", elem2="w2", stays=True)
    # (made, so that no load extends them)
    F.loop("wide_signs_made", "w", when(op("gt_s", W, K), more("s", "add", "(i64.extend_i32_s %s)" % op("xor", V, c(5)), "i64"),
                                        more("s", "add", "(i64.extend_i32_u %s)" % op("xor", W, c(5)), "i64")), s="i64", elem2="w2", stays=True)
    F.loop("wide_signs_two", "sb", [more("s", "add", V), more("s", "add", W)], [(0, 40, 0, 0, 0), (120, 130, 0, 0, 0)], elem2="b2", stays=True)
    F.loop("wide_sign_own", "sb", more("s", "add", "(i64.extend_i32_u %s)" % V, "i64"), [(0, 40, 0, 0, 0)], s="i64", stays=True)
    F.loop("wide_const", "b", when(op("gt_s", V, K), more("s", "add", V), more("s", "add", c(200))), [(0, 40, 0, 90, -5)])
    F.loop("wide_const_far", "b", when(op("gt_s", V, K), more("s", "add", V), more("s", "add", c(300))), [(0, 40, 0, 90, -5)], stays=True)
    F.loop("wide_const_less", "sb", when(op("gt_s", V, K), more("s", "add", V), more("s", "add", c(-100))), [(0, 40, 0, 9, -5)])
    F.loop("wide_const_both", "sb", when(op("gt_s", V, K), more("s", "add", V), more("s", "add", c(100))), [(0, 40, 0, 9, -5)])
    F.loop("wide_const_sign", "sb", when(op("gt_s", V, K), more("s", "add", V), more("s", "add", c(200))), [(0, 40, 0, 9, -5)], stays=True)

    # --- conditions
    both = lambda x, y: op("and", x, y)
    either = lambda x, y: op("or", x, y)
    no = lambda x: "(i32.eqz %s)" % x
    p, q = op("gt_s", V, K), op("lt_u", W, V)
    pn, qn = op("ne", op("and", V, c(1)), c(0)), op("ne", op("and", W, c(1)), c(0))
    v3, w3 = op("ne", op("and", V, c(3)), K), op("ne", op("and", W, c(3)), K)
    for n, cond in {"and": both(p, q), "or": either(p, q), "and_first_ne": both(v3, q), "and_last_ne": both(p, w3), "and_both_ne": both(v3, w3),
                    "or_first_ne": either(v3, q), "or_last_ne": either(p, w3), "or_both_ne": either(v3, w3), "nand": no(both(p, q)), "nor": no(either(p, q)),
                    "and_ne1": both(pn, q), "and_ne2": both(p, qn), "and_ne": both(pn, qn), "or_ne1": either(pn, q),
                    "or_ne2": either(p, qn), "or_ne": either(pn, qn), "and_or": both(either(p, qn), op("gt_s", W, c(0))),
                    "not_ne": both(no(pn), no(q)), "same": either(p, p)}.items():
        runs = [(0, 36, 0, 1, 0), (62, 71, 3, 2, 0)] if n.endswith("_ne") and "_ne" in n[3:] else None
        F.loop("cond_%s" % n, "w", when(cond, more("s", "add", V)), runs, elem2="w2")
        F.loop("cond_%s_count" % n, "w", when(cond, more("s", "add", c(1))), runs, elem2="w2")
    # a bit of what the condition chose, which is not the condition
    F.loop("cond_then_bit", "w", more("s", "add", op("and", "(select %s %s %s)" % (V, c(0), p), c(1))))
    F.loop("cond_set", "w", when(op("and", V, c(4)), more("s", "add", V)))
    F.loop("cond_clear", "w", when(no(op("and", V, c(4))), more("s", "add", V)))
    F.loop("cond_set_count", "w", when(op("and", V, c(4)), more("s", "add", c(1))))
    F.loop("cond_clear_count", "w", when(no(op("and", V, c(4))), more("s", "add", c(1))))
    F.loop("cond_value", "b", when(op("and", V, c(6)), more("s", "add", c(1))), [(0, 40, 0, 0, 0), (120, 140, 0, 0, 0)])
    F.loop("cond_value_d", "d", when("(i64.eqz %s)" % op("and", V, c(12, "i64"), "i64"), more("s", "add", V, "i64")), s="i64")
    F.loop("cond_mixed", "w", when(both(op("and", V, c(4)), q), more("s", "add", V)), elem2="w2")
    F.loop("cond_xor", "w", when(op("xor", p, q), more("s", "add", V)), elem2="w2")
    # letters and digits: a number of a range as it is asked in one compare,
    # and what the lane's own bits may answer wrongly
    span = lambda lo, n, r="lt_u", x=V: op(r, op("sub", x, c(lo)), c(n))
    full = [(0, 40, 0, 0, 0), (240, 257, 0, 0, 0)]
    F.loop("range_lower", "b", when(span(97, 26), more("s", "add", c(1))), full)
    F.loop("range_other", "ab", when(span(97, 26, "ge_u"), more("s", "add", c(1))), [(0, 40, 0, 0, 0), (240, 256, 0, 0, 0)])
    F.loop("range_words", "b", when(span(97, 26), more("s", "add", c(2)), when(span(48, 10), more("s", "add", c(1)))), full)
    F.loop("range_kinds", "b", when(span(97, 26), more("s", "add", c(2)),
                                    when(span(48, 10), more("s", "add", c(1)), when(span(65, 26), more("s", "add", c(3)), more("s", "sub", c(5))))), full)
    F.loop("range_sum", "sb", when(span(-20, 90, "le_u"), more("s", "add", V)), full)
    F.loop("range_halves", "h", when(span(1000, 60000, "gt_u"), more("s", "add", V)), full)
    F.loop("range_upper", "b", ["(i32.store8 %s %s)" % (at(32768, 0), "(select %s %s %s)" % (op("sub", V, c(32)), V, span(97, 26)))], full)
    # (x - lo <u n: for a byte while lo + n is 256 at most, for a signed one
    # 128; for a sum that goes past the top not at all; nor for an n that is
    # no byte itself, though every byte is less)
    for n, el, lo, k_, r in (("last", "b", 200, 56, "lt_u"), ("over", "b", 200, 57, "lt_u"), ("last_le", "b", 200, 55, "le_u"),
                             ("over_le", "b", 200, 56, "le_u"), ("last_s", "sb", 100, 28, "lt_u"), ("over_s", "sb", 100, 29, "lt_u"),
                             ("past", "b", -1, 40, "lt_u"), ("low_s", "sb", -128, 60, "lt_u"), ("lower_s", "sb", -129, 60, "lt_u"),
                             ("all", "b", 1, 255, "lt_u"), ("most_s", "sb", -128, 255, "lt_u"), ("whole_le", "sb", -128, 255, "le_u"),
                             ("whole", "sb", -128, 256, "lt_u"), ("whole_ge", "sb", -128, 256, "ge_u"), ("whole_h", "sh", -32768, 65536, "lt_u")):
        F.loop("range_" + n, el, when(span(lo, k_, r), more("s", "add", c(1))), full,
               stays=n in ("over", "over_le", "over_s", "past", "lower_s", "whole", "whole_ge", "whole_h"))
    # what is no such range: a signed compare, and a number that is no byte
    F.loop("range_signed", "b", when(span(97, 26, "lt_s"), more("s", "add", c(1))), full, stays=True)
    F.loop("range_times", "b", when(span(97, 26, "lt_u", op("mul", V, c(3))), more("s", "add", c(1))), full, stays=True)
    # two numbers the loop does not change, the second a byte or not
    F.loop("limits_two", "b", when(both(op("ne", V, K), op("ne", V, U)), more("s", "add", c(1))),
           [(240, 257, 0, 5, 0), (240, 257, 0, 17, 0), (240, 257, 0, 300, 0)], first=put("u", op("xor", K, c(300))))
    # one number that bytes are compared with in their own lanes and in the
    # wider ones of a product, which it may fit alone
    sb2 = lambda more=0: "(i32.load8_s %s)" % at(4096, 0, more)
    F.loop("limit_widths", "sb", ["(i32.store8 %s %s)" % (at(32768, 0), op("shr_u", op("add",
               op("mul", "(select %s %s %s)" % (V, sb2(), op("gt_s", K, sb2(320))), sb2()),
               "(select %s %s %s)" % (c(1000), c(7), op("lt_s", V, K))), c(8)))],
           [(240, 257, 0, e, 0) for e in (100, 127, 128, 200, 300, -129, -300)])
    F.loop("range_word", "w", when(span(97, 26), more("s", "add", c(1))))
    # written, and not kept
    F.loop("store_and", "w", ["(i32.store %s %s)" % (at(32768, 2), "(select %s %s %s)" % (V, W, both(p, q)))], elem2="w2")
    F.loop("store_zero", "w", ["(i32.store %s %s)" % (at(32768, 2), "(select %s %s %s)" % (V, c(0), p))])
    F.loop("store_zero_not", "w", ["(i32.store %s %s)" % (at(32768, 2), "(select %s %s %s)" % (c(0), V, p))])
    F.loop("store_truth", "w", ["(i32.store %s %s)" % (at(32768, 2), both(pn, q))], elem2="w2")
    F.loop("store_eqz", "w", ["(i32.store %s %s)" % (at(32768, 2), no(op("and", V, c(6))))])
    # one number in lanes of two widths
    F.loop("store_halves", "b", ["(i32.store8 %s %s)" % (at(32768, 0), op("add", V, c(5))),
                                 "(i32.store8 %s %s)" % (at(32768, 0, 320), op("shr_u", op("add", op("mul", V, W), c(5)), c(8)))],
           [(0, 40, 0, 0, 0), (240, 257, 0, 0, 0)], elem2="b2")
    F.loop("store_clamp", "w", [when(op("gt_s", V, c(1 << 28)), put("v", c(1 << 28))), when(op("lt_s", V, c(-77)), put("v", c(-77))),
                                "(i32.store %s %s)" % (at(32768, 2), V)])
    F.loop("store_some", "w", [when(p, "(i32.store %s %s)" % (at(32768, 2), V) + more("s", "add", c(1)))])
    F.loop("store_inner", "w", [when(p, when(op("lt_s", W, K), "(i32.store %s %s)" % (at(32768, 2), V) + more("s", "add", V)))],
           elem2="w2", stays=True)

    # one condition for several values, which are chosen by one mask: also by
    # one that is set where it does not hold, and beside the condition's
    # number; conditions each of which is made of two of the row before it;
    # and more values than a loop mostly has, with one read twice at each step
    store = lambda j, x: "(i32.store %s %s)" % (at(32768, 2, 160 * j), x)
    pick = lambda x, y, z: "(select %s %s %s)" % (x, y, z)
    for n, cond in (("and", both(p, q)), ("ne", op("ne", V, K)), ("nand", no(both(v3, q)))):
        F.apart("shared_" + n, "w", [store(0, pick(V, W, cond)), store(1, pick(W, V, cond)), store(2, pick(c(7), V, cond))], elem2="w2")
        F.apart("shared_number_" + n, "w", [store(0, cond), store(1, pick(W, V, cond)), store(2, op("add", cond, W))], elem2="w2")
        F.apart("shared_number_last_" + n, "w", [store(1, pick(W, V, cond)), store(0, cond)], elem2="w2")
    row = [op("lt_s", V, K), op("lt_s", W, U), op("lt_s", op("xor", V, W), c(77))]
    for i in range(5):
        row = [op("or" if (i + j) % 2 else "and", row[j], row[(j + 1) % 3]) for j in range(3)]
    F.apart("shared_rows", "w", [store(0, pick(V, W, both(row[0], row[1])))], elem2="w2", first=put("u", op("xor", K, c(1 << 29))))
    many, power, x = [op("xor", V, c(77 * j + 5)) for j in range(64)], W, low
    while len(many) > 1:
        many = [op("add", *two) for two in zip(many[::2], many[1::2])]
    for j in range(6):
        power = op("mul", power, power)
    F.apart("shared_many", "w", [store(0, many[0]), store(1, power)], elem2="w2")
    # (an i32 beside elements of 64 bits: its lanes' high halves are anything,
    # which a sum may leave so, and a compare not)
    for j in range(4):
        x = op("xor", x, op("add", x, c(77 * j + 5)))
    F.apart("shared_low", "d", [more("s", "add", x)])
    F.apart("shared_low_compared", "d", [more("s", "add", op("xor", low, c(5))), when(op("lt_s", op("xor", low, c(5)), K), more("c", "add", c(1)))], stays=True)

    # --- what the way reads itself, and does
    F.loop("way_reads", "w", when(op("gt_s", V, K), put("w", ELEM["w2"][1]) + more("s", "add", W)), elem2="w2")
    F.loop("way_reads_again", "w", when(op("gt_s", ELEM["w"][1], K), more("s", "add", ELEM["w"][1])), v=False)
    F.loop("way_reads_ai", "ai", when(op("gt_s", ELEM["ai"][1], K), more("s", "add", ELEM["ai"][1])), v=False)
    F.loop("way_squares", "w", when(op("gt_s", V, K), more("s", "add", op("mul", V, V)), more("s", "add", op("shl", V, c(3)))))

    # --- two elements a round
    pair = [put("v", "(i32.load %s)" % at(1024, 3)), put("w", "(i32.load %s)" % at(1024, 3, 4))]
    F.loop("pair_best", "w", pair + [when(op("gt_s", V, S), put("s", V)), when(op("gt_s", W, S), put("s", W))],
           [(0, 40, 0, 0, LOW), (3, 9, 1, 0, 0)], v=False)
    F.loop("pair_count", "w", pair + [when(op("gt_s", x, K), more("s", "add", c(1))) for x in (V, W)], v=False)
    F.loop("pair_some", "w", pair + [when(op("gt_s", x, K), more("s", "add", x)) for x in (W, V)], v=False)
    # each its own number, and each its own kind of condition
    F.loop("pair_numbers", "w", pair + [more("s", "add", op("xor", V, c(5))), more("s", "add", op("xor", W, c(0x1234567)))], v=False)
    F.loop("pair_still", "w", pair + [more("s", "add", op("xor", V, K)), more("s", "add", op("xor", W, U))], [(0, 36, 0, 0x1234, 0), (62, 71, 3, -9, 0)],
           first=put("u", op("mul", K, c(77))), v=False)
    F.loop("pair_ways", "w", pair + [when(op("gt_s", V, c(1 << 28)), more("s", "add", op("xor", V, c(5)))),
                                     when(op("gt_s", W, c(-(1 << 29))), more("s", "add", op("xor", W, c(9))))], v=False)
    bpair = [put("v", "(i32.load8_u %s)" % at(1024, 1)), put("w", "(i32.load8_u %s)" % at(1024, 1, 1))]
    F.loop("pair_bytes", "b", bpair + [more("s", "add", op("and", V, c(15))), more("s", "add", op("and", W, c(240)))], [(0, 40, 0, 0, 0), (110, 120, 1, 0, 0)], v=False)
    F.loop("pair_kinds", "w", pair + [when(both(op("gt_s", V, K), op("lt_s", V, c(1 << 30))), more("s", "add", V)),
                                      when(either(op("gt_s", W, K), op("lt_s", W, c(-(1 << 30)))), more("s", "add", W))], v=False, stays=True)
    F.loop("pair_zero", "w", pair + [when(op("and", V, c(4)), more("s", "add", V)), when(no(op("and", W, c(4))), more("s", "add", W))], v=False, stays=True)
    F.loop("pair_less", "w", pair + [when(op("gt_s", V, K), more("s", "add", V)), when(op("gt_s", W, K), more("s", "sub", W))],
           v=False, stays=True)
    F.loop("pair_twice", "w", pair + [when(op("gt_s", x, K), more("s", o, x)) for o in ("add", "sub") for x in (V, W)] +
           [more("s", "add", op("xor", x, c(5))) for x in (V, W)], v=False)

    # the greatest of numbers that are often equal, and its place, u and u + 1 for the two: each kept in an order
    # of its own, and in vectors only where both go from the first element to the second
    few = [put(x, op("shr_u", "(i32.load %s)" % at(4096, 3, m), c(30))) for x, m in (("v", 0), ("w", 4))]
    for name, vals, places, rel in (("pair_place", "vw", "vw", "gt_s"), ("pair_place_last", "vw", "vw", "ge_s"),
                                    ("pair_place_back", "wv", "wv", "gt_s"), ("pair_place_vals", "wv", "vw", "gt_s"),
                                    ("pair_place_idx", "vw", "wv", "gt_s")):
        F.loop(name, "w", few +
               [put("s", "(select (local.get $%s) %s (local.tee $%s %s))" % (x, S, x, op(rel, "(local.get $%s)" % x, S))) for x in vals] +
               [put("c", "(select %s %s (local.get $%s))" % (op("add", U, c("vw".index(x))), C, x)) for x in places] +
               [more("u", "add", c(2))], [(0, 36, 0, 0, -1), (0, 9, 44, 0, -1), (1, 20, 25, 0, 1), (1, 5, 0, 0, 3)], v=False,
               stays=vals + places != "vwvw")

    # --- a round that fills a vector, in lanes twice as wide: each half has its own numbers
    F.loop("round_bytes", "b", ["(i32.store8 %s (i32.shr_u (i32.add (i32.mul (i32.load8_u %s) (i32.const 77)) (i32.const %d)) (i32.const 8)))"
                                % (at(32768, 4, j), at(1024, 4, j), 37 * j + 11) for j in range(16)], v=False)
    F.loop("round_halves", "h", ["(i32.store16 %s (i32.shr_u (i32.add (i32.mul (i32.load16_u %s) (i32.const 77)) (i32.const %d)) (i32.const 5)))"
                                 % (at(32768, 4, 2 * j), at(1024, 4, 2 * j), 3701 * j + 11) for j in range(8)], v=False)
    F.loop("round_half", "b", ["(i32.store8 %s (i32.shr_u (i32.add (i32.mul (i32.load8_u %s) (i32.const 77)) (i32.const %d)) (i32.const 8)))"
                               % (at(32768, 3, j), at(1024, 3, j), 37 * j + 11) for j in range(8)], v=False)

    # --- a limit asked of in lanes twice as wide by a term, and in the loop's own by a factor
    for name, el, sh, st, other, ks in (("limit_bytes", "b", 0, "i32.store8", 1000, (100, 300, 255, 256, -1)),
                                        ("limit_signed", "sb", 0, "i32.store8", 1000, (100, 300, -300, -128)),
                                        ("limit_halves", "h", 1, "i32.store16", 100000, (30000, 70000, 65535, 65536))):
        over = op("gt_s" if el == "sb" else "gt_u", V, K)
        F.loop(name, el, "(%s %s (i32.shr_u (i32.add (i32.mul (select (i32.const 5) %s %s) (i32.const 77)) (select (i32.const %d) (i32.const 3) %s)) (i32.const %d)))"
               % (st, at(32768, sh), V, over, other, over, 8 << sh), [(62, 71, 3, k, 0) for k in ks])

    # --- no ifs: several terms, and differences
    F.loop("less", "w", more("s", "sub", V))
    F.loop("less_wide", "b", more("s", "sub", V), [(0, 40, 0, 0, 5), (120, 140, 2, 0, 5)])
    F.loop("terms_two", "w", [more("s", "add", V), more("s", "add", W)], elem2="w2")
    F.loop("terms_four", "w", [more("s", o, op("xor", x, c(3))) for o in ("add", "sub") for x in (V, W)], elem2="w2")
    F.loop("terms_wide", "b", [more("s", "add", V), more("s", "sub", W), more("s", "add", op("eq", V, c(9)))],
           [(0, 40, 0, 0, 5), (120, 140, 2, 0, 5)], elem2="b2")
    F.loop("terms_mul", "sh", [more("s", "add", op("mul", V, V)), more("s", "sub", op("mul", V, "(i32.load16_s %s)" % at(4096, 1)))],
           [(0, 40, 0, 0, 5)])
    F.loop("terms_xor", "w", [more("s", "xor", V), more("s", "xor", op("shl", V, c(5)))])

    # --- what is no such thing
    F.loop("not_by_itself", "w", when(op("lt_s", S, K), more("s", "add", V)), stays=True)
    F.loop("not_read_too", "w", [when(p, more("s", "add", V)), "(i32.store %s %s)" % (at(32768, 2), S)], stays=True)
    F.loop("not_the_same", "w", when(p, put("s", op("add", V, W)), more("s", "add", V)), elem2="w2", stays=True)
    F.loop("not_twice", "w", when(p, more("s", "add", S)), stays=True)
    F.loop("not_less_from", "w", put("s", op("sub", V, S)), stays=True)
    F.loop("not_from_less", "w", when(p, put("s", op("sub", V, S))), stays=True)

    # --- the sum of the way not taken, read past the loop
    F.loop("past_sum", "w", [put("u", op("add", S, V)), when(p, put("s", U))], after="u", stays=True)
    # --- tests that leave, beside
    F.loop("leaves_count", "w", when(p, more("s", "add", c(1))), [(0, 36, 0, 0, 0), (45, 60, 0, 0, 0)],
           ends="(br_if $done (i32.ge_u %s (i32.const 50)))" % I)
    F.loop("leaves_best", "ai", when(op("gt_s", V, S), put("s", V)), [(0, 36, 0, 0, LOW), (45, 60, 0, 0, LOW)],
           ends="(br_if $done (i32.ge_u %s (i32.const 50)))" % I)

    # --- whole numbers in floats: sums of some under -ffloat-reassoc
    for el, t in (("f", "f64"), ("g", "f32")):
        F.loop("float_%s" % el, el, when(op("gt", V, K, t), more("s", "add", V, t)), [(0, 36, 0, 1, 3), (62, 71, 1, -70, 0)],
               s=t, k=t, stays=True)
        F.loop("float_%s_either" % el, el, when(op("gt", V, K, t), more("s", "add", V, t), more("s", "add", c(3, t), t)),
               [(0, 36, 0, 1, 3)], s=t, k=t, stays=True)
        F.loop("float_%s_count" % el, el, when(op("gt", V, K, t), more("c", "add", c(1))), [(0, 36, 0, 1, 3)], k=t)
    return F


HEAD = r""";; Vectorised loops that keep a value with an if (opt.c v_shape, and
;; vectorize_one's reductions and v_mask).  Every function runs a loop of n
;; rounds for each n from one number to another, over elements from a third one,
;; with a number k the loop does not change and the value s starts from, and
;; hashes what s and a second value were left as.  From test/gen_vec_ifs.py;
;; wateval.py, an interpreter, works out the answers.
;;
;;   best_*      if (v rel s) s = v: each relation, s first (m), kept where it
;;               does not hold (else), of two elements and with its place; of
;;               elements of 64 bits (d, al), of 8 and 16 in an i32, from a
;;               start that is none of theirs too, and in an i64 (long)
;;   count_*     if (..) s++ of words, bytes, halves and arrays: where it holds
;;               and where not, down, and in an i64
;;   some_*      if (..) s op= v: of the element compared, of another (other),
;;               one either way, and in an i64
;;   *low*       an i32 kept beside elements of 64 bits
;;   plus_minus minus_minus way_* ways_* ifs_* if_*
;;               ways that add and take away, of several operations, and
;;               several ifs a round
;;   wide_*      elements summed in a wider type
;;   cond_*      two compares, both or either, their opposites, and values
;;               that are no compare; store_* the same for what is written
;;   pair_*      two elements a round
;;   round_*     a round that fills a vector, or half of one
;;   limit_*     a number of the loop's compared in lanes of two widths
;;   shared_*    a condition, or a value, that several others read, in a loop
;;               of n rounds from an element on, alone in its function
;;   less* terms_*
;;               no ifs: differences, and several terms for each lane
;;   not_*       what is no reduction
;;   past_sum leaves_*
;;               a way's sum read past the loop, and loops that tests leave
;;   float_*     whole numbers in floats, summed in vectors only where
;;               -ffloat-reassoc allows it
;;
;; What the masks are made into: a count takes the mask away from the sum, a
;; sum of some is an and or a bic, one vector serves each number, one mask each
;; condition, and a loop that is not vectorised keeps its branches.
;;
;; stats -O2 a64: vectorised=%s
;; shape: count_w \sand\.16b\s=0
;; shape: count_w \ssub\.4s\s=5
;; shape: count_w_ne \ssub\.4s\s=5
;; shape: count_not_w \s(and|bic)\.16b\s=0
;; shape: cond_and_count \ssub\.4s\s=5
;; shape: some_add_long \sand\.16b\s=5
;; shape: some_add_not \sbic\.16b\s=5
;; shape: range_kinds \sdup\.16b\s=10
;; shape: shared_and \scm(gt|hi)\.4s\s=10
;; shape: shared_ne \scmeq\.4s\s=5
;; shape: shared_rows \scmgt\.4s\s=15
;; shape: shared_many \smul\.4s\s=30
;; shape: shared_low \seor\.16b\s=20
;; shape: ifs_stay \scsel\s=0
;; shape: ifs_kept \scsel\s=0
;;
;; flags: -O2 -fexact-trap
;; flags: -O3 -ffloat-reassoc
;; flags: -O2 -fno-ifconv -fno-unroll
;;
"""


def main(path):
    F = functions()
    text = "(module\n" + PRE + "\n".join(F.text) + ")\n"
    m = wateval.Module(text)
    lines = [";; run: %s => %s" % (" ".join(map(str, r)), m.answer(*r)) for r in F.runs]
    print("%d functions, %d not in vectors" % (len(F.text), len(F.stays)))
    with open(path, "w") as fh:
        fh.write(HEAD % (sys.argv[2] if len(sys.argv) > 2 else "0") + "\n".join(lines) + "\n" + text)


if __name__ == "__main__":
    main(sys.argv[1])
