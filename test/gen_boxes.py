"""test/cases_opt/boxes.wat and boxes_open.wat: functions that box an integer
and keep some of the boxes (src/boxfn.c), what becomes of their calls (opt.c
pass_escape, fold_box_read, box_expand; inline.c pass_inline_boxes), and
functions that look like one and are not.  The module's header says what each is; every
answer is worked out here, by the functions as Python has them, whose objects
have an identity of their own.

  python3 test/gen_boxes.py test/cases_opt/boxes.wat
"""
import sys


class Trap(Exception):
    pass


OOB, NULL, UNREACH, MEM, DIV = ("out of bounds array access", "null reference", "unreachable",
                                "out of bounds memory access", "integer divide by zero")


def wrap(v, bits=32):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


class Box:
    """an object: fields by name"""

    def __init__(self, cls, **f):
        self.cls = cls
        self.hash = 0
        self.__dict__.update(f)


class Fn:
    """a function that boxes x: fresh where fresh(x), else kept by key(x),
    which may trap"""

    def __init__(self, cls, fresh, key, **f):
        self.cls, self.fresh, self.key, self.f, self.kept = cls, fresh, key, f, {}

    def make(self, x):
        return Box(self.cls, **{k: g(x) for k, g in self.f.items()})

    def __call__(self, x):
        if self.fresh(x):
            return self.make(x)
        k = self.key(x)
        if k not in self.kept:
            self.kept[k] = self.make(x)
        return self.kept[k]


def slot(add, n):
    def key(x):
        k = wrap(x + add) & 0xffffffff
        if k >= n:
            raise Trap(OOB)
        return k
    return key


def in_range(lo, hi):
    def key(x):
        if not lo <= x <= hi:
            raise Trap(UNREACH)
        return x
    return key


never = lambda x: False
idx = lambda x: x


def world():
    """every function that is one, new: a run is a program of its own"""
    return dict(
        box=Fn("int", lambda x: not -128 <= x <= 127, idx, v=idx, k=lambda x: 7),
        boxl=Fn("long", lambda x: not -128 <= x <= 127, idx, v=idx),
        boxc=Fn("char", lambda x: x > 127, slot(0, 128), v=lambda x: x & 0xffff),
        boxb=Fn("byte", never, slot(128, 256), v=lambda x: x & 0xff),
        boxt=Fn("bool", never, lambda x: x != 0, v=lambda x: int(x != 0)),
        boxz=Fn("zero", lambda x: x != 0, idx, v=idx),
        boxh=Fn("high", lambda x: x < -100, slot(100, 200), v=idx),
        boxr=Fn("range", lambda x: in_range(-3, 1 << 33)(x) != 5, idx, v=idx),
        boxw=Fn("written", never, slot(0, 64), v=idx, w=idx),
        boxu=Fn("bool", never, lambda x: x != 0, v=lambda x: int(x != 0), hash=lambda x: 3 if x else 4),
        boxf=Fn("hands", lambda x: x != 0, idx, v=idx),
    )


s8 = lambda v: wrap(v, 8)
s16 = lambda v: wrap(v, 16)
RUNS = []


def run(name, *args, model):
    w = world()
    try:
        r = model(w, *args)
        ans = "i64:%d" % r[1] if isinstance(r, tuple) else "i32:%d" % wrap(r)
    except Trap as t:
        ans = "trap: %s" % t
    RUNS.append(";; run: %s %s => %s" % (name, " ".join(map(str, args)), ans))


EDGE = [0, 5, -128, 127, -129, 128, 2147483647, -2147483648]


# ---- what a box answers without being made
def m_sum(w, n):
    return sum(w["box"](i).v for i in range(-n, n))


def m_read(w, x):
    b = w["box"](x)
    return b.v * 3 + b.k


def m_readl(w, x):
    return ("i64", wrap(w["boxl"](x).v * 3, 64))


def m_readc(w, x):
    b = w["boxc"](x)
    return b.v * 2 + s16(b.v)


def m_readb(w, x):
    b = w["boxb"](x)
    return b.v * 1000 + s8(b.v)


def m_dropb(w, x):
    w["boxb"](x)
    return 1


def m_readt(w, x):
    return w["boxt"](x).v


def m_readh(w, x):
    return w["boxh"](x).v


def m_readr(w, x):
    return ("i64", w["boxr"](x).v)


def m_pick(w, c, a, b):
    return (w["box"](a) if c else w["box"](b)).v


def m_maybe(w, c, a):
    b = w["box"](a) if c else None
    return -1 if b is None else b.v


def m_mustbe(w, c, a):
    b = w["box"](a) if c else None
    if b is None:
        raise Trap(NULL)
    return b.v


def m_carried(w, n):
    b = w["box"](0)
    for i in range(1, n + 1):
        b = w["box"](wrap(b.v + i))
    return b.v


def m_two(w, c, x):
    b = w["box"](x) if c else w["boxl"](x)
    return b.v + (10000 if b.cls == "int" else 20000)


def m_dispatch(w, x):
    return wrap(wrap(w["box"](x).v * 31) + 1)


def m_dispatch2(w, c, x):
    b = w["box"](x) if c else w["boxt"](x)
    return wrap(b.v * 31 + 1) if b.cls == "int" else 1231 if b.v else 1237


# ---- which box it is
def m_same(w, x, y):
    return int(w["box"](x) is w["box"](y))


def m_samel(w, x, y):
    return int(w["boxl"](x) is w["boxl"](y))


def m_samet(w, x, y):
    return int(w["boxt"](x) is w["boxt"](y))


def m_samez(w, x, y):
    return int(w["boxz"](x) is w["boxz"](y))


def m_twice(w, x):
    b = w["box"](x)
    return int(b is b)


def m_handed(w, x):
    b = w["boxf"](x)
    return b.v * 10 + (b is w["boxf"](x))


def m_hash(w, x, y):
    a = w["box"](x)
    a.hash = 7
    b = w["box"](y)
    b.hash += 1
    return a.hash * 100 + b.hash


def m_hashkeep(w, x):
    keep = w["box"](x)
    b = w["box"](x)
    keep.hash = 5
    return b.hash * 10 + int(b is keep)


def m_written(w, x):
    w["boxw"](x).v = 50
    b = w["boxw"](x)
    return b.v * 1000 + b.w


def m_partly(w, x, c):
    b = w["box"](x)
    keep = b if c else None
    return b.v * 10 + int(keep is b)


def m_tail(w, x):
    return int(w["box"](x) is w["box"](x)) * 1000 + w["box"](x).v


def m_called(w, x):
    # one by call_ref, one direct
    return int(w["box"](x) is w["box"](x)) * 1000 + w["box"](x).v


def m_caught(w, x):
    b = w["box"](x)
    return b.v + (100 if x > 3 else 0)


def m_kept(w, n):
    s = 0
    for i in range(n):
        s = wrap(s + w["box"](i - 200).v * (i & 3))
    return s


def m_sameu(w, x, y):
    return int(w["boxu"](x) is w["boxu"](y)) * 10 + w["boxu"](x).v


def m_hashu(w, x):
    return w["boxu"](x).hash


def m_merged(w, c, x, keep):
    b = w["box"](x) if c else w["boxz"](x)
    return int(bool(keep) and b is w["box"](x)) * 1000 + b.v


def m_keepread(w, x):
    return w["box"](x).v


def m_keeptest(w, x):
    return w["boxw"](x).v * 0


def m_deep(w, x, d):
    return w["box"](wrap(x + d)).v + d


for x in (0, 3, 300):
    run("sum", x, model=m_sum)
for x in EDGE:
    run("read", x, model=m_read)
for x in EDGE + [4294967296, 4294967301, 9223372036854775807, -9223372036854775808]:
    run("readl", x, model=m_readl)
for x in (0, 65, 127, 128, 32768, 65535, 65536, 70000, -1, -2147483648):
    run("readc", x, model=m_readc)
for x in (0, 5, -5, 127, -128, 128, -129, 2147483647, -2147483648):
    run("readb", x, model=m_readb)
for x in (127, 128, -128, -129):
    run("dropb", x, model=m_dropb)
for x in (0, 1, 2, -1, -2147483648):
    run("readt", x, model=m_readt)
for x in (-101, -100, 99, 100, -2147483648, 2147483647):
    run("readh", x, model=m_readh)
for x in (-4, -3, 0, 1 << 33, (1 << 33) + 1, -9223372036854775808, 9223372036854775807):
    run("readr", x, model=m_readr)
for a in ((1, 5, 6), (0, 5, 6), (1, 500, 600), (0, 500, 600)):
    run("pick", *a, model=m_pick)
for a in ((1, 5), (0, 5), (1, 500)):
    run("maybe", *a, model=m_maybe)
    run("mustbe", *a, model=m_mustbe)
for x in (0, 1, 15, 100):
    run("carried", x, model=m_carried)
for a in ((1, 5), (0, 5), (1, 500), (0, 500)):
    run("two", *a, model=m_two)
    run("dispatch2", *a, model=m_dispatch2)
run("dispatch2", 0, 0, model=m_dispatch2)
for x in (5, -1, 1000):
    run("dispatch", x, model=m_dispatch)
for a in ((5, 5), (5, 6), (-128, -128), (127, 127), (128, 128), (-129, -129), (1000, 1000)):
    run("same", *a, model=m_same)
    run("samel", *a, model=m_samel)
    run("hash", *a, model=m_hash)
run("samel", 4294967301, 5, model=m_samel)
for a in ((1, 1), (1, 2), (2, -7), (0, 0), (0, 3), (3, 0)):
    run("samet", *a, model=m_samet)
for a in ((0, 0), (0, 1), (1, 1)):
    run("samez", *a, model=m_samez)
for x in (5, 128):
    run("twice", x, model=m_twice)
    run("hashkeep", x, model=m_hashkeep)
    run("tail", x, model=m_tail)
    run("called", x, model=m_called)
for x in (0, 5, 2000, 2999, 5000, 5999):
    run("handed", x, model=m_handed)
for x in (5, 63, 64):
    run("written", x, model=m_written)
for a in ((5, 0), (5, 1), (500, 0), (500, 1)):
    run("partly", *a, model=m_partly)
for x in (3, 4, 1000):
    run("caught", x, model=m_caught)
for x in (10, 400):
    run("kept", x, model=m_kept)
for a in ((5, 3), (500, 3)):
    run("deep", *a, model=m_deep)
for a in ((0, 0), (0, 1), (1, 7), (-3, 0)):
    run("sameu", *a, model=m_sameu)
for x in (0, 1, -7):
    run("hashu", x, model=m_hashu)
for a in ((0, 0), (1, 0), (0, 5), (1, 5), (1, 500)):
    for keep in (0, 1):
        run("merged", *a, keep, model=m_merged)
for x in (5, 500):
    run("keepread", x, model=m_keepread)
for x in (5, 64):
    run("keeptest", x, model=m_keeptest)
NBOX = 12
NRUNS_POS = len(RUNS)

# ---- what is no box function, and what goes wrong where it is taken for one:
# (name, what F does besides or instead, export, runs with their answers)
NEG = []


def neg(name, why, body, runs):
    NEG.append((name, why, body))
    for args, ans in runs:
        RUNS.append(";; run: %s %s => %s" % (name, " ".join(map(str, args)), ans))


def cached(name, pre="", mk=None, lo="(i32.const 0)", n=256, arr=None, idx="(local.get $x)", post="",
           rd=None, wr=None, extra=""):
    """F(x): the box at element idx of the array in $c_NAME, made if missing"""
    mk = mk or "(struct.new $bx (local.get $x) (i32.const 0) (ref.null any))"
    return """
  (global $c_{n} (mut (ref null $arr)) (ref.null $arr))
  (func $f_{n} (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    {pre}
    (if (ref.is_null (global.get $c_{n}))
      (then (global.set $c_{n} (array.new_default $arr (i32.const {len})))))
    (local.set $b (array.get $arr (global.get $c_{n}) {rd}))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b {mk})
      (array.set $arr (global.get $c_{n}) {wr} (local.get $b))
      {post}))
    (local.get $b)){extra}""".format(n=name, pre=pre, mk=mk, len=n, rd=rd or idx, wr=wr or idx, post=post,
                                     extra=extra)


def expf(name, sig, body):
    return "\n  (func (export \"%s\") %s\n    %s)" % (name, sig, body)


F = lambda n, x: "(call $f_%s %s)" % (n, x)
V = lambda b: "(struct.get $bx $v %s)" % b
C = lambda n: "(i32.const %d)" % n

neg("store", "writes memory, an i64 at an i64's address",
    cached("store", pre="(i64.store (i32.const 64) (i64.add (i64.load (i32.const 64)) (i64.const 1)))") +
    expf("store", "(result i64)", "(drop %s) (drop %s) (i64.load (i32.const 64))" % (F("store", C(1)), F("store", C(2)))),
    [((), "i64:2")])
neg("store32", "writes memory and reads none",
    cached("store32", pre="(i64.store (i32.const 72) (i64.extend_i32_s (local.get $x)))") +
    expf("store32", "(result i64)", "(drop %s) (i64.load (i32.const 72))" % F("store32", C(9))),
    [((), "i64:9")])
neg("load", "reads memory where there may be none",
    cached("load", pre="(drop (i32.load (i32.mul (local.get $x) (i32.const 65536))))") +
    expf("load", "(param i32) (result i32)", "(drop %s) (i32.const 1)" % F("load", "(local.get 0)")),
    [((0,), "i32:1"), ((1,), "trap: " + MEM)])
neg("div", "divides by a number that may be zero",
    cached("div", pre="(drop (i32.div_u (i32.const 7) (i32.sub (local.get $x) (i32.const 3))))") +
    expf("div", "(param i32) (result i32)", "(drop %s) (i32.const 1)" % F("div", "(local.get 0)")),
    [((2,), "i32:1"), ((3,), "trap: " + DIV)])
neg("count", "counts its calls in a global",
    "\n  (global $n (mut i32) (i32.const 0))" +
    cached("count", pre="(global.set $n (i32.add (global.get $n) (i32.const 1)))") +
    expf("count", "(result i32)", "(drop %s) (drop %s) (global.get $n)" % (F("count", C(1)), F("count", C(1)))),
    [((), "i32:2")])
neg("leak", "puts its array in the box, where another function finds it and writes it",
    cached("leak", mk="(struct.new $bx (local.get $x) (i32.const 0) (global.get $c_leak))") +
    expf("leak", "(result i32)", """
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l %s)) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    (struct.set $bx $l %s (ref.null any))
    %s""" % (F("leak", C(6)), F("leak", C(6)), V(F("leak", C(5))))),
    [((), "i32:77")])
neg("leaknew", "the same with the array it has just made",
    """
  (global $c_leaknew (mut (ref null $arr)) (ref.null $arr))
  (func $f_leaknew (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    (if (ref.is_null (global.get $c_leaknew))
      (then (local.set $a (array.new_default $arr (i32.const 256))) (global.set $c_leaknew (local.get $a))))
    (local.set $b (array.get $arr (global.get $c_leaknew) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (local.get $a)))
      (array.set $arr (global.get $c_leaknew) (local.get $x) (local.get $b))))
    (local.get $b))""" +
    expf("leaknew", "(result i32)", """
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l %s)) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    (struct.set $bx $l %s (ref.null any))
    %s""" % (F("leaknew", C(6)), F("leaknew", C(6)), V(F("leaknew", C(5))))),
    [((), "i32:77")])
neg("reset", "another function empties its cache",
    cached("reset") +
    expf("reset", "(result i32) (local $a (ref null $bx)) (local $b (ref null $bx))", """
    (local.set $a %s) (global.set $c_reset (ref.null $arr)) (local.set $b %s)
    (ref.eq (local.get $a) (local.get $b))""" % (F("reset", C(5)), F("reset", C(5)))),
    [((), "i32:0")])
neg("peek", "another function reads its cache",
    cached("peek") +
    expf("peek", "(result i32)", "(drop %s) (ref.is_null (global.get $c_peek))" % F("peek", C(5))),
    [((), "i32:0")])
neg("clash", "two numbers have one element",
    cached("clash", idx="(i32.and (local.get $x) (i32.const 7))") +
    expf("clash", "(result i32)", "(drop %s) %s" % (F("clash", C(1)), V(F("clash", C(9))))),
    [((), "i32:1")])
neg("next", "it writes one element and reads the other",
    cached("next", wr="(i32.add (local.get $x) (i32.const 1))") +
    expf("next", "(result i32)", "(drop %s) %s" % (F("next", C(5)), V(F("next", C(6))))),
    [((), "i32:5")])
neg("first", "one global keeps the first number's box for all",
    """
  (global $c_first (mut (ref null $bx)) (ref.null $bx))
  (func $f_first (param $x i32) (result (ref null $bx))
    (if (ref.is_null (global.get $c_first))
      (then (global.set $c_first (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (global.get $c_first))""" +
    expf("first", "(result i32)", "(drop %s) %s" % (F("first", C(3)), V(F("first", C(4))))),
    [((), "i32:3")])
neg("preset", "its global has a box to begin with",
    """
  (global $c_preset (mut (ref null $bx)) (struct.new $bx (i32.const 100) (i32.const 0) (ref.null any)))
  (func $f_preset (param $x i32) (result (ref null $bx))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_preset))
        (then (global.set $c_preset (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_preset))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))""" +
    expf("preset", "(param i32) (result i32)", V(F("preset", "(local.get 0)"))),
    [((0,), "i32:100"), ((1,), "i32:1")])
neg("over", "it puts a new box in its global at every call for 1, and gives 0 the one there",
    """
  (global $c_over (mut (ref null $bx)) (ref.null $bx))
  (func $f_over (param $x i32) (result (ref null $bx))
    (if (i32.eq (local.get $x) (i32.const 1)) (then
      (global.set $c_over (struct.new $bx (i32.const 1) (i32.const 0) (ref.null any)))
      (return (global.get $c_over))))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_over))
        (then (global.set $c_over (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_over))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))""" +
    expf("over", "(result i32)", "(drop %s) %s" % (F("over", C(1)), V(F("over", C(0))))),
    [((), "i32:1")])
neg("none", "it has no box for 0",
    cached("none", pre="(if (i32.eqz (local.get $x)) (then (return (ref.null $bx))))") +
    expf("none", "(param i32) (result i32)", "(ref.is_null %s)" % F("none", "(local.get 0)")),
    [((0,), "i32:1"), ((1,), "i32:0")])
neg("late", "it keeps none the first time",
    """
  (global $c_late (mut (ref null $arr)) (ref.null $arr))
  (func $f_late (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (ref.is_null (global.get $c_late)) (then
      (global.set $c_late (array.new_default $arr (i32.const 256)))
      (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (local.set $b (array.get $arr (global.get $c_late) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_late) (local.get $x) (local.get $b))))
    (local.get $b))""" +
    expf("late", "(result i32)", "(drop %s) (ref.eq %s %s)" % (F("late", C(5)), F("late", C(5)), F("late", C(5)))),
    [((), "i32:1")])
neg("other", "it keeps one box and gives another",
    cached("other", post="(return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))") +
    expf("other", "(result i32)", "(drop %s) (ref.eq %s %s)" % (F("other", C(5)), F("other", C(5)), F("other", C(5)))),
    [((), "i32:1")])
neg("seed", "a field is a global's that changes",
    "\n  (global $s (mut i32) (i32.const 1))\n  (type $bs (struct (field $v i32) (field $s i32)))" +
    """
  (global $c_seed (mut (ref null $bs)) (ref.null $bs))
  (func $f_seed (param $x i32) (result (ref null $bs))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_seed))
        (then (global.set $c_seed (struct.new $bs (i32.const 0) (global.get $s)))))
      (return (global.get $c_seed))))
    (struct.new $bs (local.get $x) (global.get $s)))""" +
    expf("seed", "(param i32) (result i32) (local $a (ref null $bs))", """
    (local.set $a %s) (global.set $s (i32.const 9))
    (i32.add (i32.mul (struct.get $bs $s (local.get $a)) (i32.const 10)) (struct.get $bs $s %s))""" %
         (F("seed", "(local.get 0)"), F("seed", "(local.get 0)"))),
    [((0,), "i32:11"), ((4,), "i32:19")])
neg("isone", "true for 1 alone, not for every number but 0",
    """
  (type $bo (struct (field $v i32)))
  (global $c_true (mut (ref null $bo)) (ref.null $bo)) (global $c_false (mut (ref null $bo)) (ref.null $bo))
  (func $f_isone (param $x i32) (result (ref null $bo))
    (if (ref.is_null (global.get $c_true)) (then
      (global.set $c_true (struct.new $bo (i32.const 1))) (global.set $c_false (struct.new $bo (i32.const 0)))))
    (if (i32.eq (local.get $x) (i32.const 1)) (then (return (global.get $c_true))))
    (global.get $c_false))""" +
    expf("isone", "(param i32) (result i32)", "(struct.get $bo $v %s)" % F("isone", "(local.get 0)")),
    [((0,), "i32:0"), ((1,), "i32:1"), ((2,), "i32:0")])
neg("half", "it makes one of its two boxes, then the other when asked for that",
    """
  (type $bq (struct (field $v i32)))
  (global $c_yes (mut (ref null $bq)) (ref.null $bq)) (global $c_no (mut (ref null $bq)) (ref.null $bq))
  (func $f_half (param $x i32) (result (ref null $bq))
    (if (local.get $x) (then
      (if (ref.is_null (global.get $c_yes)) (then (global.set $c_yes (struct.new $bq (i32.const 1)))))
      (return (global.get $c_yes))))
    (if (ref.is_null (global.get $c_yes)) (then (return (struct.new $bq (i32.const 0)))))
    (if (ref.is_null (global.get $c_no)) (then (global.set $c_no (struct.new $bq (i32.const 0)))))
    (global.get $c_no))""" +
    expf("half", "(result i32) (local $a (ref null $bq))", """
    (local.set $a %s) (drop %s) (drop %s)
    (ref.eq %s %s)""" % (F("half", C(0)), F("half", C(1)), F("half", C(0)), F("half", C(0)), F("half", C(0)))),
    [((), "i32:1")])
neg("mixed", "objects of two types",
    """
  (type $bm (sub final $bxs (struct (field $v i32) (field $h (mut i32)) (field $m i32))))
  (global $c_mixed (mut (ref null $bxs)) (ref.null $bxs))
  (func $f_mixed (param $x i32) (result (ref null $bxs))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_mixed)) (then (global.set $c_mixed (struct.new $bxs (i32.const 0) (i32.const 0)))))
      (return (global.get $c_mixed))))
    (struct.new $bm (local.get $x) (i32.const 0) (i32.const 3)))""" +
    expf("mixed", "(param i32) (result i32)", "(ref.test (ref $bm) %s)" % F("mixed", "(local.get 0)")),
    [((0,), "i32:0"), ((1,), "i32:1")])
neg("twotraps", "it traps one way below its numbers and another above",
    cached("twotraps", pre="(if (i32.lt_s (local.get $x) (i32.const 0)) (then (unreachable)))") +
    expf("twotraps", "(param i32) (result i32)", "(drop %s) (i32.const 1)" % F("twotraps", "(local.get 0)")),
    [((5,), "i32:1"), ((-1,), "trap: " + UNREACH), ((256,), "trap: " + OOB)])
neg("gap", "it traps between two numbers it has boxes for",
    cached("gap", pre="(if (i32.lt_u (i32.sub (local.get $x) (i32.const 10)) (i32.const 5)) (then (unreachable)))"
                      "(if (i32.gt_u (local.get $x) (i32.const 255)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))") +
    expf("gap", "(param i32) (result i32)", "(drop %s) (i32.const 1)" % F("gap", "(local.get 0)")),
    [((9,), "i32:1"), ((10,), "trap: " + UNREACH), ((14,), "trap: " + UNREACH), ((15,), "i32:1")])
neg("fills", "it fills the whole cache at its first call",
    """
  (global $c_fills (mut (ref null $arr)) (ref.null $arr))
  (func $f_fills (param $x i32) (result (ref null $bx)) (local $i i32)
    (if (ref.is_null (global.get $c_fills)) (then
      (global.set $c_fills (array.new_default $arr (i32.const 256)))
      (loop $l
        (array.set $arr (global.get $c_fills) (local.get $i)
          (struct.new $bx (local.get $i) (i32.const 0) (ref.null any)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 256))))))
    (array.get $arr (global.get $c_fills) (local.get $x)))""" +
    expf("fills", "(param i32) (result i32)", V(F("fills", "(local.get 0)"))),
    [((5,), "i32:5"), ((256,), "trap: " + OOB)])
neg("helper", "a function it calls for its number empties the cache",
    "\n  (func $empty (param $x i32) (result i32) (global.set $c_helper (ref.null $arr)) (local.get $x))" +
    cached("helper", mk="(struct.new $bx (call $empty (local.get $x)) (i32.const 0) (ref.null any))") +
    expf("helper", "(result i32)", "(drop %s) (i32.const 1)" % F("helper", C(5))),
    [((), "trap: " + NULL)])
neg("calls", "it calls an import's like, a function of two numbers",
    "\n  (func $plus (param $x i32) (param $y i32) (result i32) (i32.add (local.get $x) (local.get $y)))" +
    cached("calls", mk="(struct.new $bx (call $plus (local.get $x) (i32.const 1)) (i32.const 0) (ref.null any))") +
    expf("calls", "(param i32) (result i32)", V(F("calls", "(local.get 0)"))),
    [((5,), "i32:6")])

BL = "(type $%s (struct (field $v i32)))"


def tnew(t, *v):
    return "(struct.new $%s %s)" % (t, " ".join(v))


def none(g):
    return "(ref.is_null (global.get $%s))" % g


def when(c, *body):
    return "(if %s (then %s))" % (c, " ".join(body))


def ret(v):
    return "(return %s)" % v


def put(g, v):
    return "(global.set $%s %s)" % (g, v)


def truthy(name, t, body, gs, ty=None, locals_=""):
    """F(x) of a type of its own, with some globals that hold one box"""
    ty = ty or BL % t
    return "\n  %s%s\n  (func $f_%s (param $x i32) (result (ref null $%s)) %s\n    %s)" % (
        ty, "".join("\n  (global $%s (mut (ref null $%s)) (ref.null $%s))" % (g, t, t) for g in gs), name, t,
        locals_, "\n    ".join(body))


X, ONE = "(local.get $x)", "(i32.eq (local.get $x) (i32.const 1))"
ZERO = "(i32.eqz (local.get $x))"


def eq(a, b):
    return "(ref.eq %s %s)" % (a, b)


neg("given", "its global has another's box to begin with, by one instruction",
    """
  (global $k_given (ref $bx) (struct.new $bx (i32.const 100) (i32.const 0) (ref.null any)))
  (global $c_given (mut (ref null $bx)) (global.get $k_given))
  (func $f_given (param $x i32) (result (ref null $bx))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_given))
        (then (global.set $c_given (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_given))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))""" +
    expf("given", "(param i32) (result i32)", V(F("given", "(local.get 0)"))),
    [((0,), "i32:100"), ((1,), "i32:1")])
neg("leakold", "puts its array in the box only where it had one before",
    """
  (global $c_leakold (mut (ref null $arr)) (ref.null $arr))
  (func $f_leakold (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    (local.set $a (global.get $c_leakold))
    (if (ref.is_null (local.get $a))
      (then (global.set $c_leakold (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_leakold) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (local.get $a)))
      (array.set $arr (global.get $c_leakold) (local.get $x) (local.get $b))))
    (local.get $b))""" +
    expf("leakold", "(result i32)", """
    (drop %s)
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l %s)) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    %s""" % (F("leakold", C(6)), F("leakold", C(7)), V(F("leakold", C(5))))),
    [((), "i32:77")])
neg("anew", "a new true at every call for 1, the one there for any other number but 0",
    truthy("anew", "b1", [when(ZERO, ret(tnew("b1", C(0)))),
                          when(ONE, put("c_anew", tnew("b1", C(1))), ret("(global.get $c_anew)")),
                          when(none("c_anew"), put("c_anew", tnew("b1", C(1)))), "(global.get $c_anew)"],
           ["c_anew"]) +
    expf("anew", "(result i32) (local $a (ref null $b1))", "(local.set $a %s) (drop %s) %s" %
         (F("anew", C(2)), F("anew", C(1)), eq("(local.get $a)", F("anew", C(2))))),
    [((), "i32:0")])
neg("onlyone", "a fresh false as long as only its true is there",
    truthy("onlyone", "b2", [
        when(X, when(none("y_onlyone"), put("y_onlyone", tnew("b2", C(1)))), ret("(global.get $y_onlyone)")),
        when("(i32.and (i32.eqz %s) %s)" % (none("y_onlyone"), none("n_onlyone")), ret(tnew("b2", C(0)))),
        when(none("n_onlyone"), put("n_onlyone", tnew("b2", C(0)))), "(global.get $n_onlyone)"],
           ["y_onlyone", "n_onlyone"]) +
    expf("onlyone", "(result i32)", "(drop %s) %s" % (F("onlyone", C(1)), eq(F("onlyone", C(0)), F("onlyone", C(0))))),
    [((), "i32:0")])
FRESH = "(if (i32.gt_s (local.get $x) (i32.const 100)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))"
neg("further", "it reads its number's element and writes the one after",
    cached("further", pre=FRESH, wr="(i32.add (local.get $x) (i32.const 1))") +
    expf("further", "(result i32)", "(drop %s) %s" % (F("further", C(5)), V(F("further", C(6))))),
    [((), "i32:5")])
neg("renews", "it gives the box it has and keeps a new one",
    """
  (global $c_renews (mut (ref null $arr)) (ref.null $arr))
  (func $f_renews (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $n (ref null $bx))
    %s
    (if (ref.is_null (global.get $c_renews))
      (then (global.set $c_renews (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_renews) (local.get $x)))
    (local.set $n (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
    (if (ref.is_null (local.get $b)) (then (local.set $b (local.get $n))))
    (array.set $arr (global.get $c_renews) (local.get $x) (local.get $n))
    (local.get $b))""" % FRESH +
    expf("renews", "(result i32)", "(drop %s) %s" % (F("renews", C(5)), eq(F("renews", C(5)), F("renews", C(5))))),
    [((), "i32:0")])
neg("spare", "for a number below 10 it does not keep the array it makes",
    """
  (global $c_spare (mut (ref null $arr)) (ref.null $arr))
  (func $f_spare (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    %s
    (local.set $a (global.get $c_spare))
    (if (ref.is_null (local.get $a)) (then
      (local.set $a (array.new_default $arr (i32.const 256)))
      (if (i32.ge_s (local.get $x) (i32.const 10)) (then (global.set $c_spare (local.get $a))))))
    (local.set $b (array.get $arr (local.get $a) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (local.get $a) (local.get $x) (local.get $b))))
    (local.get $b))""" % FRESH +
    expf("spare", "(result i32)", "(drop %s) %s" % (F("spare", C(50)), eq(F("spare", C(5)), F("spare", C(5))))),
    [((), "i32:1")])
neg("absent", "it makes its true for 1 alone, and gives any other number but 0 what is there",
    truthy("absent", "b3", [when(ZERO, ret(tnew("b3", C(0)))),
                            when("(i32.and %s %s)" % (ONE, none("c_absent")), put("c_absent", tnew("b3", C(1)))),
                            "(global.get $c_absent)"], ["c_absent"]) +
    expf("absent", "(param i32) (result i32)", "(ref.is_null %s)" % F("absent", "(local.get 0)")),
    [((2,), "i32:1"), ((1,), "i32:0")])
neg("twotrue", "one true for 1 and another for any other number but 0",
    truthy("twotrue", "b4", [
        when(none("a_twotrue"), put("a_twotrue", tnew("b4", C(1))), put("b_twotrue", tnew("b4", C(1))),
             put("n_twotrue", tnew("b4", C(0)))),
        when(ZERO, ret("(global.get $n_twotrue)")), when(ONE, ret("(global.get $a_twotrue)")),
        "(global.get $b_twotrue)"], ["a_twotrue", "b_twotrue", "n_twotrue"]) +
    expf("twotrue", "(param i32 i32) (result i32)", eq(F("twotrue", "(local.get 0)"), F("twotrue", "(local.get 1)"))),
    [((1, 2), "i32:0"), ((2, 3), "i32:1"), ((1, 1), "i32:1")])
neg("plusone", "its one number is x + 1",
    cached("plusone", mk="(struct.new $bx (i32.add (local.get $x) (i32.const 1)) (i32.const 0) (ref.null any))") +
    expf("plusone", "(param i32) (result i32)", V(F("plusone", "(local.get 0)"))),
    [((5,), "i32:6")])
neg("around", "it traps for x + 100 from 50 up, which the numbers past the largest are not",
    """
  (global $c_around (mut (ref null $bx)) (ref.null $bx))
  (func $f_around (param $x i32) (result (ref null $bx))
    (if (i32.ge_s (i32.add (local.get $x) (i32.const 100)) (i32.const 50)) (then (unreachable)))
    (if (i32.ne (local.get $x) (i32.const -60)) (then
      (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_around)) (then
      (global.set $c_around (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (global.get $c_around))""" +
    expf("around", "(param i32) (result i32)", "(drop %s) (i32.const 1)" % F("around", "(local.get 0)")),
    [((0,), "trap: " + UNREACH), ((-60,), "i32:1"), ((-51,), "i32:1"), ((-50,), "trap: " + UNREACH),
     ((2147483647,), "i32:1"), ((2147483547,), "trap: " + UNREACH)])
neg("wrapped", "an i64's element is by its low half, which others share",
    """
  (type $bl (struct (field $v i64)))
  (type $arrl (array (mut (ref null $bl))))
  (global $c_wrapped (mut (ref null $arrl)) (ref.null $arrl))
  (func $f_wrapped (param $x i64) (result (ref null $bl)) (local $b (ref null $bl))
    (if (i64.lt_s (local.get $x) (i64.const 0)) (then (return (struct.new $bl (local.get $x)))))
    (if (ref.is_null (global.get $c_wrapped))
      (then (global.set $c_wrapped (array.new_default $arrl (i32.const 256)))))
    (local.set $b (array.get $arrl (global.get $c_wrapped) (i32.wrap_i64 (local.get $x))))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bl (local.get $x)))
      (array.set $arrl (global.get $c_wrapped) (i32.wrap_i64 (local.get $x)) (local.get $b))))
    (local.get $b))""" +
    expf("wrapped", "(result i64)", "(drop (call $f_wrapped (i64.const 5)))"
         " (struct.get $bl $v (call $f_wrapped (i64.const 4294967301)))"),
    [((), "i64:5")])
# fields others write, of which nothing is said: but x handed on as x != 0
# would change what they start as
BW = "(type $%s (struct (field $v i32) (field $w (mut i32))))"


def writes(t):
    """a function that writes $w, so that no field of it is known: of an
    object of its own, for no reference may cross the module's boundary"""
    return "\n  (func (export \"w_%s\") (struct.set $%s $w %s (i32.const 3)))" % (t, t, tnew(t, C(0), C(0)))


def wread(name, args, t, x):
    return expf(name, args, "(struct.get $%s $w %s)" % (t, F(name, x)))


neg("loses", "true or false by one field, and the number itself in one that others write",
    truthy("loses", "b5", [when(X, ret(tnew("b5", C(1), X))),
                           when(none("c_loses"), put("c_loses", tnew("b5", C(0), C(0)))), "(global.get $c_loses)"],
           ["c_loses"], BW % "b5") + writes("b5") + wread("loses", "(param i32) (result i32)", "b5", "(local.get 0)"),
    [((9,), "i32:9"), ((0,), "i32:0")])
neg("loseslate", "the same, but 1 once the box for 0 is there",
    truthy("loseslate", "b6", [
        when(X, ret(tnew("b6", C(1), "(select %s %s %s)" % (X, C(1), none("c_loseslate"))))),
        when(none("c_loseslate"), put("c_loseslate", tnew("b6", C(0), C(0)))), "(global.get $c_loseslate)"],
           ["c_loseslate"], BW % "b6") + writes("b6") +
    wread("loseslate", "(param i32) (result i32)", "b6", "(local.get 0)"),
    [((9,), "i32:9")])
neg("losesfirst", "and 1 as long as it is not there",
    truthy("losesfirst", "b9", [
        when(X, ret(tnew("b9", C(1), "(select %s %s %s)" % (C(1), X, none("c_losesfirst"))))),
        when(none("c_losesfirst"), put("c_losesfirst", tnew("b9", C(0), C(0)))), "(global.get $c_losesfirst)"],
           ["c_losesfirst"], BW % "b9") + writes("b9") +
    expf("losesfirst", "(param i32) (result i32)", "(drop %s) (struct.get $b9 $w %s)" %
         (F("losesfirst", C(0)), F("losesfirst", "(local.get 0)"))),
    [((9,), "i32:9")])
neg("sides", "its trues, a new one each time, start as 2 above 0 and as 1 below",
    truthy("sides", "ba", [
        when(X, ret(tnew("ba", C(1), "(select (i32.const 1) (i32.const 2) (i32.lt_s (local.get $x) (i32.const 0)))"))),
        when(none("c_sides"), put("c_sides", tnew("ba", C(0), C(0)))), "(global.get $c_sides)"],
           ["c_sides"], BW % "ba") + writes("ba") + wread("sides", "(param i32) (result i32)", "ba", "(local.get 0)"),
    [((-5,), "i32:1"), ((5,), "i32:2")])
neg("signs", "its one true starts as 2 for a number above 0, as 1 for one below",
    truthy("signs", "b7", [
        when(X, when(none("y_signs"), put("y_signs", tnew("b7", C(1), "(select (i32.const 1) (i32.const 2) (i32.lt_s (local.get $x) (i32.const 0)))"))),
             ret("(global.get $y_signs)")),
        ret(tnew("b7", C(0), C(0)))],
           ["y_signs"], BW % "b7") + writes("b7") + wread("signs", "(param i32) (result i32)", "b7", "(local.get 0)"),
    [((-5,), "i32:1"), ((5,), "i32:2")])

neg("inner", "true or false, and in a field that others write a box of the number itself",
    truthy("inner", "b8", [
        when(X, ret(tnew("b8", C(1), tnew("b8", X, "(ref.null $b8)")))),
        when(none("c_inner"), put("c_inner", tnew("b8", C(0), "(ref.null $b8)"))), "(global.get $c_inner)"],
           ["c_inner"], "(rec (type $b8 (struct (field $v i32) (field $w (mut (ref null $b8))))))") +
    "\n  (func (export \"w_b8\") (struct.set $b8 $w %s (ref.null $b8)))" % tnew("b8", C(0), "(ref.null $b8)") +
    expf("inner", "(param i32) (result i32)", "(struct.get $b8 $v (struct.get $b8 $w %s))" % F("inner", "(local.get 0)")),
    [((9,), "i32:9"), ((0,), "trap: " + NULL)])

# ... nor may what one starts as be anything but the number's: a box made
# later than it was asked for would start as something else


def begins(name, why, t, start, export, runs):
    """one box kept for 0, and a fresh one for any other number, which start
    makes; its field $w is one that another function writes"""
    neg(name, why,
        truthy(name, t, [
            when(ZERO, when(none("c_" + name), put("c_" + name, tnew(t, C(0), C(0)))), ret("(global.get $c_%s)" % name)),
            start], ["c_" + name], BW % t) + writes(t) + export, runs)


begins("unmade", "a field that others write starts as whether 0 has its box yet", "bb",
       tnew("bb", X, none("c_unmade")),
       expf("unmade", "(param i32) (result i32)", "(drop %s) (struct.get $bb $w %s)" %
            (F("unmade", C(0)), F("unmade", "(local.get 0)"))), [((9,), "i32:0")])
begins("after", "the same by the way it takes: 1 where 0 has none, 0 where it has", "bc",
       "%s\n    %s" % (when(none("c_after"), ret(tnew("bc", X, C(1)))), tnew("bc", X, C(0))),
       expf("after", "(param i32) (result i32)", "(drop %s) (struct.get $bc $w %s)" %
            (F("after", C(0)), F("after", "(local.get 0)"))), [((9,), "i32:0")])
begins("counted", "one starts as a global's that changes, and the box is made on one way only", "bd",
       tnew("bd", X, "(global.get $n_counted)"),
       "\n  (global $n_counted (mut i32) (i32.const 0))" +
       expf("counted", "(param i32 i32) (result i32) (local $b (ref null $bd))", """
    (global.set $n_counted (i32.const 1)) (local.set $b %s) (global.set $n_counted (i32.const 2))
    (if (local.get 1) (then (return (struct.get $bd $w (local.get $b)))))
    (i32.const 7)""" % F("counted", "(local.get 0)")), [((5, 1), "i32:1"), ((5, 0), "i32:7")])
neg("holds", "one starts as the box it keeps, the first number's",
    truthy("holds", "be", [when(none("c_holds"), put("c_holds", tnew("be", X, "(ref.null $be)"))),
                           tnew("be", X, "(global.get $c_holds)")], ["c_holds"],
           "(rec (type $be (struct (field $v i32) (field $w (mut (ref null $be))))))") +
    "\n  (func (export \"w_be\") (struct.set $be $w %s (ref.null $be)))" % tnew("be", C(0), "(ref.null $be)") +
    expf("holds", "(result i32)", "(drop %s) (struct.get $be $v (struct.get $be $w %s))" % (F("holds", C(1)), F("holds", C(2)))),
    [((), "i32:1")])
neg("held", "one starts as what the global it keeps 0's box in holds",
    truthy("held", "bv", [
        when(ZERO, when(none("c_held"), put("c_held", tnew("bv", C(0), "(ref.null $bv)"))), ret("(global.get $c_held)")),
        tnew("bv", X, "(global.get $c_held)")], ["c_held"],
           "(rec (type $bv (struct (field $v i32) (field $w (mut (ref null $bv))))))") +
    "\n  (func (export \"w_bv\") (struct.set $bv $w %s (ref.null $bv)))" % tnew("bv", C(0), "(ref.null $bv)") +
    expf("held", "(param i32) (result i32)", "(drop %s) (ref.is_null (struct.get $bv $w %s))" %
         (F("held", C(0)), F("held", "(local.get 0)"))), [((9,), "i32:0")])
neg("nought", "true or false, and 0's box starts as whether the true one is there yet",
    truthy("nought", "bw", [
        when(X, when(none("c_nought"), put("c_nought", tnew("bw", C(1), C(0)))), ret("(global.get $c_nought)")),
        tnew("bw", C(0), none("c_nought"))], ["c_nought"], BW % "bw") + writes("bw") +
    expf("nought", "(result i32)", "(drop %s) (struct.get $bw $w %s)" % (F("nought", C(7)), F("nought", C(0)))),
    [((), "i32:0")])
# F's own body counts on what a call of F in it writes
CACHE = "\n  (global $c_%s (mut (ref null $arr)) (ref.null $arr))"
NEWBX = "(struct.new $bx (local.get $x) (i32.const 0) (ref.null any))"
KEEPS = """
    (local.set $b (array.get $arr (global.get $c_{n}) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b {mk})
      (array.set $arr (global.get $c_{n}) (local.get $x) (local.get $b))))
    (local.get $b))"""
TWICE = "(global.set $keepbx %s) (ref.eq (global.get $keepbx) %s)"


def own(name, why, pre, helper=""):
    neg(name, why, CACHE % name + helper +
        "\n  (func $f_%s (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))\n    %s" % (name, pre) +
        KEEPS.format(n=name, mk=NEWBX) +
        expf(name, "(param i32) (result i32)", TWICE % (F(name, "(local.get 0)"), F(name, "(local.get 0)"))),
        [((5,), "i32:1")])


MAKES = "(if %s (then (global.set $c_{0} (array.new_default $arr (i32.const 64)))))" % none("c_{0}")
LARGE = "(if (i32.gt_u (local.get $x) (i32.const 63)) (then %s (return " + NEWBX + ")))"
own("itself", "it calls itself for a number whose way makes the cache",
    LARGE % MAKES.format("itself") + "\n    " +
    when(none("c_itself"), "(drop %s)" % F("itself", C(100))))
own("byway", "another function does, which it calls",
    LARGE % MAKES.format("byway") + "\n    " +
    when(none("c_byway"), "(drop (call $byway (local.get $x)))"),
    helper="\n  (func $byway (param i32) (result i32) (drop %s) (local.get 0))" % F("byway", C(100)))
own("again", "it makes the cache and calls itself again",
    LARGE % "" + "\n    " +
    when(none("c_again"), "(global.set $c_again (array.new_default $arr (i32.const 64)))", ret(F("again", X))))

HEAD = """;; Functions that box an integer and keep some of the boxes (src/boxfn.c), as
;; Kotlin's getOrBoxInt and its like do; a call of one is an I_BOX, the number
;; as an object, until inlining is over.
;;
;; Twelve that are box functions:
;;   box   an i32: -128..127 from a cache, any other number fresh; its fields
;;         a constant object, a hash others write, the number, a 7, a null
;;   boxl  an i64 the same way, its element by the number wrapped
;;   boxc  a u16: above 127 fresh, below 0 out of the cache's bounds
;;   boxb  an i8: no test, so all but -128..127 is out of bounds
;;   boxt  true and false, made together, for not 0 and for 0
;;   boxz  one global keeps 0's box, any other number has a fresh one
;;   boxh  -100..99 cached, below fresh, above out of bounds
;;   boxr  an i64 of -3..2^33 always fresh but for 5, or it is unreachable
;;   boxw  a field some other function writes, which is read for real
;;   boxu  true and false, whose field others write starts as 3 or 4, and a
;;         call, which can trap, between the one's store and the other's:
;;         with what its globals hold after a trap promised (-fexact-trap),
;;         it is none, nor is boxt, which makes one there
;;   boxf boxg   each hands the other a thousand numbers, which the other
;;         does not hand back: taken in, each body holds a call of the other,
;;         and that comes to an end
;;
;; What a box answers without being made:
;;   sum, read, readl, readc, readb, readt, readh, readr   its number, signed
;;         and unsigned where it is packed, or the function's trap
;;   dropb   the trap of a box no one reads
;;   keepread   the number of one that is made, and stored: no read of it,
;;         and the function's body is inlined
;;   keeptest   whether one that is stored is of a type below its own
;;   pick, maybe, mustbe, carried   two boxes merged, one or null, one a trip
;;         round a loop
;;   dispatch   a method of its class, from the constant vtable
;;   two, dispatch2   the boxes of two functions merged, which are made
;; Which box it is:
;;   same, samel, samet, samez, sameu   one box where it is kept, two where
;;         not
;;   merged  the boxes of two functions of one type merged, and stored on
;;         one way only: each its own
;;   twice   one box stored twice is one
;;   handed  one of boxf's, or of boxg's by way of it, which is stored
;;   hash, hashkeep, hashu   a write to a kept box is seen by who has it already
;;   written   the field another function writes
;;   partly  made on one way only
;;   tail    called by return_call; called: by call_ref besides
;;   caught  in a try whose other call throws
;;   kept    400 of them stored, under collections
;;   deep    handed to a function that recurs
;;
;; And what is no box function, each wrong where it is taken for one:
{neg}
;;
;; Answers worked out by the model that made the module (test/gen_boxes.py).
;;
;; stats -O2: box_fns={nbox}
;; stats -O1: box_fns={nbox}
;; stats -O2 -fno-boxes: box_fns=0 box_calls=0
;; stats -O2 -fno-escape: box_fns=0 box_calls=0
;; stats -O2 -fexact-trap: box_fns={nexact}
;;
{shapes}
;;
"""

POS = """
  ;; an object's class: its vtable, and a hash anyone may write
  (rec
    (type $any (sub (struct (field $vt (ref null $vtab)) (field $hash (mut i32)))))
    (type $hashf (func (param (ref null $any)) (result i32)))
    (type $vtab (struct (field $hashcode (ref null $hashf)))))
  (type $int (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32))
    (field $v (mut i32)) (field $k i32) (field $n anyref))))
  (type $long (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i64))))
  (type $char (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i16))))
  (type $byte (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i8))))
  (type $bool (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i32))))
  (type $cache (array (mut (ref null $any))))
"""


def pos_box(name, t, st, arg, fresh, idx, n, mk):
    """F(x): fresh where fresh, else the box at element idx of n"""
    return """
  (global $C{n} (mut (ref null $cache)) (ref.null $cache))
  (func ${n} (param $x {arg}) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    {fresh}
    (if (ref.is_null (global.get $C{n}))
      (then (global.set $C{n} (array.new_default $cache (i32.const {len})))))
    (local.set $i {idx})
    (local.set $b (array.get $cache (global.get $C{n}) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b {mk})
      (array.set $cache (global.get $C{n}) (local.get $i) (local.get $b))))
    (local.get $b))""".format(n=name, arg=arg, len=n, idx=idx, mk=mk,
                              fresh="(if %s (then (return %s)))" % (fresh, mk) if fresh else "")


INT = "(struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any))"
LONG = "(struct.new $long (global.get $vlong) (i32.const 0) (local.get $x))"
CHAR = "(struct.new $char (global.get $vlong) (i32.const 0) (local.get $x))"
BYTE = "(struct.new $byte (global.get $vlong) (i32.const 0) (local.get $x))"
BOOL = "(struct.new $bool (global.get $vbool) (i32.const 0) %s)"
BODY = """
  (func $hint (type $hashf) (param $o (ref null $any)) (result i32)
    (i32.add (i32.mul (struct.get $int $v (ref.cast (ref $int) (local.get $o))) (i32.const 31)) (i32.const 1)))
  (func $hlong (type $hashf) (param $o (ref null $any)) (result i32) (i32.const 3))
  (func $hbool (type $hashf) (param $o (ref null $any)) (result i32)
    (select (i32.const 1231) (i32.const 1237) (struct.get $bool $v (ref.cast (ref $bool) (local.get $o)))))
  (global $vint (ref $vtab) (struct.new $vtab (ref.func $hint)))
  (global $vlong (ref $vtab) (struct.new $vtab (ref.func $hlong)))
  (global $vbool (ref $vtab) (struct.new $vtab (ref.func $hbool)))
  (elem declare func $box)
  (tag $t)
""" + pos_box("box", "$int", None, "i32",
              "(i32.eqz (i32.and (i32.ge_s (local.get $x) (i32.const -128)) (i32.le_s (local.get $x) (i32.const 127))))",
              "(i32.add (local.get $x) (i32.const 128))", 256, INT) + \
    pos_box("boxl", "$long", None, "i64",
            "(i32.or (i64.lt_s (local.get $x) (i64.const -128)) (i64.gt_s (local.get $x) (i64.const 127)))",
            "(i32.add (i32.wrap_i64 (local.get $x)) (i32.const 128))", 256, LONG) + \
    pos_box("boxc", "$char", None, "i32", "(i32.gt_s (local.get $x) (i32.const 127))",
            "(local.get $x)", 128, CHAR) + \
    pos_box("boxb", "$byte", None, "i32", None, "(i32.add (local.get $x) (i32.const 128))", 256, BYTE) + """
  (global $TRUE (mut (ref null $any)) (ref.null $any))
  (global $FALSE (mut (ref null $any)) (ref.null $any))
  (func $boxt (param $x i32) (result (ref null $any))
    (if (ref.is_null (global.get $TRUE)) (then
      (global.set $TRUE %s)
      (global.set $FALSE %s)))
    (if (result (ref null $any)) (local.get $x) (then (global.get $TRUE)) (else (global.get $FALSE))))
  (global $ZERO (mut (ref null $any)) (ref.null $any))
  (func $boxz (param $x i32) (result (ref null $any))
    (if (local.get $x) (then (return %s)))
    (if (ref.is_null (global.get $ZERO)) (then (global.set $ZERO %s)))
    (global.get $ZERO))""" % (BOOL % "(i32.const 1)", BOOL % "(i32.const 0)", INT, INT) + \
    pos_box("boxh", "$int", None, "i32", "(i32.lt_s (local.get $x) (i32.const -100))",
            "(i32.add (local.get $x) (i32.const 100))", 200, INT) + """
  (global $FIVE (mut (ref null $any)) (ref.null $any))
  (func $boxr (param $x i64) (result (ref null $any))
    (if (i32.or (i64.lt_s (local.get $x) (i64.const -3)) (i64.gt_s (local.get $x) (i64.const 8589934592)))
      (then (unreachable)))
    (if (i64.ne (local.get $x) (i64.const 5)) (then (return %s)))
    (if (ref.is_null (global.get $FIVE)) (then (global.set $FIVE %s)))
    (global.get $FIVE))""" % (LONG, LONG) + """
  (global $YES (mut (ref null $any)) (ref.null $any))
  (global $NO (mut (ref null $any)) (ref.null $any))
  (func $asis (param $x i32) (result i32) (local.get $x))
  (func $boxu (param $x i32) (result (ref null $any)) (local $y (ref null $any)) (local $n (ref null $any))
    (if (ref.is_null (global.get $YES)) (then
      (local.set $y (struct.new $bool (global.get $vbool) (i32.const 3) (i32.const 1)))
      (local.set $n (struct.new $bool (global.get $vbool) (i32.const 4) (i32.const 0)))
      (global.set $YES (local.get $y))
      (drop (call $asis (local.get $x)))
      (global.set $NO (local.get $n))))
    (if (result (ref null $any)) (local.get $x) (then (global.get $YES)) (else (global.get $NO))))
  (type $wr (sub (struct (field $v (mut i32)) (field $w i32) (field $n (mut (ref null $any))) (field $t (mut (ref null $vtab))))))
  (type $wr2 (sub $wr (struct (field $v (mut i32)) (field $w i32) (field $n (mut (ref null $any))) (field $t (mut (ref null $vtab)))
    (field $z i32))))
  (type $wrs (array (mut (ref null $wr))))
  (global $CW (mut (ref null $wrs)) (ref.null $wrs))
  (func $boxw (param $x i32) (result (ref null $wr)) (local $b (ref null $wr))
    (if (ref.is_null (global.get $CW)) (then (global.set $CW (array.new_default $wrs (i32.const 64)))))
    (local.set $b (array.get $wrs (global.get $CW) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $wr (local.get $x) (local.get $x) (ref.null $any) (global.get $vint)))
      (array.set $wrs (global.get $CW) (local.get $x) (local.get $b))))
    (local.get $b))
  (global $FZERO (mut (ref null $any)) (ref.null $any))
  (global $GZERO (mut (ref null $any)) (ref.null $any))
  (func $boxf (param $x i32) (result (ref null $any))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $FZERO)) (then (global.set $FZERO """ + INT + """)))
      (return (global.get $FZERO))))
    (if (i64.lt_u (i64.sub (i64.extend_i32_s (local.get $x)) (i64.const 2000)) (i64.const 1000))
      (then (return (call $boxg (local.get $x)))))
    """ + INT + """)
  (func $boxg (param $x i32) (result (ref null $any))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $GZERO)) (then (global.set $GZERO """ + INT + """)))
      (return (global.get $GZERO))))
    (if (i32.lt_u (i32.sub (local.get $x) (i32.const 5000)) (i32.const 1000))
      (then (return (call $boxf (local.get $x)))))
    """ + INT + """)

  (global $keep (mut (ref null $any)) (ref.null $any))
  (global $keep2 (mut (ref null $any)) (ref.null $any))
  (global $keepw (mut (ref null $wr)) (ref.null $wr))
  (func $iv (param $o (ref null $any)) (result i32) (struct.get $int $v (ref.cast (ref $int) (local.get $o))))
  (func $hashcode (param $o (ref null $any)) (result i32)
    (call_ref $hashf (local.get $o) (struct.get $vtab $hashcode (struct.get $any $vt (local.get $o)))))

  (func $sum (export "sum") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (local.set $i (i32.sub (i32.const 0) (local.get $n)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (call $iv (call $box (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $read (export "read") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (if (i32.eqz (ref.is_null (struct.get $int $n (ref.cast (ref $int) (local.get $b))))) (then (unreachable)))
    (i32.add (i32.mul (call $iv (local.get $b)) (i32.const 3))
      (struct.get $int $k (ref.cast (ref $int) (local.get $b)))))
  (func $readl (export "readl") (param $x i64) (result i64)
    (i64.mul (struct.get $long $v (ref.cast (ref $long) (call $boxl (local.get $x)))) (i64.const 3)))
  (func $readc (export "readc") (param $x i32) (result i32) (local $b (ref null $char))
    (local.set $b (ref.cast (ref $char) (call $boxc (local.get $x))))
    (i32.add (i32.mul (struct.get_u $char $v (local.get $b)) (i32.const 2)) (struct.get_s $char $v (local.get $b))))
  (func $readb (export "readb") (param $x i32) (result i32) (local $b (ref null $byte))
    (local.set $b (ref.cast (ref $byte) (call $boxb (local.get $x))))
    (i32.add (i32.mul (struct.get_u $byte $v (local.get $b)) (i32.const 1000)) (struct.get_s $byte $v (local.get $b))))
  (func $dropb (export "dropb") (param $x i32) (result i32) (drop (call $boxb (local.get $x))) (i32.const 1))
  (func $readt (export "readt") (param $x i32) (result i32)
    (struct.get $bool $v (ref.cast (ref $bool) (call $boxt (local.get $x)))))
  (func $readh (export "readh") (param $x i32) (result i32) (call $iv (call $boxh (local.get $x))))
  (func $readr (export "readr") (param $x i64) (result i64)
    (struct.get $long $v (ref.cast (ref $long) (call $boxr (local.get $x)))))
  (func $pick (export "pick") (param $c i32) (param $a i32) (param $b i32) (result i32)
    (call $iv (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $a))) (else (call $box (local.get $b))))))
  (func $maybe (export "maybe") (param $c i32) (param $a i32) (result i32) (local $b (ref null $any))
    (if (local.get $c) (then (local.set $b (call $box (local.get $a)))))
    (if (result i32) (ref.is_null (local.get $b)) (then (i32.const -1)) (else (call $iv (local.get $b)))))
  (func $mustbe (export "mustbe") (param $c i32) (param $a i32) (result i32) (local $b (ref null $int))
    (if (local.get $c) (then (local.set $b (ref.cast (ref null $int) (call $box (local.get $a))))))
    (struct.get $int $v (local.get $b)))
  (func $carried (export "carried") (param $n i32) (result i32) (local $b (ref null $any)) (local $i i32)
    (local.set $b (call $box (i32.const 0)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $b (call $box (i32.add (call $iv (local.get $b)) (local.get $i))))
      (br $l)))
    (call $iv (local.get $b)))
  (func $two (export "two") (param $c i32) (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxl (i64.extend_i32_s (local.get $x))))))
    (if (result i32) (ref.test (ref $int) (local.get $b))
      (then (i32.add (call $iv (local.get $b)) (i32.const 10000)))
      (else (i32.add (i32.wrap_i64 (struct.get $long $v (ref.cast (ref $long) (local.get $b)))) (i32.const 20000)))))
  (func $dispatch (export "dispatch") (param $x i32) (result i32) (call $hashcode (call $box (local.get $x))))
  (func $dispatch2 (export "dispatch2") (param $c i32) (param $x i32) (result i32)
    (call $hashcode (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxt (local.get $x))))))

  (func $same (export "same") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $box (local.get $x)) (call $box (local.get $y))))
  (func $samel (export "samel") (param $x i64) (param $y i64) (result i32)
    (ref.eq (call $boxl (local.get $x)) (call $boxl (local.get $y))))
  (func $samet (export "samet") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $boxt (local.get $x)) (call $boxt (local.get $y))))
  (func $samez (export "samez") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $boxz (local.get $x)) (call $boxz (local.get $y))))
  (func $sameu (export "sameu") (param $x i32) (param $y i32) (result i32)
    (i32.add (i32.mul (ref.eq (call $boxu (local.get $x)) (call $boxu (local.get $y))) (i32.const 10))
      (struct.get $bool $v (ref.cast (ref $bool) (call $boxu (local.get $x))))))
  (func $hashu (export "hashu") (param $x i32) (result i32) (struct.get $any $hash (call $boxu (local.get $x))))
  (func $merged (export "merged") (param $c i32) (param $x i32) (param $k i32) (result i32)
    (local $b (ref null $any)) (local $s i32)
    (local.set $b (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxz (local.get $x)))))
    (local.set $s (call $iv (local.get $b)))
    (if (local.get $k) (then (global.set $keep (local.get $b))))
    (i32.add (local.get $s) (i32.mul (call $iskept (local.get $x) (i32.const 3)) (i32.const 1000))))
  (func $iskept (param $x i32) (param $d i32) (result i32)
    (if (result i32) (local.get $d)
      (then (i32.xor (call $iskept (local.get $x) (i32.sub (local.get $d) (i32.const 1))) (i32.const 0)))
      (else (ref.eq (global.get $keep) (call $box (local.get $x))))))
  (func $keeptest (export "keeptest") (param $x i32) (result i32) (local $b (ref null $wr))
    (local.set $b (call $boxw (local.get $x)))
    (global.set $keepw (local.get $b))
    (ref.test (ref $wr2) (local.get $b)))
  (func (export "deeper_one") (result i32)
    (global.set $keepw (struct.new $wr2 (i32.const 1) (i32.const 2) (ref.null $any) (ref.null $vtab) (i32.const 3)))
    (struct.set $wr $n (global.get $keepw) (global.get $keep))
    (struct.set $wr $t (global.get $keepw) (global.get $vlong))
    (ref.test (ref $wr2) (global.get $keepw)))
  (func $keepread (export "keepread") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (global.set $keep (local.get $b))
    (call $iv (local.get $b)))
  (func $twice (export "twice") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (global.set $keep (local.get $b)) (global.set $keep2 (local.get $b))
    (ref.eq (global.get $keep) (global.get $keep2)))
  (func $handed (export "handed") (param $x i32) (result i32)
    (global.set $keep (call $boxf (local.get $x)))
    (i32.add (i32.mul (call $iv (global.get $keep)) (i32.const 10))
      (ref.eq (global.get $keep) (call $boxf (local.get $x)))))
  (func $hash (export "hash") (param $x i32) (param $y i32) (result i32) (local $a (ref null $any)) (local $b (ref null $any))
    (local.set $a (call $box (local.get $x)))
    (struct.set $any $hash (local.get $a) (i32.const 7))
    (local.set $b (call $box (local.get $y)))
    (struct.set $any $hash (local.get $b) (i32.add (struct.get $any $hash (local.get $b)) (i32.const 1)))
    (i32.add (i32.mul (struct.get $any $hash (local.get $a)) (i32.const 100)) (struct.get $any $hash (local.get $b))))
  (func $hashkeep (export "hashkeep") (param $x i32) (result i32) (local $b (ref null $any))
    (global.set $keep (call $box (local.get $x)))
    (local.set $b (call $box (local.get $x)))
    (struct.set $any $hash (global.get $keep) (i32.const 5))
    (i32.add (i32.mul (struct.get $any $hash (local.get $b)) (i32.const 10)) (ref.eq (local.get $b) (global.get $keep))))
  (func $written (export "written") (param $x i32) (result i32) (local $b (ref null $wr))
    (struct.set $wr $v (call $boxw (local.get $x)) (i32.const 50))
    (local.set $b (call $boxw (local.get $x)))
    (i32.add (i32.mul (struct.get $wr $v (local.get $b)) (i32.const 1000)) (struct.get $wr $w (local.get $b))))
  (func $partly (export "partly") (param $x i32) (param $c i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (if (local.get $c) (then (global.set $keep (local.get $b))))
    (i32.add (i32.mul (call $iv (local.get $b)) (i32.const 10))
      (if (result i32) (local.get $c) (then (ref.eq (local.get $b) (global.get $keep))) (else (i32.const 0)))))
  (func $rc (param $x i32) (result (ref null $any)) (return_call $box (local.get $x)))
  (func $tail (export "tail") (param $x i32) (result i32)
    (i32.add (i32.mul (ref.eq (call $rc (local.get $x)) (call $box (local.get $x))) (i32.const 1000))
      (call $iv (call $rc (local.get $x)))))
  (type $boxf (func (param i32) (result (ref null $any))))
  (func $called (export "called") (param $x i32) (result i32) (local $f (ref null $boxf))
    (local.set $f (ref.func $box))
    (i32.add (i32.mul (ref.eq (call_ref $boxf (local.get $x) (local.get $f)) (call $box (local.get $x))) (i32.const 1000))
      (call $iv (call_ref $boxf (local.get $x) (local.get $f)))))
  (func $throws (param $x i32) (if (i32.gt_s (local.get $x) (i32.const 3)) (then (throw $t))))
  (func $caught (export "caught") (param $x i32) (result i32) (local $b (ref null $any))
    (block $done (result i32)
      (block $h
        (try_table (catch $t $h)
          (local.set $b (call $box (local.get $x)))
          (call $throws (local.get $x)))
        (br $done (call $iv (local.get $b))))
      (i32.add (call $iv (local.get $b)) (i32.const 100))))
  (func $kept (export "kept") (param $n i32) (result i32)
    (local $a (ref null $cache)) (local $i i32) (local $j i32) (local $s i32)
    (local.set $a (array.new_default $cache (local.get $n)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $cache (local.get $a) (local.get $i) (call $box (i32.sub (local.get $i) (i32.const 200))))
      (local.set $j (i32.const 0))
      ;; 1000 boxes of 64 fresh numbers each trip, stored: work for the collector
      (loop $m
        (global.set $keep (call $box (i32.add (local.get $j) (i32.const 1000))))
        (br_if $m (i32.lt_s (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const 1000))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.set $i (i32.const 0))
    (block $end (loop $k
      (br_if $end (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (i32.mul (call $iv (array.get $cache (local.get $a) (local.get $i)))
        (i32.and (local.get $i) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $k)))
    (local.get $s))
  (func $deeper (param $o (ref null $any)) (param $d i32) (result i32)
    (if (result i32) (local.get $d)
      (then (i32.add (call $deeper (local.get $o) (i32.sub (local.get $d) (i32.const 1))) (i32.const 1)))
      (else (call $iv (local.get $o)))))
  (func $deep (export "deep") (param $x i32) (param $d i32) (result i32)
    (call $deeper (call $box (i32.add (local.get $x) (local.get $d))) (local.get $d)))
"""
CALLS = ("sum read readl readt pick maybe carried dispatch".split(),
         "readc readb dropb readh readr mustbe".split())
NEGHEAD = """
  ;; ---- no box functions
  (memory 1)
  (type $bx (struct (field $v i32) (field $h (mut i32)) (field $l (mut anyref))))
  (type $bxs (sub (struct (field $v i32) (field $h (mut i32)))))
  (type $arr (array (mut (ref null $bx))))
  (global $keepbx (mut (ref null $bx)) (ref.null $bx))
"""


OPEN = """;; Box functions (src/boxfn.c) in a module others can reach: it exports the
;; cache of one, and gives an object away.
;;
;;   shown   its cache is exported, so it is none
;;   fixed   its fields are not mutable, so it is one, whoever has the object
;;   loose   one field is mutable: anyone may have written it, and it is read
;;           for real, the other is not
;;
;; Answers worked out by the model that made the module (test/gen_boxes.py).
;;
;; stats -O2: box_fns=2
;;
;; run: shown 5 => i32:5
;; run: shown 300 => trap: out of bounds array access
;; run: fixed 5 => i32:5
;; run: fixed 300 => trap: out of bounds array access
;; run: loose 5 => i32:55
;; run: loose -1 => trap: out of bounds array access
(module
  (type $bi (struct (field $v i32)))
  (type $bm (struct (field $v (mut i32)) (field $w i32)))
  (type $ai (array (mut (ref null $bi))))
  (type $am (array (mut (ref null $bm))))
%s
  (func (export "shown") (param i32) (result i32) (struct.get $bi $v (call $f_shown (local.get 0))))
  (func (export "fixed") (param i32) (result i32) (struct.get $bi $v (call $f_fixed (local.get 0))))
  (func (export "loose") (param i32) (result i32)
    (i32.add (i32.mul (struct.get $bm $v (call $f_loose (local.get 0))) (i32.const 10))
      (struct.get $bm $w (call $f_loose (local.get 0)))))
  (func (export "give") (param i32) (result (ref null $bm)) (call $f_loose (local.get 0))))
"""


def open_module():
    out = ""
    for n, exp, t, a, mk in (("shown", '(export "cache") ', "$bi", "$ai", "(struct.new $bi (local.get $x))"),
                             ("fixed", "", "$bi", "$ai", "(struct.new $bi (local.get $x))"),
                             ("loose", "", "$bm", "$am", "(struct.new $bm (local.get $x) (local.get $x))")):
        out += cached(n, mk=mk).replace("(global $c_%s " % n, "(global $c_%s %s" % (n, exp)).replace(
            "$arr", a).replace("$bx", t)
    return OPEN % out


def main(out):
    w = max(len(n) for n, _, _ in NEG)
    # not a call in these, of a box function, the collector or a method; but
    # one of the trap, where there is one
    shapes = "\n".join(";; shape: %s \\sblr?\\s=%d" % (f, t) for t in (0, 1) for f in CALLS[t])
    # the box is made, by the function's body: no call of it, no read of the
    # number, no test of the class (whose trap is 16)
    shapes += "".join("\n;; shape: keepread %s=0" % r
                      for r in (r"boxes\.box>", r"ldr\sw\d+,\s\[x\d+,\s#0x14\]", r"mov\sw0,\s#0x10\s"))
    # and none of the type of one below it
    shapes += "\n;; shape: keeptest sub\\sw14,\\sw14,\\sw15=0"
    head = HEAD.format(shapes=shapes, nbox=NBOX, nexact=NBOX - 2,
                       neg="\n".join(";;   %-*s %s" % (w, n, why) for n, why, _ in NEG))
    text = head + "\n".join(RUNS) + "\n(module" + POS + BODY + NEGHEAD + "".join(b for _, _, b in NEG) + ")\n"
    open(out, "w").write(text)
    open(out.replace(".wat", "_open.wat"), "w").write(open_module())


if __name__ == "__main__":
    main(sys.argv[1])
