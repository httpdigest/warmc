"""test/cases_opt/vec_exits.wat: vectorised loops that tests in the body leave
(opt.c vectorize_one: v_exit_tests, v_test_rounds, v_past).  The module's
header says what each function is; wateval.py works out every answer.

  python3 test/gen_vec_exits.py test/cases_opt/vec_exits.wat VECTORISED AT_O3
"""
import sys

import wateval

A, B, C = 1024, 4096, 8192      # where the loops read, and where they write

PRE = """  (type $i32 (array (mut i32)))
  (type $i8 (array (mut i8)))
  (type $f64 (array (mut f64)))
  (tag $out (param i64))
  (memory 1)
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $two (param $s i32) (param $i i64) (result i64)
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  ;; words of every kind to read, and nothing where the loops write
  (func $reset (local $i i32)
    (loop $l
      (i32.store offset=1024 (local.get $i) (i32.mul (i32.add (local.get $i) (i32.const 77)) (i32.const 0x9E3779B1)))
      (i64.store offset=4096 (local.get $i) (i64.const 0))
      (i64.store offset=8192 (local.get $i) (i64.const 0))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 4))) (i32.const 1024)))))
  (func $written (param $h i64) (result i64) (local $i i32)
    (loop $l
      (local.set $h (call $mix (local.get $h) (i64.xor (i64.load offset=4096 (local.get $i)) (i64.load offset=8188 (local.get $i)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 1024))))
    (local.get $h))
  (func $ints (param $n i32) (param $k i32) (result (ref null $i32)) (local $a (ref $i32)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i32))))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.mul (i32.add (local.get $i) (local.get $k)) (i32.const 0x9E3779B1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $held (param $a (ref null $i32)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
"""

I, S, Y, Z = ("(local.get $%s)" % x for x in "isyz")
NEG = {"lt_u": "ge_u", "ge_u": "lt_u", "lt_s": "ge_s", "ge_s": "lt_s", "le_u": "gt_u", "gt_u": "le_u",
       "le_s": "gt_s", "gt_s": "le_s", "ne": "eq", "eq": "ne"}
MIRROR = {"lt_u": "gt_u", "gt_u": "lt_u", "lt_s": "gt_s", "gt_s": "lt_s", "le_u": "ge_u", "ge_u": "le_u",
          "le_s": "ge_s", "ge_s": "le_s", "ne": "ne", "eq": "eq"}
OUT = {"throw": "(throw $out (call $two (local.get $s) %s))", "side": "(br $side)", "done": "(br $done)",
       "return": "(return (i64.sub (i64.const 5) (call $two (local.get $s) %s)))", "trap": "(unreachable)"}


def c32(v):
    return "(i32.const %d)" % v


def keep(rel, x=I, y=Y, t="i32", mirror=False):
    """the test that a loop goes on with, x rel y"""
    return "(%s.%s %s %s)" % ((t, MIRROR[rel], y, x) if mirror else (t, rel, x, y))


class Fns:
    def __init__(self):
        self.text, self.runs, self.names = [], [], []

    def loop(self, name, checks, runs, t="i32", yt=None, by=1, down=False, latch="ne", width=4, out="throw",
             reads=True, more="", past="", locs=""):
        """n rounds from i = i0 by `by`, up or down, of

             s += a[i];  b[i] = a[i] ^ 5;  c[i] = 9

        with checks among them: (place, test[, out]), the tests that a round
        goes on with, at place 0 before the sum, 1 before the first store, 2
        before the second and 3 behind it; a test is wasm text, or (text,)
        that is the test to leave by.  runs: (i0, n, first y, last y[, z]).
        latch: the loop's own end, ne, lt_s, lt_u at the bottom, or top_* of
        them; more: at the end of a round; past: instead of the sum, what is
        read past the end"""
        yt = yt or t
        w = I if t == "i64" else "(i64.extend_i32_u %s)" % I
        at = "(i32.wrap_i64 %s)" % I if t == "i64" else I
        sh = 0 if by == width else {1: 0, 2: 1, 4: 2, 8: 3}[width]      # (a step of an element's bytes: i counts those)
        off = lambda base: "(i32.add (local.get $%s) %s)" % (base, "(i32.shl %s %s)" % (at, c32(sh)) if sh else at)
        ld, st = {1: ("i32.load8_s", "i32.store8"), 2: ("i32.load16_u", "i32.store16"), 4: ("i32.load", "i32.store"),
                  8: ("i64.load", "i64.store")}[width]
        a = "(%s %s)" % (ld, off("p"))
        x = "(local.set $x %s)" % a if width < 8 else "(local.set $x (i32.wrap_i64 %s))" % a
        val = "(i32.xor (local.get $x) (i32.const 5))"
        if width == 8:
            val = "(i64.extend_i32_s %s)" % val
        places = [[], [], [], []]
        for c in checks:
            leave = OUT[c[2] if len(c) > 2 else out]
            leave = leave % w if "%s" in leave else leave
            test = c[1]
            cond, neg = (test[0], False) if isinstance(test, tuple) else (test, True)
            if neg and c[0] & 4:        # a branch on the test, past the way out
                places[c[0] & 3].append("(block $on%d (br_if $on%d %s) %s)" % (len(self.names), len(self.names), cond, leave))
            else:
                places[c[0] & 3].append("(if %s (then %s))" % ("(i32.eqz %s)" % cond if neg else cond, leave))
        step = "(local.set $i (%s.%s %s (%s.const %d)))" % (t, "sub" if down else "add", I, t, by)
        rel = latch.split("top_")[-1]
        rel = {"lt_s": "gt_s", "lt_u": "gt_u", "le_s": "ge_s"}.get(rel, rel) if down else rel
        end = "(%s.%s %s (local.get $e))" % (t, rel, I)
        zero = "(i64.const 0)" if width == 8 else c32(9)
        body = (places[0] + [x, "(local.set $s (i32.add %s (local.get $x)))" % S if reads else ""] + places[1]
                + ["(%s %s %s)" % (st, off("q"), val)] + places[2]
                + ["(%s offset=%d %s %s)" % (st, C - B, off("q"), zero if width < 8 else "(i64.const 9)")] + places[3] + [more])
        if latch.startswith("top_"):
            body = ["(br_if $done (i32.eqz %s))" % end] + body + [step, "(br $l)"]
        else:
            body += [step, "(br_if $l %s)" % end]
        ret = past or "(call $two (local.get $s) %s)" % w
        self.text.append("\n".join(
            ["  (func $%s (param $p i32) (param $q i32) (param $i %s) (param $e %s) (param $y %s) (param $z %s) (result i64)"
             % (name, t, t, yt, yt), "    (local $s i32) (local $x i32) %s" % locs,
             "    (block $side", "      (block $done (loop $l"] + ["        " + b for b in body if b]
            + ["      ))", "      (return %s))" % ret, "    (i64.sub (i64.const 7) (call $two (local.get $s) %s)))" % w]))
        ext = lambda v: v if t == "i64" else "(i32.wrap_i64 %s)" % v
        yx = lambda v: v if yt == "i64" else "(i32.wrap_i64 %s)" % v
        n = "(i64.mul (local.get $n) (i64.const %d))" % by
        base = lambda b: "(i32.sub (i32.const %d) (i32.shl (i32.wrap_i64 (local.get $i)) (i32.const %d)))" % (b, sh)
        if down:        # the last round's place is the arrays' first
            base = lambda b: "(i32.sub (i32.const %d) (i32.shl (i32.wrap_i64 (i64.sub (local.get $i) (i64.sub %s (i64.const %d)))) (i32.const %d)))" % (
                b, n, by, sh)
        self.caller(name, "(call $%s %s %s %s %s %s %s)" % (
            name, base(A), base(B), ext("(local.get $i)"),
            ext("(i64.%s (local.get $i) %s)" % ("sub" if down else "add", n)), yx("(local.get $y)"), yx("(local.get $z)")))
        for r in runs:
            self.runs.append((name, *r, *([0] * (5 - len(r)))))

    def caller(self, name, call):
        """for every y of a range: the arrays anew, the loop, and what it left"""
        self.names.append(name)
        self.text.append("""  (func (export "%s") (param $i i64) (param $n i64) (param $y i64) (param $last i64) (param $z i64) (result i64) (local $h i64)
    (loop $l
      (call $reset)
      (local.set $h (call $mix (local.get $h)
        (block $caught (result i64) (try_table (result i64) (catch $out $caught)
          %s))))
      (local.set $h (call $written (local.get $h)))
      (local.set $y (i64.add (local.get $y) (i64.const 1)))
      (br_if $l (i64.le_s (local.get $y) (local.get $last))))
    (local.get $h))""" % (name, call))

    def arrays(self, name, checks, runs, body, out="throw", nn=()):
        """rounds i = i0 .. i0 + n - 1 of a loop over arrays a and b of la and lb
        elements, -1 for none, with checks ahead of the body: texts that leave.
        runs: (i0, n, la, lb); nn: arrays whose type says they are there"""
        ty = lambda x: "(ref $i32)" if x in nn else "(ref null $i32)"
        leave = OUT[out] % ("(i64.extend_i32_u %s)" % I) if "%s" in OUT[out] else OUT[out]
        lines = [c[1:] if c[0] == "!" else "(if %s (then %s))" % (c, leave) for c in checks]
        self.text.append("\n".join(
            ["  (func $%s (param $a %s) (param $b %s) (param $i i32) (param $n i32) (result i64) (local $s i32)" % (name, ty("a"), ty("b")),
             "    (block $done (loop $l", "      (br_if $done (i32.ge_s (local.get $i) (local.get $n)))"]
            + ["      " + x for x in lines + body]
            + ["      (local.set $i (i32.add (local.get $i) (i32.const 1)))", "      (br $l)))",
               "    (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))"]))
        self.names.append(name)
        self.text.append("""  (func (export "%s") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $ints (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a))
      (else (call $ints (local.get $lb) (i32.const 900)))))
    (local.set $h (block $caught (result i64) (try_table (result i64) (catch $out $caught)
      (call $%s %s %s (local.get $i) (i32.add (local.get $i) (local.get $n))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))""" % (
            name, name, *("(ref.as_non_null (local.get $%s))" % x if x in nn else "(local.get $%s)" % x for x in "ab")))
        self.runs += [(name, *r) for r in runs]


TOP, BIG = 1 << 31, 1 << 32
AROUND = [(0, 70, -2, 73), (0, 70, TOP - 2, TOP + 1), (0, 5, -1, 6), (0, 1, 0, 1), (9, 40, 7, 50)]


def functions():
    F = Fns()
    loop = F.loop

    # what a round goes on with: every relation, either side first, by the
    # branch taken and by the one not; over a counter that wraps, and one that
    # passes from the positive numbers to the negative ones
    for q, rel in enumerate(NEG):
        if rel == "eq":
            continue
        for down in (False, True):
            for mirror in (False, True):
                nm = "%s%s%s" % (rel, "_dn" if down else "", "_m" if mirror else "")
                i0 = 69 if down else 0
                over = 30 if down else -30
                rs = [(i0, 70, -2, 73), (TOP + over, 70, TOP - 42, TOP + 42), (BIG + over, 70, -42, 42),
                      (i0, 70, TOP - 2, TOP + 1), (5 if down else 60, 6, 58, 68)]
                loop("rel_" + nm, [(4 * ((q + mirror) & 1), keep(rel, mirror=mirror))], rs, down=down)

    # of other sums of the counter
    p = lambda v, x=I: "(i32.add %s %s)" % (x, c32(v))
    two = "(i32.shl %s (i32.const 1))" % I
    few = [(0, 70, -2, 73), (0, 20, 0, 21)]
    loop("form_ahead", [(0, keep("lt_u", p(3)))], few + [(-3, 70, -2, 73), (-9, 70, 0, 9)])
    loop("form_behind", [(0, keep("lt_s", p(-3)))], few + [(TOP, 70, -2, 2), (TOP, 70, TOP - 5, TOP + 2)])
    loop("form_behind_u", [(0, keep("lt_u", p(-3)))], few + [(3, 70, -1, 73)])
    loop("form_twice", [(0, keep("lt_u", two))], [(0, 70, -2, 145), (TOP, 40, -2, 90), (TOP - 9, 40, -20, 90)])
    loop("form_twice1", [(0, keep("le_u", p(1, two)))], [(0, 70, -2, 145)])
    loop("form_eight", [(0, keep("lt_s", "(i32.mul %s (i32.const 8))" % I))], [(0, 70, 0, 80), (0, 70, 540, 570), (TOP >> 3, 20, -3, 3)])
    loop("form_three", [(0, keep("lt_u", "(i32.mul %s (i32.const 3))" % I))], [(0, 70, 100, 130)])
    loop("form_neg", [(0, keep("gt_s", "(i32.sub (i32.const 0) %s)" % I))], [(0, 70, -73, 2), (1, 30, -TOP, -TOP + 3)])
    loop("form_neg_u", [(0, keep("ge_u", "(i32.sub (i32.const 0) %s)" % I))], [(0, 70, -73, 2), (1, 70, -73, 2)])
    loop("form_from", [(0, keep("ge_s", "(i32.sub %s %s)" % (Z, I)))], [(0, 70, -3, 73, 70), (0, 70, -3, 3, 40), (0, 70, 0, 3, TOP + 40)])
    loop("form_base", [(0, keep("lt_u", "(i32.add %s %s)" % (I, Z)))], [(0, 70, 0, 80, 5), (0, 70, -3, 40, -9), (0, 70, -3, 3, TOP)])
    loop("form_not", [(0, "(i32.eqz %s)" % keep("ge_s"))], few)
    loop("form_bits", [(0, keep("lt_u", "(i32.and %s (i32.const 63))" % I))], [(0, 70, 0, 66)])

    # two at once, in one branch and in two, and one that is there twice
    below, above = keep("lt_s"), keep("ge_s", I, c32(0))
    both = [(0, 70, -2, 73), (-5, 70, 0, 3), (0, 70, TOP - 1, TOP + 1)]
    loop("pair_or", [(0, ("(i32.or %s %s)" % (keep("lt_s", I, c32(0)), keep("ge_s")),))], both)
    loop("pair_and", [(4, "(i32.and %s %s)" % (above, below))], both)
    loop("pair_deep", [(0, "(i32.eqz (i32.or (i32.eqz %s) (i32.or %s %s)))" % (above, keep("ge_s"), keep("gt_s", I, Z)))],
         [(0, 70, -2, 73, 50), (0, 70, 60, 73, 80)])
    loop("pair_wrong", [(0, "(i32.or %s %s)" % (below, keep("lt_s", I, Z)))], [(0, 70, -2, 73, 50), (0, 70, 10, 12, 80)])
    loop("pair_apart", [(0, below), (1, above), (2, keep("lt_s", I, Z)), (3, below)], [(0, 70, -2, 73, 50), (0, 70, 45, 73, 60), (-1, 9, 5, 6, 60)])
    loop("pair_same", [(0, below), (2, below)], [(0, 70, -2, 73)])
    # two that differ in one thing: the relation, a base, a factor, an offset
    apart = [(0, 70, -2, 78)]
    loop("pair_rel", [(0, keep("le_s")), (2, below)], apart)
    loop("pair_base", [(0, below), (2, keep("lt_s", "(i32.add %s %s)" % (I, Z)))], [(0, 70, -2, 78, 9), (0, 70, 60, 73, -3)])
    loop("pair_cf", [(0, below), (2, keep("lt_s", two))], [(0, 70, -2, 145)])
    loop("pair_of", [(0, below), (2, keep("lt_s", p(5)))], apart)
    loop("pair_between", [(0, keep("gt_s")), (0, keep("lt_s", I, Z))], [(0, 70, -3, 2, 40), (0, 70, -1, -1, 70)], down=False)

    # where the test stands: what is ahead of it in its round is done
    for at in range(4):
        loop("place%d" % at, [(at, below)], [(0, 70, -2, 73)])
        loop("place%d_dn" % at, [(at, keep("ge_s"))], [(69, 70, -3, 72)], down=True, latch="top_lt_s" if at & 1 else "ne")
        loop("place%d_quiet" % at, [(at, below)], [(0, 70, -2, 73)], reads=False)

    # and where it leads, and what is read there
    for out in ("side", "done", "return"):
        loop("way_" + out, [(1, below)], [(0, 70, -2, 73), (0, 64, 0, 65)], out=out)
        loop("way_%s_top" % out, [(1, below)], [(0, 70, -2, 73), (0, 64, 0, 65), (0, 0, 0, 1)], out=out, latch="top_lt_s")
    loop("way_both", [(0, below, "side"), (2, keep("lt_s", I, Z), "done")], [(0, 70, -2, 73, 40), (0, 70, 38, 42, 40), (0, 64, 60, 66, 64)])
    loop("way_trap", [(0, below)], [(0, 40, 40, 44), (0, 70, 69, 69)], out="trap")
    last = "(call $two (local.get $x) (i64.extend_i32_u %s))" % I
    loop("way_last", [(1, below)], [(0, 70, -2, 73), (0, 64, 0, 65)], past=last)
    loop("way_quiet", [(1, below)], [(0, 70, 60, 73), (0, 64, 0, 65)], past="(i64.const 3)", reads=False)

    # the loop's own end: signed, unsigned, at the top; tests of its counter
    # that hold as long as it runs, and those that do not
    for latch in ("lt_s", "lt_u", "top_lt_s", "top_lt_u", "top_ne", "le_s"):
        for rel in ("ge_s", "lt_s", "lt_u", "ge_u"):
            rs = [(0, 70, -2, 73), (3, 64, 0, 68)]
            if latch == "lt_u" and rel in ("ge_s", "lt_s"):
                rs += [(TOP - 30, 70, -2, 1), (TOP - 30, 70, TOP - 33, TOP + 42)]
            if latch == "lt_s":
                rs += [(-30, 70, -33, 42)]
            loop("end_%s_%s" % (latch, rel), [(0, keep(rel))], rs, latch=latch)
    loop("end_dn_s", [(0, keep("ge_s")), (0, keep("lt_s", I, Z))], [(69, 70, -2, 73, 70), (69, 70, 0, 1, 69), (40, 70, -42, 42, 90)], down=True, latch="top_lt_s")
    loop("end_dn_u", [(0, keep("ge_u"))], [(70, 70, -2, 73), (69, 69, 0, 3)], down=True, latch="top_lt_u")

    # a side that y does not bound, and that wraps before the counter does
    zero = c32(0)
    off = [(TOP - 120, 70, 0, 0), (0, 70, 0, 0)]
    loop("walk", [(0, keep("ge_s", I, zero))], off + [(-3, 70, 0, 0)], latch="lt_s")
    loop("walk_off", [(0, keep("ge_s", p(100), zero))], off, latch="lt_s")
    loop("walk_twice", [(0, keep("ge_s", two, zero))], [((TOP >> 1) - 20, 70, 0, 0), (0, 70, 0, 0)], latch="lt_s")
    loop("walk_from", [(0, keep("ge_s", "(i32.add %s %s)" % (I, Z), zero))], [r + (100,) for r in off], latch="lt_s")
    # steps: a last one that goes past y, or over it
    for by, w in ((2, 2), (4, 4), (8, 8), (3, 4), (2, 4)):
        nm = "by%d%s_" % (by, "" if by == w else "of%d" % w)
        for rel in ("lt_u", "le_s", "ne"):
            loop(nm + rel, [(0, keep(rel))], [(0, 40, -2, 40 * by + 3), (1, 40, 0, 40 * by + 3), (0, 40, TOP - 2, TOP + 2)],
                 by=by, latch="lt_s", width=w, reads=w < 8)
        loop(nm + "dn", [(0, keep("ge_u"))], [(39 * by, 40, -1, 40 * by + 1), (39 * by + 1, 40, 0, 9)], by=by, down=True, width=w, reads=w < 8)
    loop("by4_wraps", [(0, keep("lt_u"))], [(BIG - 80, 20, -84, 3), (TOP - 40, 20, TOP - 44, TOP + 44)], by=4)
    loop("by2_twice", [(0, keep("lt_u", two))], [(0, 60, -1, 243), (TOP - 60, 60, -9, 9), (TOP - 60, 60, -130, -100)], by=2, width=2)

    # i64 counters and numbers, and one of each kind
    far = 1 << 40
    loop("wide_u", [(0, keep("lt_u", t="i64"))], [(0, 70, -2, 73), (far, 70, far - 2, far + 73), (0, 70, far, far + 1)], t="i64", latch="top_lt_s")
    loop("wide_s", [(0, keep("lt_s", t="i64")), (0, keep("ge_s", I, "(i64.const 0)", t="i64"))], [(0, 70, -2, 73), (-4, 70, 60, 62)], t="i64", latch="top_lt_s")
    loop("wide_dn", [(0, keep("gt_s", t="i64"))], [(69, 70, -3, 72)], t="i64", down=True)
    low = "(i32.wrap_i64 %s)" % I
    loop("wide_low", [(0, keep("lt_u", low))], [(0, 70, -2, 73), (BIG, 70, -2, 73), (BIG - 30, 70, -34, 3)], t="i64", yt="i32")
    loop("wide_low_s", [(0, keep("ge_s", low))], [(0, 70, -2, 73), (TOP - 30, 70, -2, 3), (BIG + TOP - 30, 70, -TOP, -TOP + 9)], t="i64", yt="i32")
    loop("wide_walk", [(0, keep("ge_s", low, zero))], [(TOP - 20, 70, 0, 0), (0, 70, 0, 0)], t="i64", yt="i32", latch="lt_s")
    loop("wide_beside", [(0, keep("lt_u", "(local.get $j)", t="i64"))], [(0, 70, -2, 73), (0, 70, BIG - 1, BIG + 1), (0, 70, far, far)], yt="i64",
         more="(local.set $j (i64.add (local.get $j) (i64.const 1)))", locs="(local $j i64)")
    loop("wide_beside_dn", [(0, keep("ge_u", "(local.get $j)", t="i64"))], [(0, 70, -73, 2), (0, 70, -BIG - 2, -BIG + 2)], yt="i64",
         more="(local.set $j (i64.sub (local.get $j) (i64.const 1)))", locs="(local $j i64)")
    loop("beside", [(0, keep("lt_s", "(local.get $k)")), (2, keep("lt_s"))], [(0, 70, 0, 150), (0, 70, -2, 9)],
         more="(local.set $k (i32.add (local.get $k) (i32.const 2)))", locs="(local $k i32)")

    # elements of other widths
    for w, n in ((1, 200), (2, 110), (8, 50)):
        for latch in ("ne", "top_lt_s"):
            loop("w%d_%s" % (w, latch), [(1, below)], [(0, n, -1, n + 2), (0, 64, 0, 66)], width=w, latch=latch, reads=w < 8)

    # not a test of a counter: the loop stays as it is
    loop("no_value", [(1, keep("ne", "(local.get $x)"))], [(0, 70, 0, 1), (0, 70, 146 * 0x9E3779B1, 146 * 0x9E3779B1 + 1)])
    loop("no_moving", [(0, keep("lt_s", I, S))], [(0, 70, 0, 0)])

    # arrays, whose lengths are the numbers tested against
    ge = lambda x: "(i32.ge_s %s (array.len (local.get $%s)))" % (I, x)
    geu = lambda x: "(i32.ge_u %s (array.len (local.get $%s)))" % (I, x)
    kot = lambda x: "(i32.or (i32.lt_s %s (i32.const 0)) %s)" % (I, ge(x))
    get = lambda x: "(array.get $i32 (local.get $%s) %s)" % (x, I)
    dot = ["(local.set $s (i32.add %s (i32.mul %s %s)))" % (S, get("a"), get("b"))]
    axpy = ["(array.set $i32 (local.get $b) %s (i32.add %s (i32.mul %s (i32.const 3))))" % (I, get("b"), get("a"))]
    copy = ["(array.set $i32 (local.get $b) %s %s)" % (I, get("a"))]
    rs = [(0, 70, 70, 70), (0, 70, 70, 69), (0, 70, 69, 70), (0, 70, 0, 70), (0, 70, 70, 0), (0, 70, 33, 32), (0, 0, -1, -1), (-1, 9, 40, 40),
          (0, 70, 70, -1), (0, 70, -1, 70), (0, 70, 0, -1), (0, 70, 16, -1), (3, 66, 70, 70), (0, 5, 5, 4), (0, 70, 70, -2), (0, 71, 70, -2)]
    for nm, body in (("dot", dot), ("axpy", axpy), ("copy", copy)):
        F.arrays("arr_%s_s" % nm, [kot("a"), kot("b")], rs, body)
        F.arrays("arr_%s_u" % nm, [geu("a"), geu("b")], rs, body)
    F.arrays("arr_there", [kot("a"), kot("b")], [r for r in rs if min(r[2:]) >= 0 or r[3] == -2], axpy, nn="ab")
    F.arrays("arr_one_there", [geu("b"), geu("a")], [r for r in rs if r[2] >= 0], axpy, nn="a")
    # a length nothing tests, whose array has to be there, and one that is
    # looked at only when the first test has let the round pass
    F.arrays("arr_len", [geu("a"), "!(drop (array.len (local.get $b)))"], rs, ["(local.set $s (i32.add %s %s))" % (S, get("a"))])
    F.arrays("arr_ends", [geu("a"), geu("b")], rs, ["(local.set $s (i32.add %s %s))" % (S, get("a"))], out="done")
    F.arrays("arr_below", ["(i32.ge_s (i32.add %s (i32.const 2)) (array.len (local.get $a)))" % I, geu("b")], rs,
             ["(array.set $i32 (local.get $b) %s (array.get $i32 (local.get $a) (i32.add %s (i32.const 2))))" % (I, I)])
    F.arrays("arr_arm", [geu("a")], [(0, 70, 70, 70), (0, 70, 70, 69), (0, 60, 70, -1), (0, 70, 60, 70)],
             ["(if (i32.lt_u %s (i32.const 9)) (then (array.set $i32 (local.get $b) %s (i32.const 1))))" % (get("a"), I)])
    return F


# Functions of a shape of their own.
OWN = """  ;; a way out that goes on with the next row, one that ends it all, and the
  ;; sum they share read behind both
  (func (export "rows") (param $n i32) (param $y i32) (param $z i32) (result i64) (local $r i32) (local $i i32) (local $s i32) (local $h i64)
    (call $reset)
    (block $all
      (loop $rows
        (local.set $i (i32.const 0))
        (block $row
          (loop $l
            (br_if $row (i32.ge_s (local.get $i) (i32.sub (local.get $y) (local.get $r))))
            (br_if $all (i32.ge_s (i32.add (local.get $i) (local.get $r)) (local.get $z)))
            (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
            (i32.store offset=4096 (i32.shl (local.get $i) (i32.const 2)) (local.get $s))
            (br_if $l (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
          (local.set $h (call $mix (local.get $h) (i64.const 77))))
        (local.set $h (call $mix (local.get $h) (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
        (br_if $rows (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (i32.const 12)))))
    (call $written (call $mix (local.get $h) (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))))
  ;; the same with no store of a running sum: each row's own
  (func (export "sums") (param $n i32) (param $y i32) (param $z i32) (result i64) (local $r i32) (local $i i32) (local $s i32) (local $h i64)
    (call $reset)
    (block $all
      (loop $rows
        (local.set $i (i32.const 0))
        (block $row
          (loop $l
            (br_if $row (i32.ge_s (local.get $i) (i32.sub (local.get $y) (local.get $r))))
            (br_if $all (i32.ge_s (i32.add (local.get $i) (local.get $r)) (local.get $z)))
            (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
            (br_if $l (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
          (local.set $h (call $mix (local.get $h) (i64.const 77))))
        (local.set $h (call $mix (local.get $h) (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
        (br_if $rows (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (i32.const 12)))))
    (call $mix (local.get $h) (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
  ;; past the end the sum, past the test nothing of the loop's; and the other
  ;; way about, a value no round hands on
  (func (export "asym") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32) (local $x i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  (func (export "asym_side") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32) (local $x i32)
    (call $reset)
    (block $side
      (loop $l
        (local.set $x (i32.mul (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 3)))
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $x) (i64.extend_i32_u (local.get $i))))
  ;; a test against a number there and then: too soon for one vector, for two
  ;; vectors of copies, and for none of it
  (func (export "soon") (param $n i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.eq (local.get $i) (i32.const 3)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  (func (export "soon_le") (param $n i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.gt_u (local.get $i) (i32.const 2)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  (func (export "few") (param $n i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (i32.const 7)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  (func (export "late") (param $n i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.eq (local.get $i) (i32.const 64)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  ;; from a number the first round is known to pass with, or not to: from 0 up
  ;; to what has no sign, the count alone says it
  (func (export "from0") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (local.set $i (i32.const 0))
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $s) (i64.extend_i32_s (local.get $i))))
  (func (export "from3") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (local.set $i (i32.const 3))
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $s) (i64.extend_i32_s (local.get $i))))
  (func (export "from0_s") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (local.set $i (i32.const 0))
    (block $side
      (loop $l
        (br_if $side (i32.ge_s (local.get $i) (local.get $y)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $s) (i64.extend_i32_s (local.get $i))))
  (func (export "from0_stay") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (local.set $i (i32.const 0))
    (block $side
      (loop $l
        (br_if $side (i32.lt_s (local.get $i) (i32.const 0)))
        (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $s) (i64.extend_i32_s (local.get $i))))
  ;; and down, against a length, which is no less than 0, behind another test
  (func $down_len (param $a (ref null $i32)) (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (block $side
      (loop $l
        (br_if $side (i32.lt_s (local.get $i) (local.get $y)))
        (br_if $side (i32.ge_s (local.get $i) (array.len (local.get $a))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.add (i32.const 1800) (i32.shl (local.get $i) (i32.const 2))))))
        (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (call $two (local.get $s) (i64.const 77)))
  (func (export "down_len") (param $n i32) (param $la i32) (param $y i32) (result i64)
    (call $reset)
    (call $down_len (call $ints (local.get $la) (i32.const 1)) (i32.sub (i32.const 0) (local.get $n)) (local.get $y)))
  ;; three arrays, the later ones looked at where the first lets a round pass
  (func $three (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $n i32) (result i64) (local $i i32) (local $s i32)
    (block $done (loop $l
      (br_if $done (i32.ge_s (local.get $i) (local.get $n)))
      (br_if $done (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $done (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (br_if $done (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (local.set $s (i32.add (local.get $s) (i32.add (array.get $i32 (local.get $a) (local.get $i))
        (i32.mul (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $c) (local.get $i))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))
  (func (export "three") (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (result i64)
    (call $three (call $ints (local.get $la) (i32.const 1)) (call $ints (local.get $lb) (i32.const 2)) (call $ints (local.get $lc) (i32.const 3)) (local.get $n)))
  ;; one of two arrays each round, by the counter: neither is the loop's own
  (func $turns (param $a (ref null $i32)) (param $b (ref null $i32)) (param $n i32) (result i64) (local $i i32) (local $s i32) (local $x (ref null $i32))
    (block $done (loop $l
      (br_if $done (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $x (select (result (ref null $i32)) (local.get $a) (local.get $b) (i32.and (local.get $i) (i32.const 1))))
      (br_if $done (i32.ge_u (local.get $i) (array.len (local.get $x))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $x) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))
  (func (export "turns") (param $n i32) (param $la i32) (param $lb i32) (result i64)
    (call $turns (call $ints (local.get $la) (i32.const 1)) (call $ints (local.get $lb) (i32.const 2)) (local.get $n)))
  ;; a value both ways hand on, read where they meet past the end; and one
  ;; read three blocks past it
  (func (export "meet") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $end
      (loop $l
        (local.set $s (i32.xor (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $end (i32.ge_u (local.get $i) (local.get $y)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (i32.store offset=12288 (i32.const 0) (i32.const 5)))
    (call $two (i32.add (local.get $s) (i32.load offset=12288 (i32.const 0))) (i64.const 3)))
  (func (export "far") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.xor (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (if (i32.and (local.get $n) (i32.const 1)) (then (i32.store offset=12288 (i32.const 0) (i32.const 5))))
      (if (i32.and (local.get $n) (i32.const 2)) (then (i32.store offset=12292 (i32.const 0) (i32.const 6))))
      (if (i32.and (local.get $n) (i32.const 4)) (then (i32.store offset=12296 (i32.const 0) (i32.const 7))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  ;; both ways lead to one block, with a number for each
  (func (export "which") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32) (local $w i32)
    (call $reset)
    (block $end
      (local.set $w (i32.const 1))
      (loop $l
        (br_if $end (i32.ge_u (local.get $i) (local.get $y)))
        (local.set $s (i32.xor (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $w (i32.const 2)))
    (call $two (i32.mul (local.get $s) (local.get $w)) (i64.extend_i32_u (local.get $w))))
  ;; a call that may throw ahead of the loop, and one behind both ways out of
  ;; it, to a handler that reads what the loop's values have come to
  (func $may (param $x i32) (param $k i32)
    (if (i32.eq (local.get $x) (local.get $k)) (then (throw $out (i64.extend_i32_u (i32.add (local.get $x) (i32.const 1000)))))))
  (func (export "caught") (param $n i32) (param $y i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (call $mix
      (block $h (result i64)
        (try_table (catch $out $h)
          (call $may (local.get $n) (local.get $k))
          (block $side
            (loop $l
              (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
              (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
              (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
            (local.set $s (i32.mul (local.get $s) (i32.const 3))))
          (call $may (i32.add (local.get $i) (i32.const 7)) (local.get $k)))
        (i64.const 8))
      (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
  ;; and to one that only the call behind the loop's end leads to, which reads
  ;; them as that call could
  (func (export "caught_end") (param $n i32) (param $y i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (return (call $mix
        (block $h (result i64)
          (try_table (catch $out $h)
            (loop $l
              (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
              (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
              (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
            (call $may (local.get $n) (local.get $k)))
          (return (i64.const 4)))
        (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))))
    (i64.const 12345))
  ;; the blocks past the loop are led to from ahead of it as well, where the
  ;; same names are other numbers: both that meet, and the end's alone
  (func (export "led") (param $n i32) (param $y i32) (param $w i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $end
      (block $side
        (local.set $s (i32.const 17))
        (br_if $side (i32.eq (local.get $w) (i32.const 1)))
        (local.set $i (i32.const 2))
        (br_if $end (i32.eq (local.get $w) (i32.const 2)))
        (loop $l
          (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
          (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
        (br $end))
      (local.set $s (i32.xor (local.get $s) (i32.const 21845))))
    (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))
  (func (export "led_end") (param $n i32) (param $y i32) (param $w i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (block $done
        (local.set $s (i32.const 17))
        (br_if $done (i32.eq (local.get $w) (i32.const 1)))
        (loop $l
          (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
          (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
      (return (call $two (local.get $s) (i64.extend_i32_u (local.get $i)))))
    (i64.const 12345))
  ;; one loop after another, the second on from where the first came to by
  ;; either way
  (func (export "chain") (param $n i32) (param $y i32) (param $z i32) (result i64) (local $i i32) (local $s i32)
    (call $reset)
    (block $side
      (block $first
        (loop $l
          (br_if $first (i32.ge_u (local.get $i) (local.get $y)))
          (local.set $s (i32.add (local.get $s) (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
      (loop $k
        (br_if $side (i32.ge_s (local.get $i) (local.get $z)))
        (i32.store offset=4096 (i32.shl (local.get $i) (i32.const 2)) (local.get $s))
        (br_if $k (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 100))))
      (return (call $written (call $two (local.get $s) (i64.extend_i32_u (local.get $i))))))
    (call $written (call $two (local.get $s) (i64.extend_i32_s (local.get $i)))))
"""
# What a loop with a test makes of the elements: (name, locals, a round, what it
# comes to).
P32 = "(i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))"
P8 = "(i32.load8_%s offset=1024 (local.get $i))"
P16 = "(i32.load16_s offset=%d (i32.shl (local.get $i) (i32.const 1)))"


def best(rel):
    return "(local.set $s (select (local.tee $x %s) (local.get $s) (i32.%s (local.get $x) (local.get $s))))" % (P32, rel)


MADE = [("made_" + op, "", "(local.set $s (i32.%s (local.get $s) %s))" % (op, P32), None) for op in ("and", "or", "xor")]
MADE += [("made_" + rel, "", best(rel), None) for rel in ("lt_s", "gt_s", "lt_u", "gt_u")]
MADE += [
    ("made_wide_s", "(local $w i64)", "(local.set $w (i64.add (local.get $w) (i64.extend_i32_s %s)))" % P32, "(local.get $w)"),
    ("made_wide_u", "(local $w i64)", "(local.set $w (i64.add (local.get $w) (i64.extend_i32_u %s)))" % P32, "(local.get $w)"),
    ("made_bytes", "", "(local.set $s (i32.add (local.get $s) %s))" % (P8 % "u"), None),
    ("made_bytes_s", "", "(local.set $s (i32.add (local.get $s) %s))" % (P8 % "s"), None),
    ("made_dot", "", "(local.set $s (i32.add (local.get $s) (i32.mul %s %s)))" % (P16 % 1024, P16 % 1324), None),
    # the least and where it stands
    ("made_place", "(local $w i32) (local $c i32)",
     "(local.set $c (i32.lt_s (local.tee $x %s) (local.get $s)))\n"
     "        (local.set $s (select (local.get $x) (local.get $s) (local.get $c)))\n"
     "        (local.set $w (select (local.get $i) (local.get $w) (local.get $c)))" % P32, "(i64.extend_i32_u (local.get $w))"),
    # a sum of floats that are whole numbers: the same in any order
    ("made_f32", "(local $w f32)", "(local.set $w (f32.add (local.get $w) (f32.load offset=1024 (i32.shl (local.get $i) (i32.const 2)))))",
     "(i64.extend_i32_u (i32.reinterpret_f32 (local.get $w)))"),
]
OWN += """  (func $floats (local $i i32)
    (call $reset)
    (loop $l
      (f32.store offset=1024 (i32.shl (local.get $i) (i32.const 2)) (f32.convert_i32_s (i32.sub (i32.mul (local.get $i) (i32.const 37)) (i32.const 999))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 100)))))
"""
OWN += "".join("""  (func (export "%s") (param $n i32) (param $y i32) (result i64) (local $i i32) (local $s i32) (local $x i32) %s
    (call $%s)
    (block $side
      (loop $l
        (br_if $side (i32.ge_u (local.get $i) (local.get $y)))
        %s
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (return (call $mix (call $two (local.get $s) (i64.extend_i32_u (local.get $i))) %s)))
    (call $mix (call $two (local.get $s) (i64.extend_i32_s (local.get $i))) %s))
""" % (nm, more, "floats" if nm == "made_f32" else "reset", work, end or "(i64.const 1)", end or "(i64.const 2)") for nm, more, work, end in MADE)
# a loop that goes on by each relation, by steps of one and of two, to the end
# of its numbers and past it, where it goes on from the other one: only the test
# of a second counter ends it.  From every place there is before a full vector,
# as behind the last one nothing asks the relation again
ENDS = []
for rel, top, steps in (("lt_s", 2 ** 31 - 1, (1, 2)), ("le_s", 2 ** 31 - 1, (1, 2)), ("lt_u", 2 ** 32 - 1, (1, 2)), ("le_u", 2 ** 32 - 1, (1, 2)),
                        ("gt_s", 2 ** 31, (-1, -2)), ("ge_s", 2 ** 31, (-1, -2)), ("gt_u", 0, (-1, -2)), ("ge_u", 0, (-1, -2))):
    for by in steps:
        nm = "ends_%s%d" % (rel, abs(by))
        ENDS.append((nm, top, by))
        OWN += """  (func (export "%s") (param $i i32) (param $n i32) (param $y i32) (result i64) (local $c i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $c) (local.get $y)))
      (local.set $s (i32.add (local.get $s) (i32.and (local.get $i) (i32.const 7))))
      (local.set $c (i32.add (local.get $c) (i32.const 1)))
      (br_if $l (i32.%s (local.tee $i (i32.add (local.get $i) (i32.const %d))) (local.get $n)))))
    (call $two (i32.add (local.get $s) (i32.mul (local.get $c) (i32.const 1000))) (i64.extend_i32_u (local.get $i))))
""" % (nm, rel, by)


def signed(v):
    return (v + 2 ** 31) % 2 ** 32 - 2 ** 31


OWN_RUNS = ([("rows", 70, y, z) for y, z in ((90, 90), (70, 90), (90, 60), (40, 45), (0, 9))]
            + [("sums", 70, y, z) for y, z in ((90, 90), (70, 90), (81, 90), (90, 60), (90, 81), (40, 45), (0, 9), (77, 77))]
            + [(nm, n, y) for nm in ("asym", "asym_side", "which") for n, y in ((70, 90), (70, 70), (70, 69), (64, 64), (70, 33), (70, 0), (1, 1))]
            + [(nm, n) for nm in ("soon", "soon_le", "few", "late") for n in (1, 2, 3, 4, 7, 8, 63, 64, 65, 70)]
            + [(nm, n, y) for nm in ("from0", "from3", "from0_s") for n in (70, 64) for y in (0, 1, 2, 3, 4, 9, 40, 64, 70, 90)]
            + [("from0_stay", n, 0) for n in (1, 16, 70)] + [("down_len", n, la, y) for n in (1, 40, 70) for la in (0, 1, 9) for y in (-90, -33)]
            + [("three", 70, *l) for l in ((70, 70, 70), (0, -1, 70), (70, 0, -1), (0, 70, -1), (33, 32, 31), (33, 64, 90), (-1, 70, 70), (70, -1, 70), (70, 70, -1))]
            + [("turns", 70, *l) for l in ((70, 70), (40, 70), (70, 33), (0, 5), (5, 0))]
            + [(nm, n, y) for nm in ("meet", "far") for n, y in ((70, 90), (71, 71), (66, 65), (64, 64), (67, 33), (70, 0), (1, 1))]
            + [("caught", n, y, k) for n, y in ((70, 90), (70, 41), (70, 0)) for k in (n, min(n, y) + 7, -1)]
            + [("caught_end", n, y, k) for n, y in ((70, 90), (64, 90), (64, 64), (70, 41)) for k in (n, -1)]
            + [(nm, n, y, w) for nm, ws in (("led", (0, 1, 2)), ("led_end", (0, 1))) for n, y in ((70, 90), (70, 39), (70, 0)) for w in ws]
            + [("chain", n, y, z) for n, y in ((40, 90), (32, 9), (50, 50)) for z in (200, 71, 0)]
            + [(nm, n, y) for nm, *_ in MADE for n, y in ((70, 90), (64, 64), (70, 37), (70, 0))]
            + [(nm, signed(top - by * 45 - d * (by // abs(by))), signed(top - short * (by // abs(by))), 100)
               for nm, top, by in ENDS for d in range(4 * abs(by)) for short in (0, 1, 2)])

HEAD = """;; Vectorised loops that tests in the body leave (opt.c vectorize_one:
;; v_exit_tests, v_test_rounds, v_past): as many rounds of vectors as every
;; test lets pass, and the scalar loop from there, its tests in it.  Most
;; functions run n rounds from i for each y from one number to another, with a
;; third one z,
;;
;;   s += a[i];  b[i] = a[i] ^ 5;  c[i] = 9
;;
;; and hash what the loop returned or threw, and what it wrote.  From
;; test/gen_vec_exits.py; wateval.py, an interpreter, works out the answers.
;;
;;   rel_*       each relation the loop goes on by, up and down (dn), y first
;;               (m), of counters that wrap or change their sign
;;   form_*      other sums of the counter on the test's side; form_bits and
;;               form_three are none the guard counts
;;   pair_*      two tests, by an and, an or, in two branches, and twice the same
;;   place*      ahead of the sum, between it and the stores, and behind them
;;   way_*       to a throw, a block that reads the loop's values, the block
;;               past the end, a return, a trap
;;   end_*       under each kind of end of the loop itself
;;   by*         steps of two, three, four and eight, of a counter of bytes or
;;               (of4) one that leaves out elements
;;   wide_* beside
;;               i64 counters, and tests of a counter beside the loop's own
;;   w*          elements of one, two and eight bytes
;;   no_*        tests of no counter
;;   arr_*       arrays, against their lengths, where there may be no array
;;   rows sums asym* which
;;               a test that leads to the next row, or out of the rows too
;;   walk*       tests that hold until the sum they are of wraps
;;   soon* few late from* down_len
;;               numbers the compiler knows, on either side of the test
;;   three turns meet far
;;               arrays that may be null behind others, one of two arrays each
;;               round, and values read far past the loop
;;   caught*     calls that throw beside the loop, to a handler that reads its values
;;   led*        the blocks past the loop, led to from ahead of it as well
;;   chain       a loop that goes on from where another came to
;;   ends_*      to the ends of the numbers a counter has, and past them
;;   made_*      what is made of the elements: sums, wider ones and of floats
;;               (-O3), a dot product, the least, and where it stands
;;
;; stats -O2 a64: vectorised=%s
;; stats -O3 -fno-fma a64: vectorised=%s
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-bce -fno-unroll
;; flags: -O3 -fno-fma
;;
"""


def main(path):
    F = functions()
    text = "(module\n" + PRE + "\n".join(F.text) + "\n" + OWN + ")\n"
    m = wateval.Module(text)
    lines = [";; run: %s => %s" % (" ".join(map(str, r)), m.answer(*r)) for r in F.runs + OWN_RUNS]
    with open(path, "w") as fh:
        fh.write(HEAD % tuple((sys.argv[2:] + ["0", "0"])[:2]) + "\n".join(lines) + "\n" + text)


if __name__ == "__main__":
    main(sys.argv[1])
