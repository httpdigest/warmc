#!/usr/bin/env python3
"""Generates test/cases_opt/known_most.wat: values of which the most they can
be is known, compared with numbers about it, widened, and divided by their
sign.  The answers are Python's."""
import sys

HEAD = """\
;; What the most a value can be decides (opt.c fold_cmp_most, pass_div_sign,
;; pass_ext_sign), and regalloc.inc's w_written for what loads leave.
;;
;;   REL_VALUE_N  value rel number N of its kind: 0, the most it can be less 1,
;;                that, 1 more, -1 and the least number there is.  It is a
;;                compare where some of what the value can be are on either
;;                side, and a constant elsewhere; mREL_* has the number first.
;;   long_*       widened by its sign, which costs nothing where there is none
;;   wide_*       what a load of a field, an element or a length has made,
;;                widened without one: the load has done that already
;;   div_* rem_*  of a counter, a mask, a length, or what a test has let by:
;;                a shift and a mask where it cannot be negative; *_may where
;;                it can, and *_down by a number below 0: signed as written
;;
;; $all calls each function of a value through a table that others may write
;; to, and hashes what they say.
;;
"""
REL = {"lt": lambda x, y: x < y, "le": lambda x, y: x <= y, "gt": lambda x, y: x > y, "ge": lambda x, y: x >= y}
F, SHAPES = [], []          # (name, i32 or i64, body, the answer for $x), and the shape lines


def wrap(x, b, signed):
    x &= (1 << b) - 1
    return x - (1 << b) if signed and x >> (b - 1) else x


def add(name, res, body, fn, shape=None):
    F.append((name, res, body, fn))
    if shape:
        SHAPES.append(";; shape: %s %s" % (name, shape))


def say(name, body, fn, shape=None):
    """A compare's 0 or 1, with a number of the function's own: functions of
    one constant would be one function."""
    k = len(F)
    add(name, "i32", "(i32.add (i32.shl %s (i32.const 12)) (i32.const %d))" % (body, k), lambda x: (fn(x) << 12) + k, shape)


def functions():
    X, L = "(global.get $x)", "(global.get $l)"
    values = [("byte", 32, 255, "(i32.load8_u (i32.const 64))", lambda x: x & 255),
              ("mask", 32, 1023, "(i32.and %s (i32.const 1023))" % X, lambda x: x & 1023),
              ("half", 32, 0x7fffffff, "(i32.shr_u %s (i32.const 1))" % X, lambda x: (x & 0xffffffff) >> 1),
              ("top", 32, 0xfffffff0, "(i32.and %s (i32.const -16))" % X, lambda x: x & 0xfffffff0),
              ("lmask", 64, 1023, "(i64.and %s (i64.const 1023))" % L, lambda x: x & 1023),
              ("lhalf", 64, (1 << 63) - 1, "(i64.shr_u %s (i64.const 1))" % L, lambda x: (wrap(x, 32, True) & (1 << 64) - 1) >> 1)]
    for v, b, most, text, fn in values:
        numbers = (0, most - 1, most, most + 1, -1, -(1 << (b - 1)))
        for rel, holds in REL.items():
            for sg in "su":
                for k, n in enumerate(numbers):
                    s = sg == "s"
                    # (what the value can be: these say all there is to say, as the compare is monotonic between them)
                    can = [0, 1, most - 1, most] if most >> (b - 1) == 0 or not s else [0, 1, (1 << (b - 1)) - 16, -(1 << (b - 1)), -16]
                    ways = {holds(wrap(x, b, s), wrap(n, b, s)) for x in can}
                    say("%s_%s_%s_%d" % (rel, sg, v, k), "(i%d.%s_%s %s (i%d.const %d))" % (b, rel, sg, text, b, wrap(n, b, True)),
                        lambda x, fn=fn, b=b, s=s, n=n, holds=holds: int(holds(wrap(fn(x), b, s), wrap(n, b, s))),
                        r"\s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0" if len(ways) == 1 else None)
        for rel, back in (("lt", "gt"), ("ge", "le")):
            say("m%s_%s" % (rel, v), "(i%d.%s_u (i%d.const %d) %s)" % (b, rel, b, wrap(most, b, True), text),
                lambda x, fn=fn, most=most, rel=rel: int(REL[rel](most, fn(x))), r"\s(cmp|cset|cinc|tst)\s=0")
        if b == 32:
            s = most >> 31
            add("long_" + v, "i64", "(i64.extend_i32_s %s)" % text, lambda x, fn=fn: wrap(fn(x), 32, True), r"\ssxtw\s=%d" % s)
    add("long_signed", "i64", "(i64.extend_i32_s (i32.shr_s %s (i32.const 1)))" % X, lambda x: wrap(x, 32, True) >> 1, r"\ssxtw\s=1")


VALUES = (0, 1, 5, 254, 255, 256, 1022, 1023, 1024, 0x7fffffff, 0x80000000, 0xfffffff0, 0xffffffff)


def rem(x, y):
    """wasm's rem_s"""
    r = abs(x) % abs(y)
    return -r if x < 0 else r


def loops():
    """Functions of their own, with a loop or a test: (text, runs)"""
    out = []

    def fn(name, body, runs, *shapes, params="(param $n i32) (param $k i32)", res="i64"):
        out.append('  (func $%s (export "%s") %s (result %s) (local $i i32) (local $j i64) (local $h i64)\n    %s)' % (name, name, params, res, body))
        SHAPES.extend(";; %s: %s %s" % (kind, name, s) for kind, s in shapes)
        for args, answer in runs:
            RUNS.append(";; run: %s %s => %s" % (name, " ".join(map(str, args)), "trap: " + answer if isinstance(answer, str) else "%s:%d" % (res, answer)))

    mix = "(local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s %s)))"
    lmix = "(local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) %s))"

    def h(vs):
        a = 0
        for v in vs:
            a = (a * 31 + v) & (1 << 64) - 1
        return wrap(a, 64, True)

    count = """(local.set $i %s)
    (block $out (loop $l
      (br_if $out (i32.%s (local.get $i) (local.get $n)))
      %s
      (local.set $i (i32.add (local.get $i) (i32.const %d)))
      (br $l)))
    (local.get $h)"""
    I = "(local.get $i)"
    q = lambda op, y, x=I: "(i32.%s %s %s)" % (op, x, y)
    for op, f in (("rem_s", rem), ("div_s", lambda x, y: (abs(x) // abs(y)) * (1 if (x < 0) == (y < 0) else -1))):
        o = op[:3]
        for d in (8, 10):
            y = "(i32.const %d)" % d
            # (the loops are unrolled by four, and one round is left over)
            fn("%s_count_%d" % (o, d), count % ("(i32.const 0)", "ge_s", mix % q(op, y), 1),
               [((n, 0), h(f(i, d) for i in range(max(n, 0)))) for n in (-3, 0, 1, 7, 40)], ("loop", r"\s(smull|asr)\s=0"))
            fn("%s_from_may_%d" % (o, d), count % ("(local.get $k)", "ge_s", mix % q(op, y), 1),
               [((n, k), h(f(i, d) for i in range(k, n))) for n, k in ((9, -20), (30, 3))],
               ("loop", r"\s(smull|asr)\s=%d" % (5 if op == "rem_s" and d == 8 else 10)))
        # a counter that goes past the greatest number
        fn("%s_wraps_may" % o, count % ("(i32.const 0)", "eq", mix % q(op, "(i32.const 8)", "(i32.add %s (i32.const 3))" % I), 1 << 28),
           [((-(1 << 31) + (3 << 28), 0), h(f(wrap(i * (1 << 28) + 3, 32, True), 8) for i in range(11)))], ("loop", r"\sasr\s=%d" % (5 if o == "rem" else 10)))
        fn("%s_down" % o, count % ("(i32.const 0)", "ge_s", mix % q(op, "(i32.const -8)"), 1),
           [((40, 0), h(f(i, -8) for i in range(40)))])
        fn("%s_len" % o, "(i64.extend_i32_s %s)" % q(op, "(i32.const 4)", "(array.len (array.new_default $a (local.get $n)))"),
           [((n, 0), f(n, 4)) for n in (0, 3, 4, 23)])
        # behind a test, and on its other side
        fn("%s_tested" % o, "(if (i32.ge_s (local.get $n) (i32.const 0)) (then (return (i64.extend_i32_s %s))))\n    (i64.extend_i32_s %s)"
           % (q(op, "(i32.const 16)", "(local.get $n)"), q(op, "(i32.const 16)", "(local.get $n)")),
           [((n, 0), f(n, 16)) for n in (-33, -1, 0, 15, 47)], ("shape", r"\sadd\s=1"))
        # by a number that is not known: neither below 0, then one that may be
        fn("%s_by_byte" % o, count % ("(i32.const 0)", "ge_s", mix % q(op, "(i32.load8_u (local.get $k))"), 1),
           [((9, 65), h(f(i, 5) for i in range(9))), ((9, 66), "integer divide by zero"), ((0, 66), 0)],
           ("shape", r"\ssdiv\s=0"), ("shape", r"\sudiv\s=5"))
        fn("%s_by_may" % o, count % ("(i32.const 0)", "ge_s", mix % q(op, "(local.get $k)"), 1),
           [((9, k), h(f(i, k) for i in range(9))) for k in (5, -5, -1)] + [((9, 0), "integer divide by zero")],
           ("shape", r"\ssdiv\s=5"), ("shape", r"\sudiv\s=0"))
        fn("%s_may_by_byte" % o, "(i64.extend_i32_s %s)" % q(op, "(i32.load8_u (local.get $k))", "(local.get $n)"),
           [((n, 65), f(n, 5)) for n in (-7, 7)], ("shape", r"\ssdiv\s=1"))
        # in 64 bits
        fn("%s_long" % o, """(block $out (loop $l
      (br_if $out (i64.ge_s (local.get $j) (local.get $n)))
      %s
      (local.set $j (i64.add (local.get $j) (i64.const 1)))
      (br $l)))
    (local.get $h)""" % (lmix % "(i64.%s (local.get $j) (i64.const 8))" % op),
           [((n,), h(f(i, 8) for i in range(max(n, 0)))) for n in (-3, 0, 40)], ("loop", r"\sasr\s=0"), params="(param $n i64)")
    one = lambda t, a, b: "(select (result (ref $%s)) (global.get $%s) (global.get $%s) (local.get $n))" % (t, a, b)
    rec, words, bytes_ = one("rec", "r1", "r2"), one("words", "w1", "w2"), one("bytes", "b1", "b2")
    at = "(i32.and (local.get $k) (i32.const 1))"
    for name, text, a, b in (("byte", "(struct.get_u $rec $b %s)" % rec, 251, 7),
                             ("half", "(struct.get_s $rec $h %s)" % rec, -3, 9),
                             ("word", "(struct.get $rec $w %s)" % rec, -5, 11),
                             ("elem", "(array.get $words %s %s)" % (words, at), -7, 13),
                             ("part", "(array.get_s $bytes %s %s)" % (bytes_, at), -9, 15),
                             ("len", "(array.len %s)" % bytes_, 2, 3)):
        fn("wide_" + name, "(i64.extend_i32_u %s)" % text, [((n, 1), v & 0xffffffff) for n, v in ((1, a), (0, b))],
           ("shape", r"\smov\sw\d+,\sw\d+=0"))
    return out


RUNS = []


def main():
    functions()
    F.sort(key=lambda x: x[1])
    narrow = sum(x[1] == "i32" for x in F)
    for v in VALUES:
        h = 0
        for _, res, _, fn in F:
            h = (h * 0x100000001b3 + (fn(v) & (0xffffffff if res == "i32" else (1 << 64) - 1))) & (1 << 64) - 1
        RUNS.append(";; run: all %d => i64:%d" % (v, wrap(h, 64, True)))
    text = loops()
    calls = "\n".join("""    (local.set $k (i32.const %d))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) %s))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const %d))))"""
                      % (a, c % "(call_indirect (type $%s) (local.get $k))" % t, z)
                      for a, z, t, c in ((0, narrow, "short", "(i64.extend_i32_u %s)"), (narrow, len(F), "long", "%s")))
    open(sys.argv[1], "w").write(HEAD + "\n".join(SHAPES + [";;"] + RUNS) + """
(module
  (memory 1)
  (data (i32.const 65) "\\05\\00")
  (type $a (array i8))
  (type $rec (struct (field $b (mut i8)) (field $h (mut i16)) (field $w (mut i32))))
  (type $words (array (mut i32))) (type $bytes (array (mut i8)))
  (type $short (func (result i32))) (type $long (func (result i64)))
  (table (export "calls") funcref (elem %s))
  (global $x (mut i32) (i32.const 0)) (global $l (mut i64) (i64.const 0))
  (global $r1 (mut (ref $rec)) (struct.new $rec (i32.const 251) (i32.const -3) (i32.const -5)))
  (global $r2 (mut (ref $rec)) (struct.new $rec (i32.const 7) (i32.const 9) (i32.const 11)))
  (global $w1 (mut (ref $words)) (array.new_fixed $words 2 (i32.const 0) (i32.const -7)))
  (global $w2 (mut (ref $words)) (array.new_fixed $words 2 (i32.const 0) (i32.const 13)))
  (global $b1 (mut (ref $bytes)) (array.new_fixed $bytes 2 (i32.const 0) (i32.const -9)))
  (global $b2 (mut (ref $bytes)) (array.new_fixed $bytes 3 (i32.const 0) (i32.const 15) (i32.const 0)))
  (func (export "put") (param $r (ref $rec)) (param $w (ref $words)) (param $b (ref $bytes)) (param $v i32)
    (struct.set $rec $b (local.get $r) (local.get $v))
    (struct.set $rec $h (local.get $r) (local.get $v))
    (struct.set $rec $w (local.get $r) (local.get $v))
    (array.set $words (local.get $w) (local.get $v) (local.get $v))
    (array.set $bytes (local.get $b) (local.get $v) (local.get $v))
    (global.set $r1 (local.get $r)) (global.set $r2 (local.get $r))
    (global.set $w1 (local.get $w)) (global.set $w2 (local.get $w))
    (global.set $b1 (local.get $b)) (global.set $b2 (local.get $b)))
%s
%s
  (func (export "all") (param $x i32) (result i64) (local $k i32) (local $h i64)
    (global.set $x (local.get $x))
    (global.set $l (i64.extend_i32_s (local.get $x)))
    (i32.store8 (i32.const 64) (local.get $x))
%s
    (local.get $h)))
""" % (" ".join("$" + x[0] for x in F),
       "\n".join('  (func $%s (export "%s") (type $%s) %s)' % (n, n, "short" if r == "i32" else "long", e) for n, r, e, _ in F),
       "\n".join(text), calls))


main()
