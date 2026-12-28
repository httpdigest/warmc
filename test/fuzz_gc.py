"""Random programs over GC objects, each optimisation level against -O0.

test/fuzz.py makes no references, and wasm-smith's GC modules (test/smith.py)
rarely keep an object alive for long, let alone test it, cast it and read it
again round a loop, which is what the passes over references work on: null
checks and casts a dominating test answered, reads and conversions moved out
of loops, objects that become values, box functions.  The programs here are
made of that:

  * a family of struct types -- $A, $B under it, $C under $B, $D and $E
    under $A, $E with $A's very layout -- with fields of every storage kind,
    mutable and not, null and not, and arrays of i32, i8, of references that
    may be null and of ones that may not;
  * locals of each type, some with no null, assigned from allocations, reads,
    globals, selects, calls and casts, and merged by ifs and loops;
  * tests and what they guard: ref.is_null, ref.test, ref.eq, br_on_null and
    br_on_non_null, br_on_cast and br_on_cast_fail, ref.as_non_null, also of
    both that a select picks from, and now and then the access with no guard,
    or the cast that fails;
  * externrefs, converted from the others and back;
  * loops nested up to three deep with constant trips, over an array's length
    and down a list, with exits in the middle; early returns;
  * try_table: several throws and calls of functions that throw in one, with
    the locals set in between; an object thrown; handlers that read what no
    other way does; exceptions caught by reference and thrown on;
  * helper functions that inline, one that recurses, and one called by
    reference;
  * box functions (--family boxes, or a share of the seeds): functions of a
    number that return an object of it, new or kept, alike in most ways to
    the ones src/boxfn.c knows and wrong in one.

Every export is called with six pairs of arguments, one process a call, at
-O0 and at the levels, and what it answers -- a number or which trap -- must
be the same.  One of the levels is compiled with WARMC_CHECK_TYPES=1, whose
program tests what the optimiser took for granted -- that a value is of its
type, that an access left without its check needs none -- so a wrong
assumption fails though no answer changes; and one program runs again with a
collection at every allocation, dead objects poisoned and in most of the
programs every other one moved, where a reference the code did not tell the
collector about is a wrong answer.  The compiler checks its own work
throughout (fuzzrun.py's VERIFY), half of the modules compile for the other
processor, too, and a third go through the JIT's runner where `make jit` has
made it.  With --wasmtime each -O0 answer is held against
wasmtime's.

A failure prints its seed and leaves the module in --out; the same seed makes
the same module.  This is a soak tool like test/fuzz.py, not part of `make
check`: some twenty modules a second.

Usage: fuzz_gc.py [--seed N] [--count N] [--jobs N] [--family all|objects|boxes]
                  [--build DIR] [--out DIR] [--wasmtime]
"""
import random
import re
import sys

import fuzzrun
from fuzzrun import Wrong, some_off

CALLS = [(e, a) for e in ("e0", "e1") for a in ((0, 0), (1, 5), (5, 5), (-128, 127), (128, -129), (1000, 2))]

# passes a level may be run without, one to three at a time: the ones that
# work on references, and the ones that make the shapes those see
OFF = ("fold dce cse licm branch thread nodesplit key-split mem bce strength inline "
       "rotate escape partial-escape merge reach prune devirt reinline unroll ifconv "
       "gcpure closed-world sealed once tails cmp-sink test-chain way-split arr-bias "
       "barelide boxes").split()


class Objects:
    """One module of the family `objects`."""

    TYPES = """  (rec
    (type $A (sub (struct (field $n (mut i32)) (field $k i32) (field $next (mut (ref null $A))))))
    (type $B (sub $A (struct (field $n (mut i32)) (field $k i32) (field $next (mut (ref null $A)))
                             (field $l (mut i64)) (field $arr (ref $I)))))
    (type $C (sub final $B (struct (field $n (mut i32)) (field $k i32) (field $next (mut (ref null $A)))
                                   (field $l (mut i64)) (field $arr (ref $I))
                                   (field $s (mut i8)) (field $o (mut (ref null any))))))
    (type $D (sub final $A (struct (field $n (mut i32)) (field $k i32) (field $next (mut (ref null $A)))
                                   (field $h i16) (field $bs (ref null $S)) (field $peer (mut (ref $A))))))
    (type $E (sub final $A (struct (field $n (mut i32)) (field $k i32) (field $next (mut (ref null $A))))))
    (type $I (array (mut i32)))
    (type $S (array (mut i8)))
    (type $R (array (mut (ref null $A))))
    (type $Q (array (ref $A))))
  (type $fn (func (param (ref null $A) i32) (result i32)))
  (tag $exn (param i32))
  (tag $exr (param (ref null $A) i32))
  (global $g0 (mut (ref null $A)) (ref.null $A))
  (global $g1 (mut (ref null any)) (ref.null any))
  (global $gr (mut (ref null $R)) (ref.null $R))
  (global $gx (mut externref) (ref.null extern))
  (global $gn (mut i32) (i32.const 7))
  (global $gb (ref $B) (struct.new $B (i32.const 3) (i32.const 4) (ref.null $A) (i64.const 5)
                                      (array.new_fixed $I 4 (i32.const 9) (i32.const 8) (i32.const 7) (i32.const 6))))
"""
    STRUCTS = "ABCDE"
    # what can be cast to, from a reference of each type
    UNDER = {"any": "ABCDEISRQ", "A": "BCDE", "B": "C"}
    SUPER = {"C": "CBA", "B": "BA", "D": "DA", "E": "EA", "A": "A",
             "I": "I", "S": "S", "R": "R", "Q": "Q"}

    def __init__(self, r):
        self.r = r
        # a feature left out of a module leaves room for the others
        self.w = {k: r.choice((0, 1, 1, 2, 4)) for k in
                  "cast bron isnull eq list arr call global throw early exit merge i31 nn ext".split()}
        self.bare = r.choice((0, 0, 0.01, 0.04, 0.15))   # an access with no guard
        self.helpers = []
        self.throwers = []

    # -- small choices
    def p(self, q):
        return self.r.random() < q

    def pick(self, *opts):
        """one of (weight, thunk)"""
        opts = [o for o in opts if o[0] > 0]
        return self.r.choices([o[1] for o in opts], [o[0] for o in opts])[0]()

    def const(self):
        return "(i32.const %d)" % self.r.choice((0, 1, 2, 3, 4, 5, 7, 31, 100, 255, -1, -2, -128, 1 << 30))

    # -- locals: (name, type, nullable); type a letter above, "any", or i32
    def refs(self, sc, t):
        """the locals a (ref null t) can be read from"""
        return [v for v in sc["refs"] if t == "any" or (v[1] != "any" and t in self.SUPER[v[1]])]

    def wide(self, sc, t):
        """(text, type, whether it may be null) of a reference to cast to a t"""
        vs = [v for v in sc["refs"] if v[1] in self.UNDER and t in self.UNDER[v[1]]]
        if sc["ext"] and (not vs or self.r.random() < .1 * self.w["ext"]):
            return "(any.convert_extern (local.get %s))" % self.r.choice(sc["ext"]), "any", True
        if not vs:
            return None
        v = self.r.choice(vs)
        return "(local.get %s)" % v[0], v[1], v[2]

    def heap(self, t):
        return "any" if t == "any" else "$" + t

    def rt(self, t, nul=True):
        return "(ref %s%s)" % ("null " if nul else "", self.heap(t))

    # -- numbers
    def num(self, sc, d):
        r = self.r
        leaf = [(3, self.const), (6, lambda: "(local.get %s)" % r.choice(sc["ints"]))]
        if sc["counters"]:
            leaf.append((4, lambda: "(local.get %s)" % r.choice(sc["counters"])))
        if d <= 0:
            return self.pick(*leaf)
        n = lambda: self.num(sc, d - 1)
        return self.pick(
            *leaf,
            (4, lambda: "(i32.%s %s %s)" % (r.choice("add sub mul and or xor shl shr_u".split()), n(), n())),
            (2, lambda: "(i32.%s %s %s)" % (r.choice("eq ne lt_s lt_u ge_s gt_u".split()), n(), n())),
            (1, lambda: "(i32.eqz %s)" % n()),
            (10, lambda: self.read(sc, d - 1)),
            (2, lambda: "(select %s %s %s)" % (n(), n(), self.cond(sc, d - 1))),
            (2, lambda: "(if (result i32) %s (then %s) (else %s))" % (self.cond(sc, d - 1), n(), n())),
            (2 * self.w["bron"], lambda: self.bron(sc, d - 1)),
            (self.w["global"], lambda: "(global.get $gn)"),
            (self.w["call"], lambda: self.call(sc, d - 1, "i32")),
            (self.w["i31"], lambda: "(i31.get_s (ref.i31 %s))" % n()),
            (1, lambda: self.cond(sc, d - 1)))

    def cond(self, sc, d):
        r = self.r
        def ref_any():
            if sc["ext"] and self.p(.05 * self.w["ext"]):
                return "(local.get %s)" % r.choice(sc["ext"])
            return "(local.get %s)" % r.choice(sc["refs"])[0]
        def test():
            v = r.choice(sc["refs"])
            ts = self.UNDER.get(v[1], "") or v[1]
            return "(ref.test %s (local.get %s))" % (self.rt(r.choice(ts), self.p(.2)), v[0])
        def eq():
            vs = [v for v in sc["refs"] if v[1] != "any"]
            a = "(local.get %s)" % r.choice(vs)[0]
            b = r.choice(("(local.get %s)" % r.choice(vs)[0], "(global.get $g0)", "(ref.null none)"))
            return "(ref.eq %s %s)" % (a, b)
        return self.pick(
            (3, lambda: "(i32.%s %s %s)" % (r.choice("lt_s gt_u eq ne".split()), self.num(sc, d - 1), self.num(sc, 0))),
            (2, lambda: "(i32.and %s (i32.const %d))" % (self.num(sc, d - 1), r.choice((1, 2, 3)))),
            (3 * self.w["isnull"], lambda: "(ref.is_null %s)" % ref_any()),
            (2 * self.w["isnull"], lambda: "(i32.eqz (ref.is_null %s))" % ref_any()),
            (3 * self.w["cast"], test),
            (self.w["eq"], eq))

    # -- a read of an object held in a local, guarded or not
    def access(self, sc, t):
        """(reference text, whether it cannot be null) for an access of a t"""
        r = self.r
        v = [x for x in self.refs(sc, t)]
        if not v or self.p(.08):
            e = self.ref(sc, t, 1)
            return e, False
        v = r.choice(v)
        return "(local.get %s)" % v[0], not v[2]

    def field(self, sc, d, t, o):
        """a number read from the (ref null t) o"""
        r = self.r
        if t in "ABCDE":
            fs = ["(struct.get $%s $n %%s)" % t, "(struct.get $%s $k %%s)" % t]
            if t in "BC":
                fs += ["(i32.wrap_i64 (struct.get $%s $l %%s))" % t,
                       "(array.len (struct.get $%s $arr %%s))" % t,
                       "(array.get $I (struct.get $%s $arr %%s) %s)" % (t, self.index(sc, d))]
            if t == "C":
                fs += ["(struct.get_%s $C $s %%s)" % r.choice("su")]
            if t == "D":
                fs += ["(struct.get_%s $D $h %%s)" % r.choice("su"), "(struct.get $A $n (struct.get $D $peer %s))"]
        elif t == "I":
            fs = ["(array.get $I %%s %s)" % self.index(sc, d), "(array.len %s)"]
        elif t == "S":
            fs = ["(array.get_%s $S %%s %s)" % (r.choice("su"), self.index(sc, d)), "(array.len %s)"]
        elif t == "R":
            fs = ["(array.len %s)", "(ref.is_null (array.get $R %%s %s))" % self.index(sc, d)]
        else:
            fs = ["(array.len %s)", "(struct.get $A $n (array.get $Q %%s %s))" % self.index(sc, d)]
        return r.choice(fs) % o

    def index(self, sc, d):
        r = self.r
        if sc["counters"] and self.p(.6):
            c = "(local.get %s)" % r.choice(sc["counters"])
            if self.p(.7):
                return c
            return "(i32.and (i32.add %s (i32.const %d)) (i32.const 3))" % (c, r.randint(1, 3))
        if self.p(.03):
            return self.num(sc, 0)
        return r.choice(("(i32.const %d)" % r.randint(0, 3),
                         "(i32.and %s (i32.const 3))" % self.num(sc, max(0, d - 1))))

    def read(self, sc, d):
        r = self.r
        t = r.choice("AAABBCDEIISRQ")
        o, safe = self.access(sc, t)
        if safe or self.p(self.bare) or not o.startswith("(local.get"):
            if not safe and not o.startswith("(local.get") and not self.p(self.bare):
                # a value with no name: into a local of the type, then guarded
                v = next((x for x in sc["refs"] if x[1] == t and x[2]), None)
                if not v:
                    return self.num(sc, 0)
                return ("(if (result i32) (ref.is_null (local.tee %s %s)) (then %s) (else %s))" %
                        (v[0], o, self.const(), self.field(sc, d, t, "(local.get %s)" % v[0])))
            if self.p(.2) and not safe:
                o = "(ref.as_non_null %s)" % o
            return self.field(sc, d, t, o)
        # through a cast of a wider local, or a null test
        wide = self.wide(sc, t)
        if wide and self.w["cast"] and self.p(.5):
            x = wide[0]
            c = "(ref.cast (ref $%s) %s)" % (t, x)
            if self.p(.1):
                c = "(ref.cast (ref null $%s) %s)" % (t, x)
            if self.p(self.bare):
                return self.field(sc, d, t, c)
            return ("(if (result i32) (ref.test (ref $%s) %s) (then %s) (else %s))" %
                    (t, x, self.field(sc, d, t, c), self.num(sc, max(0, d - 1))))
        if self.w["merge"] and self.p(.1 * self.w["merge"]):
            return self.either(sc, d, t)
        a, b = self.field(sc, d, t, o), self.num(sc, max(0, d - 1))
        if self.p(.5):
            return "(if (result i32) (ref.is_null %s) (then %s) (else %s))" % (o, b, a)
        return "(if (result i32) (i32.eqz (ref.is_null %s)) (then %s) (else %s))" % (o, a, b)

    def either(self, sc, d, t):
        """a read of the one of two that a select picks, both of them made
        non-null for it, where a test found neither null or in the arms of
        another choice; or the null of one that stands for the other"""
        r = self.r
        vs = [v for v in self.refs(sc, t) if v[2]]
        x, y = ("(local.get %s)" % r.choice(vs)[0] for _ in range(2))
        c = self.cond(sc, 1) if self.p(.5) else "(i32.and (local.get %s) (i32.const 1))" % r.choice(sc["ints"])
        some = lambda e: self.field(sc, d, t, e)
        kind = r.randrange(4)
        if kind == 0:
            pick = "(select (result (ref $%s)) (ref.as_non_null %s) (ref.as_non_null %s) %s)" % (t, x, y, c)
        elif kind == 1:
            pick = "(ref.as_non_null (select (result (ref null $%s)) %s %s %s))" % (t, x, y, c)
        elif kind == 2:
            pick = "(if (result (ref $%s)) %s (then (ref.as_non_null %s)) (else (ref.as_non_null %s)))" % (t, c, x, y)
        else:
            return "(if (result i32) (ref.is_null %s) (then %s) (else %s))" % (
                y, self.num(sc, 0), some("(ref.as_non_null (select (result (ref null $%s)) %s %s (ref.is_null %s)))" % (t, y, x, x)))
        if self.p(self.bare):
            return some(pick)
        return "(if (result i32) (i32.or (ref.is_null %s) (ref.is_null %s)) (then %s) (else %s))" % (
            x, y, self.num(sc, 0), some(pick))

    def bron(self, sc, d):
        """a branch on a cast or on null, whose taken way reads the object"""
        r = self.r
        self.nlab = getattr(self, "nlab", 0) + 1
        k = self.nlab
        other = self.num(sc, max(0, d - 1))
        t = r.choice("ABCDEISRQ")
        wide = self.wide(sc, t)
        kind = self.pick((2 * self.w["cast"], lambda: "cast"), (1 + self.w["cast"], lambda: "fail"),
                         (1, lambda: "null"), (1, lambda: "nonnull"), (.5 * self.w["ext"], lambda: "ext"))
        if kind == "ext" and sc["ext"]:
            # an externref that is no null is none as an anyref
            x = "(local.get %s)" % r.choice(sc["ext"])
            back = "(any.convert_extern (br_on_null $f%d %s))" % (k, x) if self.p(.5) else (
                "(any.convert_extern (block $h%d (result (ref extern)) (br_on_non_null $h%d %s) (br $f%d)))" % (k, k, x, k))
            return ("(block $o%d (result i32) (block $f%d (br $o%d (ref.test (ref $%s) %s))) %s)" %
                    (k, k, k, t, back, other))
        if kind in ("cast", "fail") and wide:
            x = wide[0]
            frm = self.rt(wide[1], wide[2])
            if kind == "cast":
                return ("(block $o%d (result i32) %s)" % (k, self.field(
                    sc, d, t, "(block $h%d (result (ref $%s)) (drop (br_on_cast $h%d %s (ref $%s) %s)) (br $o%d %s))" %
                    (k, t, k, frm, t, x, k, other))))
            return ("(block $o%d (result i32) (drop (block $f%d (result %s) (br $o%d %s))) %s)" %
                    (k, k, frm, k, self.field(sc, d, t, "(br_on_cast_fail $f%d %s (ref $%s) %s)" % (k, frm, t, x)), other))
        vs = [v for v in sc["refs"] if v[1] != "any"]
        v = r.choice(vs)
        t, x = v[1], "(local.get %s)" % v[0]
        if kind == "null":
            return ("(block $o%d (result i32) (block $f%d (br $o%d %s)) %s)" %
                    (k, k, k, self.field(sc, d, t, "(br_on_null $f%d %s)" % (k, x)), other))
        return ("(block $o%d (result i32) %s)" % (k, self.field(
            sc, d, t, "(block $h%d (result (ref $%s)) (br_on_non_null $h%d %s) (br $o%d %s))" % (k, t, k, x, k, other))))

    # -- references
    def new(self, sc, t, d):
        r = self.r
        n = lambda: self.num(sc, max(0, min(d, 1)))
        nxt = lambda: self.ref(sc, "A", d - 1) if d > 0 else "(ref.null $A)"
        head = lambda: "%s %s %s" % (n(), n(), nxt())
        if t == "any":
            t = r.choice("ABCDEISRQ")
        if t == "I":
            return self.pick((2, lambda: "(array.new_fixed $I 4 %s %s %s %s)" % (n(), n(), n(), n())),
                             (1, lambda: "(array.new $I %s (i32.const %d))" % (n(), r.randint(4, 8))),
                             (1, lambda: "(array.new_default $I (i32.const %d))" % r.randint(4, 8)),
                             (.3, lambda: "(array.new_default $I (i32.and %s (i32.const 7)))" % n()))
        if t == "S":
            return "(array.new $S %s (i32.const %d))" % (n(), r.randint(4, 9))
        if t == "R":
            if self.p(.5):
                return "(array.new_default $R (i32.const %d))" % r.randint(4, 6)
            return "(array.new_fixed $R 4 %s)" % " ".join(nxt() for _ in range(4))
        if t == "Q":
            return "(array.new_fixed $Q 4 %s)" % " ".join(self.solid(sc, "A", d - 1) for _ in range(4))
        if t in "AE":
            return "(struct.new $%s %s)" % (t, head())
        if t in "BC":
            tail = " (i64.extend_i32_s %s) %s" % (n(), self.solid(sc, "I", d - 1))
            if t == "C":
                tail += " %s %s" % (n(), self.ref(sc, "any", d - 1) if d > 0 else "(ref.null any)")
            return "(struct.new $%s %s%s)" % (t, head(), tail)
        return "(struct.new $D %s %s %s %s)" % (head(), n(), "(ref.null $S)" if self.p(.4) else self.solid(sc, "S", d - 1),
                                                self.solid(sc, "A", d - 1))

    def solid(self, sc, t, d):
        """a (ref t), never null"""
        vs = [v for v in self.refs(sc, t) if not v[2]]
        if vs and self.p(.5):
            return "(local.get %s)" % self.r.choice(vs)[0]
        if t in "AB" and self.p(.2):
            return "(global.get $gb)"
        sub = [s for s in self.SUPER if t in self.SUPER[s]]
        if d <= 0:
            # something small
            return {"A": "(struct.new $E (i32.const 1) (i32.const 2) (ref.null $A))",
                    "I": "(array.new $I (i32.const 5) (i32.const 4))",
                    "S": "(array.new $S (i32.const 200) (i32.const 4))"}.get(t) or self.new(sc, t, 0)
        return self.new(sc, self.r.choice(sub), d)

    def ref(self, sc, t, d):
        """a (ref null t)"""
        r = self.r
        opts = [(1, lambda: "(ref.null %s)" % self.heap(t))]
        vs = self.refs(sc, t)
        if vs:
            opts.append((6, lambda: "(local.get %s)" % r.choice(vs)[0]))
        if d <= 0:
            return self.pick(*opts)
        sub = "ABCDEIR" if t == "any" else [s for s in self.SUPER if t in self.SUPER[s]]
        opts.append((5, lambda: self.new(sc, r.choice(sub), d)))
        if t in ("A", "any"):
            objs = [v for v in self.refs(sc, "A")]
            if objs:
                def nxt():
                    v = r.choice(objs)
                    x = "(local.get %s)" % v[0]
                    g = "(struct.get $A $next %s)" % x
                    if not v[2] or self.p(self.bare):
                        return g
                    return "(if (result (ref null $A)) (ref.is_null %s) (then (ref.null $A)) (else %s))" % (x, g)
                opts.append((4, nxt))
            opts.append((self.w["global"], lambda: "(global.get $g0)"))
            arrs = [v for v in self.refs(sc, "R")]
            if arrs and self.w["arr"]:
                def elem():
                    v = r.choice(arrs)
                    x = "(local.get %s)" % v[0]
                    g = "(array.get $R %s %s)" % (x, self.index(sc, 0))
                    if not v[2] or self.p(self.bare):
                        return g
                    return "(if (result (ref null $A)) (ref.is_null %s) (then (ref.null $A)) (else %s))" % (x, g)
                opts.append((3, elem))
            opts.append((self.w["call"], lambda: self.call(sc, d - 1, "A")))
        if t == "any" and sc["ext"]:
            opts.append((self.w["ext"], lambda: "(any.convert_extern (local.get %s))" % r.choice(sc["ext"])))
            opts.append((self.w["ext"] / 2, lambda: "(any.convert_extern %s)" % self.ext(sc, d - 1)))
        if t == "any":
            opts.append((self.w["global"], lambda: "(global.get $g1)"))
            opts.append((self.w["i31"], lambda: "(ref.i31 %s)" % self.num(sc, 0)))
        # a cast, that a test passed first, as a rule
        wide = t != "any" and self.wide(sc, t)
        if wide and self.w["cast"]:
            def cast():
                x = wide[0]
                if self.p(self.bare):
                    return "(ref.cast (ref null $%s) %s)" % (t, x)
                return "(if (result (ref null $%s)) (ref.test (ref $%s) %s) (then (ref.cast (ref $%s) %s)) (else %s))" % (
                    t, t, x, t, x, self.ref(sc, t, 0))
            opts.append((3 * self.w["cast"], cast))
        if self.w["merge"]:
            opts.append((self.w["merge"], lambda: "(select (result (ref null %s)) %s %s %s)" % (
                self.heap(t), self.ref(sc, t, d - 1), self.ref(sc, t, d - 1), self.cond(sc, 1))))
            opts.append((self.w["merge"], lambda: "(if (result (ref null %s)) %s (then %s) (else %s))" % (
                self.heap(t), self.cond(sc, 1), self.ref(sc, t, d - 1), self.ref(sc, t, d - 1))))
        return self.pick(*opts)

    def ext(self, sc, d):
        """an externref"""
        return self.pick((3, lambda: "(local.get %s)" % self.r.choice(sc["ext"])), (.5, lambda: "(ref.null extern)"),
                         (self.w["global"], lambda: "(global.get $gx)"),
                         (6, lambda: "(extern.convert_any %s)" % self.ref(sc, "any", d)))

    def call(self, sc, d, res):
        hs = [h for h in self.helpers if h[1] == res]
        if not hs:
            return self.num(sc, 0) if res == "i32" else "(ref.null $A)"
        h = self.r.choice(hs)
        a = "%s %s" % (self.ref(sc, "A", max(0, d - 1)), self.num(sc, 0))
        if res == "i32" and self.p(.15):
            return "(call_ref $fn %s (ref.func %s))" % (a, h[0])
        return "(call %s %s)" % (h[0], a)

    # -- statements
    def stmts(self, sc, d, n):
        return " ".join(self.stmt(sc, d) for _ in range(n))

    def stmt(self, sc, d):
        r = self.r
        opts = [(5, lambda: "(local.set $h (i32.add (i32.mul (local.get $h) (i32.const 31)) %s))" % self.num(sc, 2)),
                (3, lambda: "(local.set %s %s)" % (r.choice(sc["own"]), self.num(sc, 2))),
                (7, lambda: self.set_ref(sc)),
                (self.w["ext"] if sc["ext"] else 0, lambda: "(local.set %s %s)" % (r.choice(sc["ext"]), self.ext(sc, 1))),
                (self.w["ext"] / 3 if sc["ext"] else 0, lambda: "(global.set $gx %s)" % self.ext(sc, 1)),
                (5, lambda: self.store(sc)),
                (self.w["global"], lambda: r.choice((
                    "(global.set $g0 %s)" % self.ref(sc, "A", 1), "(global.set $g1 %s)" % self.ref(sc, "any", 1),
                    "(global.set $gn %s)" % self.num(sc, 1), "(global.set $gr %s)" % self.ref(sc, "R", 1)))),
                (2 * self.w["isnull"], lambda: self.settle(sc)),
                (self.w["early"] / 4, lambda: "(if %s (then (return (local.get $h))))" % self.cond(sc, 1)),
                (self.w["early"] / 8, lambda: "(if %s (then (unreachable)))" % self.cond(sc, 1))]
        if sc.get("exit") and self.w["exit"]:
            opts.append((self.w["exit"], lambda: "(br_if %s %s)" % (r.choice(sc["exit"]), self.cond(sc, 1))))
        if d > 0:
            opts += [(5, lambda: "(if %s (then %s) (else %s))" % (self.cond(sc, 1), self.stmts(sc, d - 1, r.randint(1, 3)),
                                                                self.stmts(sc, d - 1, r.randint(0, 2)))),
                     (3, lambda: "(if %s (then %s))" % (self.cond(sc, 1), self.stmts(sc, d - 1, r.randint(1, 3))))]
            if len(sc["counters"]) < sc["loops"]:
                opts.append((7, lambda: self.loop(sc, d)))
            if self.w["throw"]:
                opts.append((self.w["throw"], lambda: self.catch(sc, d)))
        return self.pick(*opts)

    def set_ref(self, sc):
        v = self.r.choice([x for x in sc["refs"] if x[0] in sc["mine"]])
        return "(local.set %s %s)" % (v[0], self.ref(sc, v[1], 2) if v[2] else self.solid(sc, v[1], 2))

    def store(self, sc):
        """a write to an object, guarded as the reads are"""
        r = self.r
        t = r.choice("AABBCDIISR")
        vs = self.refs(sc, t)
        if not vs:
            return self.set_ref(sc)
        v = r.choice(vs)
        x = "(local.get %s)" % v[0]
        n = lambda: self.num(sc, 1)
        w = {"A": [lambda: "(struct.set $A $n %s %s)" % (x, n()), lambda: "(struct.set $A $next %s %s)" % (x, self.ref(sc, "A", 1))],
             "B": [lambda: "(struct.set $B $l %s (i64.extend_i32_s %s))" % (x, n())],
             "C": [lambda: "(struct.set $C $s %s %s)" % (x, n()), lambda: "(struct.set $C $o %s %s)" % (x, self.ref(sc, "any", 1))],
             "D": [lambda: "(struct.set $D $peer %s %s)" % (x, self.solid(sc, "A", 1))],
             "I": [lambda: "(array.set $I %s %s %s)" % (x, self.index(sc, 1), n())],
             "S": [lambda: "(array.set $S %s %s %s)" % (x, self.index(sc, 1), n())],
             "R": [lambda: "(array.set $R %s %s %s)" % (x, self.index(sc, 1), self.ref(sc, "A", 1))]}[t]
        s = r.choice(w)()
        if not v[2] or self.p(self.bare):
            return s
        return "(if (i32.eqz (ref.is_null %s)) (then %s))" % (x, s)

    def settle(self, sc):
        """x is no null past here: set, left, or trapped on if it was"""
        r = self.r
        vs = [v for v in sc["refs"] if v[2] and v[0] in sc["mine"] and v[1] != "any"]
        if not vs:
            return self.set_ref(sc)
        v = r.choice(vs)
        x = "(local.get %s)" % v[0]
        ways = ["(local.set %s %s)" % (v[0], self.solid(sc, v[1], 1))] * 4 + ["(return (local.get $h))"]
        if sc.get("exit"):
            ways.append("(br %s)" % r.choice(sc["exit"]))
        if self.p(.1):
            ways.append("(unreachable)")
        use = "(local.set $h (i32.xor (local.get $h) %s))" % self.field(sc, 1, v[1], x)
        return "(if (ref.is_null %s) (then %s)) %s" % (x, r.choice(ways), use)

    def loop(self, sc, d):
        r = self.r
        k = len(sc["counters"])
        c = "%s%d" % (sc["cname"], k)
        self.nlab = getattr(self, "nlab", 0) + 1
        out, top = "$x%d" % self.nlab, "$t%d" % self.nlab
        inner = dict(sc, counters=sc["counters"] + [c], exit=(sc.get("exit") or []) + [out])
        lists = [v for v in sc["refs"] if v[1] == "A" and v[2] and v[0] in sc["mine"]]
        arrs = self.refs(sc, "I") + self.refs(sc, "S") + self.refs(sc, "R")
        kind = self.pick((5, lambda: "count"), (3 * self.w["arr"], lambda: "len"), (2 * self.w["list"], lambda: "list"))
        if kind == "list" and lists:
            v = r.choice(lists)
            # down the list, a few steps at most
            x = "(local.get %s)" % v[0]
            inner["mine"] = [m for m in sc["mine"] if m != v[0]] or sc["mine"]
            return ("(local.set %s (i32.const 0)) (block %s (loop %s (br_if %s (ref.is_null %s)) (br_if %s (i32.ge_u (local.get %s) (i32.const 6))) "
                    "%s (local.set %s (struct.get $A $next %s)) (local.set %s (i32.add (local.get %s) (i32.const 1))) (br %s)))" % (
                        c, out, top, out, x, out, c, self.stmts(inner, d - 1, r.randint(1, 3)),
                        v[0], x if inner["mine"] != sc["mine"] else "(ref.as_non_null %s)" % x, c, c, top))
        if kind == "len" and arrs:
            v = r.choice(arrs)
            x = "(local.get %s)" % v[0]
            # (its length read once, or each time round)
            inner["mine"] = [m for m in sc["mine"] if m != v[0]] or sc["mine"]
            return ("(if (i32.eqz (ref.is_null %s)) (then (local.set %s (i32.const 0)) (block %s (loop %s "
                    "(br_if %s (i32.ge_u (local.get %s) (array.len %s))) %s (local.set %s (i32.add (local.get %s) (i32.const 1))) (br %s)))))" % (
                        x, c, out, top, out, c, x, self.stmts(inner, d - 1, r.randint(1, 3)), c, c, top))
        n = r.randint(1, 5)
        body = self.stmts(inner, d - 1, r.randint(1, 4))
        if self.p(.5):
            return ("(local.set %s (i32.const 0)) (block %s (loop %s %s (br_if %s (i32.lt_s (local.tee %s (i32.add (local.get %s) (i32.const 1))) "
                    "(i32.const %d)))))" % (c, out, top, body, top, c, c, n))
        return ("(local.set %s (i32.const 0)) (block %s (loop %s (br_if %s (i32.ge_s (local.get %s) (i32.const %d))) %s "
                "(local.set %s (i32.add (local.get %s) (i32.const 1))) (br %s)))" % (c, out, top, out, c, n, body, c, c, top))

    def throw(self, sc):
        r = self.r
        if self.p(.7):
            return "(throw $exn %s)" % self.num(sc, 1)
        return "(throw $exr %s %s)" % (self.ref(sc, "A", 1), self.num(sc, 0))

    def raising(self, sc):
        """something that may throw: a throw of the function's own, a call of
        one that throws, by name or not, or one of any helper"""
        r = self.r
        opts = [(2, lambda: "(if %s (then %s))" % (self.cond(sc, 1), self.throw(sc)))]
        if self.throwers:
            args = lambda: "%s %s" % (self.ref(sc, "A", 1), self.num(sc, 1))
            to = "$i0" if self.p(.3) else "$h"
            opts += [(2, lambda: "(local.set %s (call %s %s))" % (to, r.choice(self.throwers), args())),
                     (3, lambda: "(local.set %s (call_ref $fn %s (ref.func %s)))" % (to, args(), r.choice(self.throwers)))]
        return self.pick(*opts)

    def catch(self, sc, d):
        r = self.r
        self.nlab = getattr(self, "nlab", 0) + 1
        k = self.nlab
        inner = dict(sc, exit=None)
        body = []
        for _ in range(r.choice((1, 1, 2, 2, 3))):
            body += [self.stmts(inner, d - 1, r.randint(0, 2)), self.raising(inner)]
        body = " ".join(body + [self.stmts(inner, d - 1, r.randint(0, 1))])
        # what the handler reads and nothing else does: set again past it
        only = [v for v in sc["refs"] if v[2] and v[0] in sc["mine"] and self.p(.4)][:3]
        read = " ".join("(local.set $h (i32.add (i32.mul (local.get $h) (i32.const 3)) (call $dump (local.get %s))))" % v[0]
                        for v in only)
        again = " ".join("(local.set %s %s)" % (v[0], "(ref.null %s)" % self.heap(v[1]) if self.p(.7) else self.new(sc, v[1], 1))
                         for v in only)
        obj = [v for v in sc["refs"] if v[1] == "A" and v[2] and v[0] in sc["mine"]]
        took = lambda: "(local.set $h (i32.sub (local.get $h) (local.get $i1)))"
        kind = self.pick((3, lambda: "exn"), (3, lambda: "all"), (2 if obj else 0, lambda: "exr"), (2, lambda: "two"),
                         (2, lambda: "ref"), (1, lambda: "allref"))
        if kind == "exn":
            out = ("(block $e%d (local.set $h (i32.sub (local.get $h) (block $v%d (result i32) (try_table (catch $exn $v%d) "
                   "%s) (br $e%d)))) %s)" % (k, k, k, body, k, read))
        elif kind == "all":
            out = "(block $e%d (block $v%d (try_table (catch_all $v%d) %s) (br $e%d)) %s)" % (k, k, k, body, k, read)
        elif kind == "exr":
            out = ("(block $e%d (block $v%d (result (ref null $A) i32) (try_table (catch $exr $v%d) %s) (br $e%d)) "
                   "(local.set $i1) (local.set %s) %s %s)" % (k, k, k, body, k, r.choice(obj)[0], took(), read))
        elif kind == "two":
            out = ("(block $e%d (block $w%d (block $v%d (result i32) (try_table (catch $exn $v%d) (catch_all $w%d) %s) (br $e%d)) "
                   "(local.set $i1) %s %s (br $e%d)) %s)" % (k, k, k, k, k, body, k, took(), read, k,
                                                            read if self.p(.5) else "(local.set $h (i32.add (local.get $h) (i32.const 1)))"))
        else:
            # by reference, and thrown on to a handler round the first
            pads = "(catch_all_ref $v%d)" % k if kind == "allref" else "(catch_ref $exn $v%d)" % k
            take = "" if kind == "allref" else "(local.set $i1)"
            res = "(result (ref exn))" if kind == "allref" else "(result i32 (ref exn))"
            onward = "(throw_ref (local.get $xr))"
            out = ("(block $e%d (block $w%d (try_table (catch_all $w%d) (block $v%d %s (try_table %s %s) (br $e%d)) "
                   "(local.set $xr) %s %s (if %s (then %s)) (br $e%d))) %s)" % (
                       k, k, k, k, res, pads, body, k, take, self.stmts(inner, d - 1, r.randint(0, 1)),
                       self.cond(sc, 1), onward, k, read))
        return out + " " + again

    # -- functions
    def scope(self, params, loops, cname):
        refs, decl = list(params), []
        for name, t, nul in (("$x0", "any", 1), ("$x1", "any", 1), ("$a0", "A", 1), ("$a1", "A", 1), ("$a2", "A", 1),
                             ("$b0", "B", 1), ("$b1", "B", 1), ("$c0", "C", 1), ("$d0", "D", 1), ("$e0", "E", 1),
                             ("$v0", "I", 1), ("$v1", "I", 1), ("$s0", "S", 1), ("$r0", "R", 1), ("$q0", "Q", 1),
                             ("$m0", "A", 0), ("$m1", "B", 0), ("$w0", "I", 0)):
            if not nul and not self.w["nn"]:
                continue
            refs.append((name, t, bool(nul)))
            decl.append("(local %s %s)" % (name, self.rt(t, nul)))
        decl += ["(local $h i32) (local $i0 i32) (local $i1 i32) (local $xr exnref)"]
        ext = ["$y0", "$y1"] if self.w["ext"] else []
        decl += ["(local %s externref)" % y for y in ext]
        decl += ["(local %s%d i32)" % (cname, k) for k in range(loops)]
        # what is assigned, a part of them, so that some stay as they began
        mine = [v[0] for v in refs if self.p(.6)] or ["$a0", "$x0"]
        return {"refs": refs, "ints": ["$p", "$i0", "$i1", "$h"], "own": ["$i0", "$i1"], "counters": [],
                "loops": loops, "cname": cname, "mine": mine, "ext": ext}, " ".join(decl)

    def begin(self, sc):
        """the locals that have no null, and most of the others, set"""
        out = []
        early = dict(sc, refs=[v for v in sc["refs"] if v[2]])
        for v in sc["refs"]:
            if v[0] in ("$o",):
                continue
            if not v[2]:
                out.append("(local.set %s %s)" % (v[0], self.solid(early, v[1], 1)))
        for v in sc["refs"]:
            if v[2] and v[0] != "$o" and self.p(.45):
                out.append("(local.set %s %s)" % (v[0], self.new(sc, v[1], 1)))
        out += ["(local.set %s (extern.convert_any %s))" % (y, self.ref(sc, "any", 1)) for y in sc["ext"] if self.p(.7)]
        return " ".join(out)

    def thrower(self, k):
        """a helper that makes something and throws, at some arguments"""
        sc, decl = self.scope([("$o", "A", True)], 1, "$k")
        body = self.stmts(sc, 0, self.r.randint(1, 3))
        test = self.r.choice(("(i32.and (local.get $p) (i32.const 1))", "(i32.eqz (i32.and (local.get $p) (i32.const 3)))",
                              "(ref.is_null (local.get $o))", self.cond(sc, 1)))
        out = "  (func $t%d (type $fn) (param $o (ref null $A)) (param $p i32) (result i32) %s\n    %s %s (if %s (then %s))\n    %s)" % (
            k, decl, self.begin(sc) if self.w["nn"] else "", body, test, self.throw(sc), self.num(sc, 1))
        self.throwers.append("$t%d" % k)
        return out

    def helper(self, k):
        r = self.r
        res = r.choice(("i32", "i32", "A"))
        sc, decl = self.scope([("$o", "A", True)], 1, "$k")
        body = self.stmts(sc, 1, r.randint(1, 3)) if self.p(.7) else ""
        end = self.num(sc, 2) if res == "i32" else self.ref(sc, "A", 2)
        if res == "A":
            # its early ways out give an object, not the number
            body = body.replace("(return (local.get $h))", "(return (local.get $o))")
        begin = self.begin(sc) if self.w["nn"] else ""
        self.helpers.append(("$f%d" % k, res))
        return "  (func $f%d (param $o (ref null $A)) (param $p i32) (result %s) %s\n    %s %s\n    %s)" % (
            k, "i32" if res == "i32" else "(ref null $A)", decl, begin, body, end)

    def module(self):
        r = self.r
        out = ["(module", self.TYPES]
        out.append("""  (func $deep (param $o (ref null $A)) (param $p i32) (result i32)
    (if (result i32) (i32.or (ref.is_null (local.get $o)) (i32.le_s (local.get $p) (i32.const 0)))
      (then (local.get $p))
      (else (i32.add (struct.get $A $n (local.get $o))
                     (call $deep (struct.get $A $next (local.get $o)) (i32.sub (i32.and (local.get $p) (i32.const 7)) (i32.const 1)))))))""")
        out.append("""  (func $dump (param $o (ref null any)) (result i32) (local $h i32)
    (if (ref.is_null (local.get $o)) (then (return (i32.const -7))))
    (if (ref.test (ref $A) (local.get $o)) (then
      (local.set $h (i32.add (struct.get $A $n (ref.cast (ref $A) (local.get $o)))
                             (i32.mul (i32.const 5) (struct.get $A $k (ref.cast (ref $A) (local.get $o))))))
      (if (ref.test (ref $B) (local.get $o)) (then
        (local.set $h (i32.add (i32.mul (local.get $h) (i32.const 3)) (i32.wrap_i64 (struct.get $B $l (ref.cast (ref $B) (local.get $o))))))
        (local.set $h (i32.add (local.get $h) (array.len (struct.get $B $arr (ref.cast (ref $B) (local.get $o))))))))
      (if (ref.test (ref $C) (local.get $o)) (then
        (local.set $h (i32.add (i32.mul (local.get $h) (i32.const 3)) (struct.get_s $C $s (ref.cast (ref $C) (local.get $o)))))))
      (if (ref.test (ref $D) (local.get $o)) (then
        (local.set $h (i32.add (i32.mul (local.get $h) (i32.const 3)) (struct.get_u $D $h (ref.cast (ref $D) (local.get $o)))))))
      (if (ref.test (ref $E) (local.get $o)) (then (local.set $h (i32.add (local.get $h) (i32.const 17)))))
      (return (local.get $h))))
    (if (ref.test (ref array) (local.get $o)) (then (return (i32.add (i32.const 1000) (array.len (ref.cast (ref array) (local.get $o)))))))
    (if (ref.test (ref i31) (local.get $o)) (then (return (i31.get_s (ref.cast (ref i31) (local.get $o))))))
    (i32.const 1))""")
        self.helpers.append(("$deep", "i32"))
        if self.w["throw"]:
            out += [self.thrower(k) for k in range(r.randint(1, 2))]
        for k in range(r.randint(1, 3)):
            out.append(self.helper(k))
        out.append("  (elem declare func %s)" % " ".join([h[0] for h in self.helpers if h[1] == "i32"] + self.throwers))
        for k in range(2):
            sc, decl = self.scope([], r.choice((1, 2, 2, 3)), "$l")
            sc["ints"] = sc["ints"] + ["$q"]
            body = self.stmts(sc, r.choice((2, 3, 3)), r.randint(3, 7))
            seen = [v[0] for v in sc["refs"] if self.p(.25)]
            end = " ".join("(local.set $h (i32.add (i32.mul (local.get $h) (i32.const 7)) (call $dump (local.get %s))))" % v for v in seen)
            out.append('  (func (export "e%d") (param $p i32) (param $q i32) (result i32) %s\n    %s\n    %s\n    %s\n    (local.get $h))' %
                       (k, decl, self.begin(sc), body, end))
        return "\n".join(out) + ")\n"


class Boxes:
    """One module of the family `boxes`: functions of a number that return an
    object of it, a box function each (src/boxfn.c) but for what they may
    start a field with, or call, and for the odd ones, half of them, with
    something about them that makes most of these none."""

    def __init__(self, r):
        self.r = r
        self.fns = []

    def c(self, *w):
        return self.r.choice(w)

    def p(self, q):
        return self.r.random() < q

    def make(self, T, ft, x, v, w):
        """an object of type T: v and w as its number and its other field, h
        what the function starts the one with that a program writes to"""
        return "(struct.new $%s %s %s %s (global.get $K%d))" % (T, self.h, v, w, self.K)

    def fn(self, k):
        r = self.r
        odd = self.p(.5)
        A = self.c("i32", "i32", "i32", "i64")
        T = self.c("B", "P") if A == "i32" else "Q"
        ft = {"B": "i32", "P": "i32", "Q": "i64"}[T]
        self.K = r.randrange(2)
        x = "(local.get $x)"
        num = {"i32": lambda n: "(i32.const %d)" % n, "i64": lambda n: "(i64.const %d)" % n}[A]
        plain = x
        val = plain if not odd else self.pick(
            [(8, plain), (1, "(%s.add %s %s)" % (A, x, num(1))), (1, "(%s.and %s %s)" % (A, x, num(255))),
             (1, "(%s.mul %s %s)" % (A, x, num(1)))])
        # what a field may start with that is no number of the function's: what
        # the function, or another one, did before
        state = [(.5, "(global.get $cnt)"), (.5, "(ref.is_null (global.get $O%d))" % k),
                 (.5, "(ref.is_null (global.get $C%d))" % k)]
        self.h = self.pick([(3, "(i32.const 0)"), (.5, "(i32.wrap_i64 %s)" % x if A == "i64" else x)] + state)
        w = self.pick([(6, "(i32.const 0)"), (2, "(i32.const %d)" % r.randrange(9))]
                      + ([(1, "(i32.wrap_i64 %s)" % x if A == "i64" else x), (1, "(%s.ne %s %s)" % (A, x, num(0)))] + state
                         if odd else []))
        lo, hi = self.c((-128, 127), (0, 9), (-4, 3), (5, 5))
        rng = "(%s.lt_u (%s.sub %s %s) %s)" % (A, A, x, num(lo), num(hi - lo + 1))
        if self.p(.3):
            rng = "(i32.and (%s.ge_s %s %s) (%s.le_s %s %s))" % (A, x, num(lo), A, x, num(hi))
        if odd and self.p(.2):
            rng = "(%s.lt_u %s %s)" % (A, x, num(hi - lo + 1))
        n = hi - lo + 1
        fresh = self.make(T, ft, x, val, w)
        kept = fresh if not odd or self.p(.8) else self.make(T, ft, x, num(3), w)
        idx = "(%s.sub %s %s)" % (A, x, num(lo))
        if A == "i64":
            idx = "(i32.wrap_i64 %s)" % idx
        kind = self.pick([(5, "cache"), (3, "one"), (3, "truth"), (1, "fresh")] + [(3, "odd")] * odd)
        extra = "" if not odd else self.c("", "", "(global.set $cnt (i32.add (global.get $cnt) (i32.const 1)))",
                       "(if (%s.eq %s %s) (then (unreachable)))" % (A, x, num(r.randrange(-3, 300))),
                       "(i32.store (i32.const 8) (i32.const 1))",
                       # itself, a few times, for a number it may keep the box of
                       "(if (%s.lt_u (%s.sub %s %s) %s) (then (local.set $b (call $f%d (%s.sub %s %s)))))"
                       % (A, A, x, num(5), num(1500), k, A, x, num(r.choice((200, 1000, 1 << 30)))))
        glob = "  (global $C%d (mut (ref null $arr)) (ref.null $arr))\n  (global $O%d (mut (ref null $any)) (ref.null $any))\n" \
               "  (global $Y%d (mut (ref null $any)) (ref.null $any))\n" % (k, k, k)
        if kind == "cache":
            ln = n if not odd or self.p(.8) else max(1, n - 1)
            mk = "(if (ref.is_null (global.get $C%d)) (then (global.set $C%d (array.new_default $arr (i32.const %d)))))" % (k, k, ln)
            if odd and self.p(.15):
                mk = "(global.set $C%d (array.new_default $arr (i32.const %d)))" % (k, ln)
            elif self.p(.25):
                # made by a call of itself, for a number that has no place in it,
                # or made and then begun again
                far = num(hi + 1000)
                mk, make = self.pick([
                    (1, ("(if (ref.is_null (global.get $C%d)) (then (drop (call $f%d %s))))" % (k, k, far),
                         "(if (%s.eq %s %s) (then (if (ref.is_null (global.get $C%d)) (then (global.set $C%d "
                         "(array.new_default $arr (i32.const %d)))))))" % (A, x, far, k, k, ln))),
                    (1, ("(if (ref.is_null (global.get $C%d)) (then (global.set $C%d (array.new_default $arr "
                         "(i32.const %d))) (return (call $f%d %s))))" % (k, k, ln, k, x), ""))])
                extra += " " + make
            ret = "(local.get $b)" if not odd or self.p(.9) else "(ref.null $any)"
            body = """(if %s (then
      %s
      (local.set $b (array.get $arr (global.get $C%d) %s))
      (if (ref.is_null (local.get $b)) (then (local.set $b %s) %s))
      (return %s)))
    %s""" % (rng, mk, k, idx, kept,
             "(array.set $arr (global.get $C%d) %s (local.get $b))" % (k, idx) if not odd or self.p(.9) else "",
             ret, fresh)
        elif kind == "one":
            c = num(r.choice((0, 1, 7)))
            body = """(if (%s.eq %s %s) (then
      (if (ref.is_null (global.get $O%d)) (then (global.set $O%d %s)))
      (return (global.get $O%d))))
    %s""" % (A, x, c, k, k, kept, k, fresh)
        elif kind == "truth":
            cond = x if A == "i32" else "(i64.ne %s (i64.const 0))" % x
            if odd and self.p(.3):
                cond = "(%s.gt_s %s %s)" % (A, x, num(0))
            y = self.make(T, ft, x, self.pick([(5, num(1)), (1, x), (1, num(2))]), self.pick([(5, w), (1, "(i32.const 1)")]))
            n_ = self.make(T, ft, x, num(0), w)
            both = self.p(.5)
            mk = "(if (ref.is_null (global.get $O%d)) (then (global.set $Y%d %s) (global.set $O%d %s)))" % (k, k, y, k, n_)
            if both:
                body = "%s\n    (if (result (ref null $any)) %s (then (global.get $Y%d)) (else (global.get $O%d)))" % (mk, cond, k, k)
            else:
                body = """(if %s (then (return %s)))
    (if (ref.is_null (global.get $O%d)) (then (global.set $O%d %s)))
    (global.get $O%d)""" % (cond, y, k, k, n_, k)
        elif kind == "fresh":
            body = fresh
        else:
            body = """(if %s (then
      (if (ref.is_null (global.get $O%d)) (then (global.set $O%d %s)))
      %s
      (return (global.get $O%d))))
    %s""" % (rng, k, k, kept, self.c("", "(global.set $O%d (ref.null $any))" % k), k, fresh)
        self.fns.append((k, A))
        return glob + "  (func $f%d (param $x %s) (result (ref null $any)) (local $b (ref null $any))\n    %s\n    %s)" % (
            k, A, extra, body)

    def pick(self, opts):
        return self.r.choices([o[1] for o in opts], [o[0] for o in opts])[0]

    def num(self, A, sc):
        r = self.r
        n = self.pick([(4, "(i32.const %d)" % r.choice((0, 1, 2, 5, 7, 100, 127, 128, 200, -1, -128, -129, 1000))),
                       (4, "(local.get $p)"), (3, "(local.get $q)"), (1, "(local.get $s)"),
                       (2, "(local.get $l)" if sc.get("loop") else "(local.get $q)"),
                       (2, "(i32.add (local.get $p) (i32.const %d))" % r.choice((-1, 1, 128)))])
        if A == "i64":
            return self.c("(i64.extend_i32_s %s)", "(i64.extend_i32_s %s)", "(i64.extend_i32_u %s)",
                          "(i64.shl (i64.extend_i32_s %s) (i64.const 31))") % n
        return n

    def call(self, sc):
        k, A = self.r.choice(self.fns)
        n = self.num(A, sc)
        if self.p(.1):
            return "(call_ref $%s %s (ref.func $f%d))" % ({"i32": "si32", "i64": "si64"}[A], n, k)
        return "(call $%s%d %s)" % (self.c("f", "f", "f", "w"), k, n)

    def stmts(self, sc, d):
        r = self.r
        out = []
        add = lambda e: "(local.set $s (i32.add (i32.mul (local.get $s) (i32.const 31)) %s))" % e
        obj = lambda: "(local.get $r%d)" % r.randrange(4) if self.p(.7) else self.call(sc)
        for _ in range(r.randint(1, 4)):
            w = r.random()
            if w < .35:
                out.append("(local.set $r%d %s)" % (r.randrange(4), self.call(sc)))
            elif w < .6:
                out.append(add("(call $%s %s)" % (self.c("v", "v", "w", "k", "h"), obj())))
            elif w < .7:
                out.append(add("(ref.eq %s %s)" % (obj(), obj())))
            elif w < .74:
                out.append("(global.set $keep%d %s)" % (r.randrange(2), obj()))
            elif w < .78:
                out.append("(local.set $r%d (global.get $keep%d))" % (r.randrange(4), r.randrange(2)))
            elif w < .82:
                out.append(add("(call $deep %s (i32.const 2))" % obj()))
            elif w < .86:
                out.append("(if (i32.eqz (ref.is_null %s)) (then (struct.set $any $h (ref.as_non_null (local.get $r%d)) (i32.const 3))))"
                           % (("(local.get $r%d)" % (r.randrange(4)),) + (r.randrange(4),)))
            elif w < .88:
                out.append("(global.set $cnt %s)" % self.c("(local.get $p)", "(local.get $s)", "(i32.const 5)"))
            elif w < .95 and d < 2:
                cond = self.c("(i32.and (local.get $p) (i32.const 1))", "(i32.lt_s (local.get $p) (local.get $q))",
                              "(ref.eq (local.get $r0) (local.get $r1))", "(ref.is_null (local.get $r2))")
                out.append("(if %s (then %s) (else %s))" % (cond, " ".join(self.stmts(sc, d + 1)), " ".join(self.stmts(sc, d + 1))))
            elif not sc.get("loop") and d < 2:
                s2 = dict(sc, loop=True)
                out.append("(local.set $l (i32.const 0)) (loop $L %s (br_if $L (i32.lt_s (local.tee $l (i32.add (local.get $l) "
                           "(i32.const 1))) (i32.const %d))))" % (" ".join(self.stmts(s2, d + 1)), r.randint(2, 5)))
        return out

    def module(self):
        r = self.r
        mut = self.c("", "", "mut")
        fv = lambda t: "(mut %s)" % t if mut else t
        writes = mut and self.p(.25)
        out = ["(module", "  (memory 1)", "  (type $K (struct (field $k i32)))",
               "  (type $any (sub (struct (field $h (mut i32)))))",
               "  (type $B (sub final $any (struct (field $h (mut i32)) (field $v %s) (field $w i32) (field $k (ref $K)))))" % fv("i32"),
               "  (type $P (sub final $any (struct (field $h (mut i32)) (field $v %s) (field $w %s) (field $k (ref $K)))))"
               % (fv(self.c("i8", "i16")), self.c("i8", "i16")),
               "  (type $Q (sub final $any (struct (field $h (mut i32)) (field $v %s) (field $w i32) (field $k (ref $K)))))" % fv("i64"),
               "  (type $arr (array (mut (ref null $any))))",
               "  (type $si32 (func (param i32) (result (ref null $any))))",
               "  (type $si64 (func (param i64) (result (ref null $any))))",
               "  (global $K0 (ref $K) (struct.new $K (i32.const 40))) (global $K1 (ref $K) (struct.new $K (i32.const 41)))",
               "  (global $cnt (mut i32) (i32.const 0))",
               "  (global $keep0 (mut (ref null $any)) (ref.null $any)) (global $keep1 (mut (ref null $any)) (ref.null $any))"]
        for k in range(r.randint(1, 3)):
            out.append(self.fn(k))
        for k, A in self.fns:
            out.append("  (func $w%d (param %s) (result (ref null $any)) (return_call $f%d (local.get 0)))" % (k, A, k))
        out.append("  (elem declare func %s)" % " ".join("$f%d" % f[0] for f in self.fns))
        o = lambda t: "(ref.cast (ref $%s) (local.get $o))" % t
        def of(name, b, p, q):
            out.append("""  (func $%s (param $o (ref null $any)) (result i32)
    (if (ref.is_null (local.get $o)) (then (return (i32.const -7))))
    (if (ref.test (ref $B) (local.get $o)) (then (return %s)))
    (if (ref.test (ref $P) (local.get $o)) (then (return %s)))
    %s)""" % (name, b, p, q))
        of("v", "(struct.get $B $v %s)" % o("B"), "(struct.get%s $P $v %s)" % (self.c("_s", "_u"), o("P")),
           "(i32.wrap_i64 (struct.get $Q $v %s))" % o("Q"))
        of("w", "(struct.get $B $w %s)" % o("B"), "(struct.get%s $P $w %s)" % (self.c("_s", "_u"), o("P")),
           "(struct.get $Q $w %s)" % o("Q"))
        of("k", *["(struct.get $K $k (struct.get $%s $k %s))" % (t, o(t)) for t in "BPQ"])
        of("h", *["(struct.get $%s $h %s)" % (t, o(t)) for t in "BPQ"])
        out.append("""  (func $deep (param $o (ref null $any)) (param $d i32) (result i32)
    (if (result i32) (local.get $d)
      (then (i32.add (call $deep (local.get $o) (i32.sub (local.get $d) (i32.const 1))) (i32.const 1)))
      (else (call $v (local.get $o)))))""")
        if writes:
            out.append("  (func $wr (param $o (ref null $any)) (if (ref.test (ref $B) (local.get $o)) "
                       "(then (struct.set $B $v %s (i32.const 99)))))" % o("B"))
        for e in range(2):
            ss = self.stmts({}, 0) + self.stmts({}, 0)
            if writes:
                ss.insert(r.randrange(len(ss) + 1), "(call $wr (local.get $r%d))" % r.randrange(4))
            out.append('  (func (export "e%d") (param $p i32) (param $q i32) (result i32) (local $s i32) (local $l i32)\n    %s\n    %s\n    (local.get $s))'
                       % (e, " ".join("(local $r%d (ref null $any))" % i for i in range(4)), "\n    ".join(ss)))
        # P's number is an i32 whatever it is held in; Q's and its argument i64
        return "\n".join(out) + ")\n"


def make(seed, family):
    r = random.Random(seed)
    if family == "all":
        family = "boxes" if r.random() < .25 else "objects"
    return (Objects if family == "objects" else Boxes)(r).module()


def levels(seed):
    """the option sets a module is compiled with after -O0: the flags, whether
    the program checks what was taken for granted, and the collector's
    settings it runs with a second time, or None"""
    r = random.Random(seed ^ 0x5a5a)
    off = some_off(r, OFF)
    # a collection at every allocation, the heap verified after it and what is
    # dead poisoned, and in most programs every object moved: a reference the
    # code did not tell the collector about is gone at the next read
    gc = {"WARMC_GC_STRESS": "1", "WARMC_GC_VERIFY": "1"}
    if r.random() < .8:
        gc["WARMC_GC_RELOCATE_ALL"] = "1"
    return [("-O2", False, gc), ("-O2", True, None),
            (r.choice(("-O3", "-O1", "-O2 -fexact-trap", "-O2 " + off, "-O2 " + off)), r.random() < .5,
             gc if r.random() < .3 else None)]


class Gc(fuzzrun.Runner):
    name, option, families = "gc", "family", ("objects", "boxes")

    @staticmethod
    def text(seed, family):
        return make(seed, family)

    def answers(self, exe, gc={}):
        out = []
        for e, a in CALLS:
            q = self.run([exe, e, str(a[0]), str(a[1])], gc)
            if not q:
                out.append("no end")
                continue
            m = re.search(r"trap: (.*)", q.stderr)
            out.append(q.stdout.strip() if q.returncode == 0 else
                       "trap: " + m[1] if m else "exit code %d" % q.returncode)
        return out

    def against_wasmtime(self, wat, want):
        for (e, a), w in zip(CALLS, want):
            q = self.wasmtime(["run", "-W", "gc=y,function-references=y,exceptions=y,tail-call=y",
                               "--invoke", e, wat, str(a[0]), str(a[1])])
            if not q:
                continue
            got = "i32:" + q.stdout.strip() if q.returncode == 0 else "trap"
            if got != ("trap" if w.startswith("trap") else w):
                raise Wrong("-O0 is not wasmtime's", "%s(%d, %d): wasmtime %s, -O0 %s %s" % (
                    e, a[0], a[1], got, w, q.stderr.strip()[-300:]))

    def check(self, seed, text, wat, exe):
        self.compile(wat, exe, "-O0")
        want = self.answers(exe)
        if "no end" in want:
            raise Wrong("no end at -O0", " ".join("%s(%d, %d)" % (e, *a) for (e, a), w in zip(CALLS, want) if w == "no end"))
        if self.a.wasmtime:
            self.against_wasmtime(wat, want)
        stress = {"WARMC_GC_STRESS": "1", "WARMC_GC_VERIFY": "1"}
        for flags, check, gc in levels(seed):
            self.compile(wat, exe, flags, check)
            if seed % 2:
                self.other(wat, exe, flags)
            for env in [{}] + [gc] * (gc is not None):
                got = self.answers(exe, env)
                if got != want:
                    raise Wrong("wrong at " + " ".join([flags] + ["WARMC_CHECK_TYPES=1"] * check +
                                                       ["%s=%s" % kv for kv in env.items()]),
                                "\n".join("%s(%d, %d): %s, -O0 %s" % (e, *a, g, w)
                                          for (e, a), g, w in zip(CALLS, got, want) if g != w))
        if self.warmrun and seed % 3 == 0:      # two of the calls in the JIT
            r = random.Random(seed ^ 0x3c3c)
            flags, env = r.choice(("-O2", "-O2", "-O3", "-O1", "-O0", "-O2 " + some_off(r, OFF))), r.choice(({}, stress))
            for (e, a), w in r.sample(list(zip(CALLS, want)), 2):
                q = self.jit(wat, flags, [e, str(a[0]), str(a[1])], env)
                got = q.stdout.strip() if q else "no end"
                if got != w:
                    raise Wrong("wrong in the JIT at " + " ".join([flags] + ["%s=%s" % kv for kv in env.items()]),
                                "%s(%d, %d): %s, -O0 %s" % (e, *a, got, w))
        return len(want), sum(w.startswith("trap") for w in want)


if __name__ == "__main__":
    sys.exit(fuzzrun.main(Gc, __doc__))
