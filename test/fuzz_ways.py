"""Random loops by the ways into and out of them, each optimisation level
against -O0.

test/fuzz_loops.py is about what a loop does to memory and arrays; this one is
about its shape, for the passes that copy a loop or a part of it: rotation,
the version without bounds checks, one choice made of a test, unrolling of a
nest, and the vectoriser's scalar rest.  A module is made of

  * objects with fields that a loop's test reads and its body writes, through
    another name of the same object now and then, a ring of them to walk,
    arrays of i32, i8 and references, some of the names null in a share of
    the modules;
  * two to four functions of (n, k), each a nest of loops, tests, switches
    and handlers over a dozen locals.  A loop is tested at the top by a
    counter that goes up or down, a field, a length, a null, a value the
    round before made; it is left by breaks that go where its test goes, out
    of an outer loop, or on with the next round of one, a br_table and a
    br_on_null among them; it carries values round and past every way out;
  * handlers, in most modules: try_table with catch, catch_ref, catch_all and
    catch_all_ref in any order, one in another, their targets in a loop, out
    of it, or a loop itself, what was caught thrown again by throw_ref;
    throws by a call that is taken in or not, by one through a table, right
    in the body, on the round a value says, of numbers and of references;
    tail calls out of any of it; values a handler alone reads; small
    functions taken into a body, a loop right behind a call that may throw in
    each;
  * continuations, in some: each function runs in one, suspends in its loops
    and handlers and is thrown into there, and runs others of its own;
  * every local a function has in its answer, and in a hash on some of the
    ways, in handlers above all.

What is compared, how, and what the options say: test/fuzz_loops.py.

Usage: fuzz_ways.py [--seed N] [--count N] [--jobs N] [--kind all|ways|eh|cont]
                    [--build DIR] [--out DIR] [--wasmtime]
"""
import random
import sys

import fuzz_loops
import fuzzrun

I32 = ("a", "b", "c")
KS = (0, 1, 2, 3, 4, 5, 7, 8, 15, 16, 31, 33, 63, 64, 100, 255, 1000, 65535, 0x7fffffff, -1, -2, -3, -8, -0x80000000)


class Fn:
    def __init__(self):
        self.exits = []         # labels a break may go to, the innermost last
        self.heads = []         # loops the next round of which a body may ask for
        self.count = []         # counters of the loops around, the innermost last
        self.locals = {}
        self.caught = []        # locals an exnref is in
        self.depth = 0
        self.room = 0           # statements left to make
        self.fibers = 0         # loops around that run a continuation


class Module:
    def __init__(self, r, kind):
        self.r = r
        self.cont = r.random() < .15 if kind == "all" else kind == "cont"
        self.eh = r.random() < .7 if kind == "all" else kind != "ways"
        self.nulls = r.random() < .15       # a ring with an end, names that are null
        self.wild = r.choice((0, 0, 0, .05, .2))    # accesses that nothing keeps in bounds
        self.calls = r.choice((0, .1, .1, .3))      # calls and throws in a loop's body
        self.few = r.sample(KS, 3) if r.random() < .5 else KS   # so that a loop and what is behind it read one
        self.parts = 0
        self.nlab = 0

    def p(self, q):
        return self.r.random() < q

    def lab(self, x):
        self.nlab += 1
        return "$%s%d" % (x, self.nlab)

    def k(self, small=False):
        return "(i32.const %d)" % self.r.choice(KS[:10] if small else self.few if self.p(.6) else KS)

    # ---- values

    def obj(self):
        return "(local.get $%s)" % self.r.choice("oop")

    def arr(self):
        return "(local.get $%s)" % self.r.choice("xxy")

    def field(self, o=None):
        return "(struct.get $S $%s %s)" % (self.r.choice(("n", "n", "v", "v", "m")), o or self.obj())

    def iv(self, f):
        """a counter, or a sum of one"""
        i = "(local.get $%s)" % self.r.choice(f.count[-2:]) if f.count else "(i32.and (local.get $k) (i32.const 7))"
        w = self.r.random()
        if w < .7:
            return i
        if w < .85:
            return "(i32.add %s (i32.const %d))" % (i, self.r.choice((1, 1, 2, 3, -1)))
        return "(i32.add %s (i32.and (local.get $%s) (i32.const 7)))" % (i, self.r.choice(I32 + ("k",)))

    def elem(self, f, x=None):
        """an element, in bounds but in wild modules"""
        x = x or self.arr()
        if self.p(.12):
            b = "(array.get_%s $B (local.get $z) %s)" % (self.r.choice("su"), self.at(f, "(local.get $z)"))
            return b
        return "(array.get $W %s %s)" % (x, self.at(f, x))

    def at(self, f, x):
        i = self.iv(f)
        if self.p(self.wild) or (f.count and self.p(.4) and f.bound == x):
            return i
        return self.r.choice(("(i32.rem_u %s (array.len %s))", "(i32.and %s (i32.const 3))" + "%.0s")) % (i, x)

    def i32(self, f, d=2):
        w = self.r.random()
        if d == 0 or w < .3:
            v = self.r.random()
            if v < .45:
                return "(local.get $%s)" % self.r.choice(I32 + ("k",))
            if v < .7:
                return self.iv(f)
            return self.k()
        if w < .42:
            return self.field()
        if w < .54:
            return self.elem(f)
        if w < .58:
            return "(array.len %s)" % self.arr()
        if w < .61:
            return "(global.get $g32)"
        if w < .65:
            return "(i32.wrap_i64 (local.get $w))"
        if w < .69:
            return "(select %s %s %s)" % (self.i32(f, d - 1), self.i32(f, d - 1), self.cond(f, d - 1))
        if w < .74:
            return "(i32.%s %s %s)" % (self.r.choice(("shl", "shr_u", "shr_s", "rotl")), self.i32(f, d - 1), self.k(True))
        return "(i32.%s %s %s)" % (self.r.choice(("add", "add", "sub", "mul", "and", "or", "xor")),
                                   self.i32(f, d - 1), self.i32(f, d - 1))

    def cond(self, f, d=1):
        w = self.r.random()
        if w < .12:                             # what no round of a loop changes
            return "(i32.and (local.get $k) (i32.const %d))" % self.r.choice((1, 2, 4))
        if w < .2:
            return "(ref.is_null (struct.get $S $x %s))" % self.obj()
        if w < .26:
            return "(ref.eq (local.get $o) (local.get $p))"
        return "(i32.%s %s %s)" % (self.r.choice(("lt_s", "lt_u", "ge_s", "ge_u", "gt_s", "le_u", "eq", "eq", "ne")),
                                   self.i32(f, d), self.i32(f, d - 1) if d else self.k())

    # ---- statements

    def stmts(self, f, n):
        return [self.stmt(f) for _ in range(n)]

    def seq(self, f, n):
        return "\n".join(self.stmts(f, n))

    def note(self, f):
        """what some locals hold goes into the hash"""
        v = self.r.choice(["(i64.extend_i32_u (local.get $%s))" % x for x in I32 + tuple(f.count[-1:])] +
                          ["(local.get $w)", "(i64.reinterpret_f64 (local.get $d))", "(call $id (local.get $o))"])
        return "(global.set $g64 (call $mix (global.get $g64) %s))" % v

    def set(self, f):
        w = self.r.random()
        if w < .45:
            return "(local.set $%s %s)" % (self.r.choice(I32), self.i32(f))
        if w < .6:
            return "(local.set $w (i64.%s (local.get $w) (i64.extend_i32_%s %s)))" % (
                self.r.choice(("add", "add", "xor", "mul")), self.r.choice("su"), self.i32(f, 1))
        if w < .66:
            return "(local.set $d (f64.add (local.get $d) (f64.convert_i32_s %s)))" % self.i32(f, 1)
        if w < .74:
            return "(local.set $%s (struct.get $S $next %s))" % (self.r.choice("op"), self.obj())
        if w < .8:
            return "(local.set $%s (local.get $%s))" % self.r.choice((("o", "p"), ("p", "o")))
        if w < .86:
            return "(local.set $%s (struct.get $S $x %s))" % (self.r.choice("xy"), self.obj())
        if w < .9:
            return "(local.set $o (struct.new $S (i32.and %s (i32.const 31)) (i32.and %s (i32.const 63)) %s %s %s))" % (
                self.i32(f, 1), self.i32(f, 1), "(local.get $p)", self.arr(), self.k())
        return self.note(f)

    def put(self, f):
        w = self.r.random()
        if w < .4:
            return "(struct.set $S $n %s (i32.and %s (i32.const 31)))" % (
                self.obj(), self.r.choice(("(i32.%s (struct.get $S $n (local.get $%s)) (i32.const 1))" % (
                    self.r.choice(("add", "sub")), self.r.choice("op")), self.i32(f, 1))))
        if w < .55:
            return "(struct.set $S $v %s %s)" % (self.obj(), self.i32(f, 1))
        if w < .85:
            x = self.arr()
            return "(array.set $W %s %s %s)" % (x, self.at(f, x), self.i32(f, 1))
        if w < .92:
            return "(array.set $B (local.get $z) %s %s)" % (self.at(f, "(local.get $z)"), self.i32(f, 1))
        return "(global.set $g32 %s)" % self.i32(f, 1)

    def leave(self, f):
        """a way out of a loop, or on with its next round"""
        w = self.r.random()
        if f.heads and w < .2:
            return "(br_if %s %s)" % (self.r.choice(f.heads[-2:]), self.cond(f))
        if not f.exits:
            return self.set(f)
        to = f.exits[-1] if self.p(.75) else self.r.choice(f.exits)
        i = self.iv(f)
        if w < .6:                              # by the counter
            c = "(i32.%s %s %s)" % (self.r.choice(("ge_s", "ge_u", "gt_s", "eq")), i, self.r.choice(
                (self.k(True), "(array.len %s)" % self.arr(), "(local.get $n)", "(i32.and (local.get $k) (i32.const 15))")))
        else:
            c = self.cond(f)
        pre = self.set(f) + "\n" if self.p(.3) else ""
        w = self.r.random()
        if w < .1 and len(f.exits) + len(f.heads) > 1:
            ls = [self.r.choice(f.exits + f.heads) for _ in range(self.r.choice((1, 2, 3)))]
            b = self.lab("on")
            ls = " ".join(self.r.sample(ls + [b], len(ls) + 1))
            return "%s(block %s (br_table %s %s (i32.and %s (i32.const 7))))" % (pre, b, ls, b, self.i32(f, 1))
        if w < .25:
            return "%s(if %s (then %s\n(br %s)))" % (pre, c, self.set(f), to)
        if w < .3:
            return "%s(drop (br_on_null %s %s))" % (pre, to, self.r.choice((
                "(local.get $%s)" % self.r.choice("opxy"), "(struct.get $S $%s %s)" % (self.r.choice(("next", "x")), self.obj()))))
        if w < .39:                             # what the last one throws no handler here catches
            return "%s(if %s (then %s))" % (pre, c, ("(return %s)" if not self.eh or self.p(.5) else
                                                     "(return_call $fin %s (local.get $k))") % self.answer(f))
        if w < .54:                             # one test's two ways to one place, with something else on each
            a, b = self.set(f), self.set(f)
            if self.p(.6):                      # (of two numbers a select chooses)
                v = self.r.choice(("op", "xy"))
                a, b = ("(local.set $%s %s)" % (v[0], x) for x in self.r.sample(
                    ["(local.get $%s)" % v[1], "(struct.get $S $%s (local.get $%s))" % ("next" if v == "op" else "x", "p"),
                     "(ref.null $%s)" % ("S" if v == "op" else "W")] if self.nulls else
                    ["(local.get $%s)" % v[1], "(global.get $%s0)" % ("o" if v == "op" else "x")], 2))
            return "%s(if %s (then %s\n(br_if %s %s)\n%s\n(br %s)))" % (
                pre, c, a, to, self.cond(f), b, to if self.p(.8) else self.r.choice(f.exits))
        return "%s(br_if %s %s)" % (pre, to, c)

    def throw(self, f):
        """a call that may throw, or a throw"""
        w = self.r.random()
        a, b = self.i32(f, 1), self.r.choice(("(local.get $k)", self.k(True)))
        if self.parts and self.p(.25):
            return "(local.set $w (call $part%d (i32.and %s (i32.const 31)) %s))" % (self.r.randrange(self.parts), a, b)
        if self.cont and self.p(.5):            # what resumes it may throw there
            return self.r.choice(("(suspend $y %s)", "(local.set $%s (suspend $q %%s))" % self.r.choice(I32))) % a
        if w < .25:
            return "(call $may %s %s)" % (a, b)
        if w < .4:
            return "(local.set $%s (call $far %s %s))" % (self.r.choice(I32), a, b)
        if w < .6:
            return self.far(f)
        t = self.r.choice(("(throw $t %s)" % self.i32(f, 1), "(throw $u (local.get $w))", "(throw $z)",
                           "(throw $r %s)" % self.obj()))
        if f.caught and self.p(.3):
            t = "(throw_ref (local.get $%s))" % self.r.choice(f.caught)
        return "(if %s (then %s))" % (self.cond(f), t)

    def far(self, f):
        """a call that may throw and that nothing takes in"""
        return "(local.set $%s (call_indirect (type $f2) %s %s (i32.and %s (i32.const 1))))" % (
            self.r.choice(I32), self.i32(f, 1), self.r.choice(("(local.get $k)", self.k(True))), self.i32(f, 0))

    def handler(self, f, d):
        """a body with a handler round it, what it catches in blocks behind"""
        r = self.r
        done = self.lab("done")
        f.depth += 1
        body = self.block(f, d)
        if self.p(.4):                          # a loop whose values the handler gets from the second call
            body += "\n" + "\n".join((self.far(f), self.loop(f, 0), self.far(f)))
        if self.p(.7):
            body += "\n" + self.throw(f)
        if self.p(.4):
            body = self.throw(f) + "\n" + body
        if self.p(.4):                          # what the body made of these the handler alone reads
            body += "\n" + "\n".join(r.sample(["(local.set $%s %s)" % (x, self.k()) for x in I32] + [
                "(local.set $w (i64.const 5))", "(local.set $d (f64.const 0.5))", "(local.set $o (global.get $o1))",
                "(local.set $x (global.get $x1))"], r.choice((3, 5, 7))))
        clauses, outs = [], []
        for _ in range(r.choice((1, 1, 2, 3))):
            what = r.choice(("$t", "$t", "$u", "$r", "$z", "all", "all"))
            ref = self.p(.4)
            to = None
            if not ref and what in ("$z", "all") and (f.exits or f.heads) and self.p(.35):
                to = r.choice(f.exits + f.heads)    # right to a loop, or out of one
            else:
                to = self.lab("h")
                outs.append((to, what, ref))
            clauses.append("(%s%s%s %s)" % ("catch" if what != "all" else "catch_all", "_ref" if ref else "",
                                            " " + what if what != "all" else "", to))
            if what == "all" and self.p(.7):
                break
        f.depth -= 1
        s = "(try_table %s\n%s)\n(br %s)" % (" ".join(clauses), body, done)
        for to, what, ref in outs:              # the first clause's block the innermost
            ty = {"$t": " i32", "$u": " i64", "$r": " (ref null $S)"}.get(what, "") + (" exnref" if ref else "")
            s = "(block %s%s\n%s)" % (to, " (result%s)" % ty if ty else "", s)
            take = []
            if ref:
                e = "e%d" % len(f.caught)
                f.locals[e] = "exnref"
                take.append("(local.set $%s)" % e)
                f.caught.append(e)
            if what == "$t":
                take.append("(local.set $%s)" % r.choice(I32))
            elif what == "$u":
                take.append("(local.set $w)")
            elif what == "$r":
                take.append("(local.set $%s)" % r.choice("op"))
            s += "\n" + "\n".join(take + [self.note(f) for _ in range(r.randint(0, 2))])
            if self.p(.5):
                s += "\n" + (self.block(f, d - 1) if d > 0 and self.p(.3) else self.set(f))
            if ref and self.p(.25):
                s += "\n(if %s (then (throw_ref (local.get $e%d))))" % (self.cond(f), len(f.caught) - 1)
            s += "\n(br %s)" % done
            if ref:
                f.caught.pop()
        return "(block %s\n%s)" % (done, s)

    def fiber(self, f):
        """a continuation run to its end, or given up: a loop that ends where
        nothing more is suspended"""
        k, m = "kv%d" % f.fibers, "kn%d" % f.fibers
        f.locals[k] = "(ref null $cv)"
        f.locals[m] = "i32"
        done, first, top, more = self.lab("done"), self.lab("y"), self.lab("next"), self.lab("y")
        a, b, v, res = self.i32(f, 1), self.i32(f, 1), self.r.choice(I32), self.r.choice(I32)
        f.fibers += 1
        f.exits.append(done)
        f.heads.append(top)
        body = self.seq(f, self.r.choice((0, 1, 2)))
        f.heads.pop()
        f.exits.pop()
        f.fibers -= 1
        new = "(cont.new $cg (ref.func $gen))"
        take = "(local.set $%s) (local.set $%s)" % (k, v)
        return """(local.set $%s (i32.const 0))
(block %s (block %s (result i32 (ref $cv))
(local.set $%s (resume $cg (on $y %s) %s %s %s))
(br %s))
%s
(loop %s
(br_if %s (i32.gt_u (local.tee $%s (i32.add (local.get $%s) (i32.const 1))) (i32.const 20)))
%s
(block %s (result i32 (ref $cv))
(local.set $%s (resume $cv (on $y %s) (local.get $%s)))
(br %s))
%s
(br %s)))""" % (m, done, first, res, first, a, b, new, done, take, top, done, m, m, body, more, res, more, k, done, take, top)

    def stmt(self, f):
        w = self.r.random()
        if w < .38:
            return self.set(f)
        if w < .55:
            return self.put(f)
        if w < .72:
            return self.leave(f)
        if w < .86:
            f.depth += 1
            a = self.seq(f, self.r.choice((1, 1, 2)))
            b = self.seq(f, 1) if self.p(.5) else ""
            f.depth -= 1
            return "(if %s (then %s)%s)" % (self.cond(f), a, " (else %s)" % b if b else "")
        if self.eh and self.p(self.calls if f.count else .6):
            return self.throw(f)
        return self.put(f)

    def block(self, f, d):
        """statements, loops and handlers"""
        s = []
        for _ in range(self.r.choice((1, 1, 2))):
            w = self.r.random()
            if d > 0 and w < .6 and f.room > 0:
                f.room -= 1
                s.append(self.loop(f, d))
            elif d > 0 and w < .8 and self.eh and f.room > 0 and (not f.count or self.p(.2 + self.calls)):
                f.room -= 1
                s.append(self.fiber(f) if self.cont and self.p(.4) else self.handler(f, d))
            else:
                s.append(self.stmt(f))
        return "\n".join(s)

    # ---- loops

    def nest(self, f, d):
        """a loop of a few rounds, a constant number of them, round another
        and itself in one, each left by its own test alone (unroll_nest_one)"""
        r = self.r
        n = len(f.count)
        i, j, o = "i%d" % n, "i%d" % (n + 1), "i%d" % (n + 2)
        top, mid, low = self.lab("top"), self.lab("mid"), self.lab("low")
        for x in (i, j, o):
            f.locals[x] = "i32"
        at = r.choice((0, 0, 1))
        trip = r.choice((2, 3, 3, 4, 5, 8, 9))
        step = r.choice((1, 1, 2))
        inner = r.choice(("(i32.const 0)", "(i32.const 0)", "(i32.add (local.get $%s) (i32.const 1))" % j))
        low_n = r.choice(("(i32.const %d)" % r.choice((3, 4, 6)), "(i32.and (local.get $k) (i32.const 7))"))
        bodies = []
        for c in ((i, j, o), (i, j), (i,)):
            f.count += c
            bodies.append("\n".join(self.set(f) if self.p(.6) else self.put(f) for _ in range(r.choice((1, 1, 2)))))
            del f.count[n:]
        def up(x, by):
            return "(local.tee $%s (i32.add (local.get $%s) (i32.const %d)))" % (x, x, by)
        return """(local.set $%s (i32.const 0))
(loop %s
(local.set $%s (i32.const %d))
(loop %s
(local.set $%s %s)
(loop %s
%s
(br_if %s (i32.lt_s %s %s)))
%s
(br_if %s (i32.%s %s (i32.const %d))))
%s
(br_if %s (i32.lt_s %s (i32.const %d))))""" % (
            i, top, j, at, mid, o, inner, low, bodies[0], low, up(o, 1), low_n, bodies[1],
            mid, r.choice(("lt_s", "lt_u", "lt_u")), up(j, step), at + trip * step - r.choice((0, step - 1)),
            bodies[2], top, up(i, 1), r.choice((2, 5)))

    def plain(self, f, d):
        """a loop over arrays it does not change, which reads and writes them
        at its counter: what a second version and vectors are made for"""
        r = self.r
        n = len(f.count)
        i = "i%d" % n
        f.locals[i] = "i32"
        g = "(local.get $%s)" % i
        out, top = self.lab("out"), self.lab("top")
        x, y = r.choice(("xy", "xy", "yx", "xx"))
        at = lambda: r.choice((g, g, g, g, "(i32.add %s (i32.const 1))" % g, "(i32.sub %s (i32.const 1))" % g,
                               "(i32.add %s (local.get $k))" % g)[:6 if within else 7]) if not free else "(i32.and %s (i32.const 3))" % g
        free = self.p(.15)
        within = self.p(.75)                    # every access in bounds, by a bound of its own
        get = lambda a: "(array.get $W (local.get $%s) %s)" % (a, at())
        def one():
            w = r.random()
            v = r.choice(I32)
            if w < .3:
                return "(local.set $%s (i32.%s (local.get $%s) %s))" % (v, r.choice(("add", "add", "xor", "sub")), v, get(x))
            if w < .4:
                return "(local.set $w (i64.add (local.get $w) (i64.extend_i32_%s %s)))" % (r.choice("su"), get(x))
            if w < .7:
                e = r.choice(("%s" % get(x), "(i32.add %s %s)" % (get(x), get(y)), "(i32.add %s (local.get $%s))" % (get(x), v),
                              "(i32.mul %s (i32.const 7))" % get(x), g, "(i32.xor %s (local.get $k))" % g))
                return "(array.set $W (local.get $%s) %s %s)" % (y, at(), e)
            if w < .78:
                return "(array.set $B (local.get $z) %s %s)" % (at(), get(x))
            if w < .86:
                return "(local.set $%s %s)" % (v, get(x))
            return "(if %s (then %s) (else %s))" % (self.r.choice((
                "(i32.and (local.get $k) (i32.const %d))" % r.choice((1, 2)), "(i32.and %s (i32.const 1))" % g,
                "(i32.gt_s %s (i32.const 40))" % get(x))), one(), one() if self.p(.7) else "")
        body = "\n".join(one() for _ in range(r.choice((1, 1, 2, 3))))
        refs = self.p(.15)                      # references alone
        if refs:
            u, v = r.choice(("qt", "qt", "tq", "tt"))
            body = "\n".join("(array.set $R (local.get $%s) %s %s)" % (v, at(), r.choice((
                "(array.get $R (local.get $%s) %s)" % (u, at()),) * 4 + ("(local.get $o)", "(ref.null $S)")))
                             for _ in range(r.choice((1, 1, 1, 2))))
        hi = r.choice(("(local.get $n)", "(local.get $n)", "(array.len (local.get $%s))" % x, "(array.len (local.get $%s))" % y,
                       "(struct.get $S $n (local.get $%s))" % r.choice("op"), "(i32.const %d)" % r.choice((4, 9, 16, 33))))
        sg = r.choice("sssu")
        most = ""
        if within:
            m = "m%d" % n
            f.locals[m] = "i32"
            hi = "(local.get $%s)" % m
            most = "(local.set $%s (call $least%s))\n" % (
                m, "_r (local.get $n) (local.get $q) (local.get $t)" if refs else
                " (local.get $n) (local.get $x) (local.get $y) (local.get $z)")
        leave = ""
        if self.p(.3):                          # by its counter, or by what it reads
            to = f.exits[-1] if f.exits and self.p(.2) else out
            leave = "(br_if %s %s)" % (to, r.choice((
                "(i32.ge_s %s (array.len (local.get $%s)))" % (g, y), "(i32.ge_s %s (struct.get $S $n (local.get $o)))" % g,
                "(i32.ge_s %s (i32.and (local.get $k) (i32.const 31)))" % g, "(i32.eq %s (i32.const %d))" % (g, r.choice((2, 11, 30))),
                "(i32.eq %s (local.get $a))" % get(x))))
            if self.p(.3):
                leave = "(if %s (then %s\n(br %s)))" % (leave.split(" ", 2)[2][:-1], self.set(f), to)
        f.count.append(i)
        if d > 0 and f.room > 0 and self.p(.15):
            f.room -= 1
            body = r.choice((body + "\n" + self.plain(f, d - 1), self.plain(f, d - 1) + "\n" + body))
        f.count.pop()
        if self.p(.5):
            body = leave + "\n" + body
        else:
            body += "\n" + leave
        up = "(i32.add %s (i32.const %d))" % (g, r.choice((1, 1, 1, 1, 1, 2)))
        init = most + "(local.set $%s %s)" % (i, "(i32.const 1)" if within else r.choice((
            "(i32.const 0)", "(i32.const 0)", "(i32.const 0)", "(i32.const 1)", "(i32.and (local.get $k) (i32.const 3))")))
        if self.p(.6):
            return "%s\n(block %s (loop %s\n(br_if %s (i32.ge_%s %s %s))\n%s\n(local.set $%s %s)\n(br %s)))" % (
                init, out, top, out, sg, g, hi, body, i, up, top)
        return "%s\n(block %s (br_if %s (i32.ge_%s %s %s)) (loop %s\n%s\n(br_if %s (i32.lt_%s (local.tee $%s %s) %s))))" % (
            init, out, out, sg, g, hi, top, body, top, sg, i, up, hi)

    def loop(self, f, d):
        r = self.r
        w = r.random()
        if w < .07:
            return self.nest(f, d)
        if w < .4:
            return self.plain(f, d)
        i = "i%d" % len(f.count)
        f.locals[i] = "i32"
        g = "(local.get $%s)" % i
        out, top = self.lab("out"), self.lab("top")
        save = f.bound
        x = self.arr()
        most = r.choice((3, 9, 20)) if f.count else 40
        kind = r.choice(("len", "len", "len", "n", "n", "field", "field", "field", "const", "const", "null", "value"))
        f.bound = x if kind == "len" else None
        def t(v):
            return "(local.tee $%s %s)" % (r.choice(I32), v) if self.p(.25) else v
        if kind == "len":
            hi = "(array.len %s)" % x
        elif kind == "n":
            hi = "(local.get $n)"
        elif kind == "field":
            hi = "(struct.get $S $n (local.get $o))"
        else:
            hi = "(i32.const %d)" % r.choice((1, 2, 3, 3, 4, 8, 17))
        hi = t(hi)
        op = r.choice(("ge_s", "ge_s", "ge_s", "ge_u"))
        test = "(i32.%s %s %s)" % (op, t(g), hi)
        if kind == "null":
            test = "(ref.is_null %s)" % r.choice(("(local.get $o)", "(struct.get $S $next (local.get $o))",
                                                  "(struct.get $S $x (local.get $o))"))
        elif kind == "value":
            test = "(i32.%s (local.get $%s) %s)" % (r.choice(("eq", "gt_s", "lt_u")), r.choice(I32), self.k(True))
        if self.p(.1):
            test = "(i32.%s %s %s)" % (r.choice(("or", "and")), test, self.cond(f, 0))
        # what ends a loop whose own test may not
        fuse = "" if kind in ("len", "n", "const") and "(i32.and" not in test and self.p(.9) else \
            "(br_if %s (i32.ge_s %s (i32.const %d)))" % (out, g, most)
        if kind in ("len", "n") and f.count and not fuse and self.p(.5):
            fuse = "(br_if %s (i32.ge_s %s (i32.const %d)))" % (out, g, most)
        f.count.append(i)
        f.exits.append(out)
        by = r.choice((1, 1, 1, 1, 2, 3))
        first = "(i32.const %d)" % r.choice((0, 0, 0, 0, 1, 2))
        down = kind in ("len", "n", "const") and self.p(.3)
        if down:                                # to nothing, whatever the length is by then
            f.bound, fuse = None, ""
            first = "(i32.sub %s (i32.const 1))" % hi
            test = r.choice(("(i32.lt_s %s (i32.const 0))", "(i32.le_s %s (i32.const -1))")) % g
        step = "(local.set $%s (i32.%s %s (i32.const %d)))" % ((i,) + (
            r.choice((("sub", g, by), ("add", g, -by))) if down else ("add", g, by)))
        early = self.p(.35)                     # the counter goes on first, and the body may ask for the next round
        form = r.random()
        if early and form >= .8:                # past the test at the bottom
            fuse = "(br_if %s (i32.%s %s (i32.const %d)))" % (out, "lt_s" if down else "ge_s", g, -3 if down else most)
        if early:
            f.heads.append(top)
        inner = []
        if d > 0 and f.room > 0 and self.p(.45):
            inner.append(self.block(f, d - 1))
        inner += self.stmts(f, r.choice((0, 1, 1, 2, 3)))
        inner += [self.leave(f) for _ in range(r.choice((0, 0, 1, 1, 2)))]
        r.shuffle(inner)
        if kind == "null" and self.p(.8):
            inner.append("(local.set $o (struct.get $S $next (local.get $o)))")
        if early:
            f.heads.pop()
        f.exits.pop()
        f.count.pop()
        f.bound = save
        init = "(local.set $%s %s)" % (i, first)
        lead = "" if self.p(.8) else self.set(f)
        parts = ["(br_if %s %s)" % (out, test), fuse]
        if early:
            parts += [step] + inner
        else:
            parts += inner + [step]
        if form < .8:
            s = "%s\n(block %s (loop %s\n%s\n(br %s)))" % (init, out, top, "\n".join([lead] + parts), top)
        else:                                   # tested at the bottom, entered by a test or not
            enter = "(br_if %s %s)" % (out, test) if self.p(.7) else ""
            back = "(br_if %s (i32.eqz %s))" % (top, test)
            body = parts[1:] if fuse or kind in ("len", "n", "const") else parts
            s = "%s\n(block %s %s (loop %s\n%s\n%s))" % (init, out, enter, top, "\n".join(body), back)
        return s

    # ---- functions

    def answer(self, f):
        h = "(i64.extend_i32_u (local.get $a))"
        for x in ("(i64.extend_i32_u (local.get $b))", "(i64.extend_i32_u (local.get $c))", "(local.get $w)",
                  "(i64.reinterpret_f64 (local.get $d))", "(call $id (local.get $o))",
                  "(call $len (local.get $x))") + (("(i64.extend_i32_u (local.get $i0))",) if "i0" in f.locals else ()):
            h = "(call $mix %s %s)" % (h, x)
        return h

    def function(self, idx):
        r = self.r
        f = Fn()
        f.bound = None
        f.room = r.choice((2, 3, 5, 7))
        for x in I32:
            f.locals[x] = "i32"
        f.locals.update(w="i64", d="f64", o="(ref null $S)", p="(ref null $S)", x="(ref null $W)", y="(ref null $W)",
                        z="(ref null $B)", q="(ref null $R)", t="(ref null $R)")
        body = self.block(f, 3)
        if f.room > 0 and self.p(.6):
            body += "\n" + self.block(f, 2)
        if self.eh and self.p(.5):
            body = self.handler_of(f, body)
        same = self.p(.25)
        end = self.answer(f)
        if self.p(.1):
            end = "(return_call $mix (global.get $g64) %s)" % end
        init = ["(local.set $o (global.get $o0))", "(local.set $p (global.get $o%d))" % (0 if same else 1),
                "(local.set $x (global.get $x0))", "(local.set $y (global.get $x%d))" % r.randint(0, 1),
                "(local.set $z (global.get $z0))", "(local.set $q (global.get $r0))",
                "(local.set $t (global.get $r%d))" % r.randint(0, 1),
                "(local.set $a (local.get $k))", "(local.set $b (i32.const %d))" % r.randint(0, 9)]
        if self.p(.3):
            init.append("(local.set $w (i64.extend_i32_s (local.get $k)))")
        return """  (func $f%d (param $n i32) (param $k i32) (result i64)
%s
%s
%s
%s)""" % (idx, " ".join("(local $%s %s)" % kv for kv in f.locals.items()), "\n".join(init), body, end)

    def part(self, idx):
        """a function small enough to be taken in where it is called"""
        r = self.r
        f = Fn()
        f.bound = None
        for x in I32:
            f.locals[x] = "i32"
        f.locals.update(w="i64", d="f64", o="(ref null $S)", p="(ref null $S)", x="(ref null $W)", y="(ref null $W)",
                        z="(ref null $B)", q="(ref null $R)", t="(ref null $R)")
        a, b = self.i32(f, 1), r.choice(("(local.get $k)", "(local.get $n)", self.k(True)))
        call = r.choice(("(call $may %s %s)", "(local.set $c (call $far %s %s))", "(local.set $c (call $far %s %s))",
                         "(local.set $b (call_indirect (type $f2) %s %s (i32.const 0)))")) % (a, b)
        loop = self.plain(f, 0) if self.p(.7) else self.loop(f, 0)
        body = [call, loop]
        if self.p(.3):
            body.insert(0, self.set(f))
        body += [self.set(f) for _ in range(r.choice((0, 1, 1, 2)))]
        init = [i for v, i in (("$o)", "(local.set $o (global.get $o0))"), ("$p)", "(local.set $p (global.get $o1))"),
                               ("$x)", "(local.set $x (global.get $x0))"), ("$y)", "(local.set $y (global.get $x%d))" % r.randint(0, 1)),
                               ("$z)", "(local.set $z (global.get $z0))"), ("$q)", "(local.set $q (global.get $r0))"),
                               ("$t)", "(local.set $t (global.get $r%d))" % r.randint(0, 1)))
                if "(local.get " + v in "".join(body)]
        end = "(i64.extend_i32_u (local.get $%s))" % r.choice(I32)
        if self.p(.6):
            end = "(i64.add (i64.mul (local.get $w) (i64.const 31)) (i64.extend_i32_s (i32.%s (local.get $a) %s)))" % (
                r.choice(("add", "xor", "mul")), self.k())
        return """  (func $part%d (param $n i32) (param $k i32) (result i64)
%s
%s
%s)""" % (idx, " ".join("(local $%s %s)" % kv for kv in f.locals.items()), "\n".join(init + body), end)

    def handler_of(self, f, body):
        """the whole of a function in a handler, with a throw behind it"""
        done, h = self.lab("done"), self.lab("h")
        t = self.throw(f)
        return """(block %s (block %s (try_table (catch_all %s)
%s
%s) (br %s))
%s
%s)""" % (done, h, h, body, t, done, self.note(f), self.set(f))

    def module(self):
        r = self.r
        self.nfn = r.randint(2, 4)
        n = r.choice((0, 1, 2, 3)) if self.eh else 0
        fns = [self.part(i) for i in range(n)]
        self.parts = n
        fns += [self.function(i) for i in range(self.nfn)]
        lens = [r.choice((5, 9, 16, 33, 40)) for _ in range(5)]
        end = "(ref.null $S)" if self.nulls else "(global.get $o0)"
        maybe = "(ref.null $W)" if self.nulls and self.p(.5) else "(global.get $x1)"
        out = ["""(module
  (type $W (array (mut i32))) (type $B (array (mut i8)))
  (rec (type $S (struct (field $n (mut i32)) (field $v (mut i32)) (field $next (mut (ref null $S)))
    (field $x (mut (ref null $W))) (field $m i32))))
  (type $R (array (mut (ref null $S))))
  (type $f2 (func (param i32 i32) (result i32)))
  (tag $t (param i32)) (tag $u (param i64)) (tag $r (param (ref null $S))) (tag $z)
%s  (global $g32 (mut i32) (i32.const 1)) (global $g64 (mut i64) (i64.const 2))
  (global $o0 (mut (ref null $S)) (ref.null $S)) (global $o1 (mut (ref null $S)) (ref.null $S))
  (global $x0 (mut (ref null $W)) (ref.null $W)) (global $x1 (mut (ref null $W)) (ref.null $W))
  (global $z0 (mut (ref null $B)) (ref.null $B))
  (global $r0 (mut (ref null $R)) (ref.null $R)) (global $r1 (mut (ref null $R)) (ref.null $R))
  (table $tab (export "tab") 2 2 funcref) (elem (i32.const 0) $far $near)
  (func $mix (param $h i64) (param $v i64) (result i64)
    (i64.mul (i64.xor (i64.rotl (local.get $h) (i64.const 5)) (local.get $v)) (i64.const 0x9e3779b97f4a7c15)))
  (func $id (param $o (ref null $S)) (result i64)
    (if (result i64) (ref.is_null (local.get $o)) (then (i64.const -1))
      (else (i64.add (i64.mul (i64.extend_i32_u (struct.get $S $n (local.get $o))) (i64.const 65537))
        (i64.extend_i32_u (struct.get $S $v (local.get $o)))))))
  (func $len (param $x (ref null $W)) (result i64)
    (if (result i64) (ref.is_null (local.get $x)) (then (i64.const -1)) (else (i64.extend_i32_u (array.len (local.get $x))))))
  (func $least (param $n i32) (param $x (ref null $W)) (param $y (ref null $W)) (param $z (ref null $B)) (result i32)
    (if (ref.is_null (local.get $x)) (then (return (i32.const 0))))
    (if (ref.is_null (local.get $y)) (then (return (i32.const 0))))
    (if (i32.gt_u (local.get $n) (array.len (local.get $x))) (then (local.set $n (array.len (local.get $x)))))
    (if (i32.gt_u (local.get $n) (array.len (local.get $y))) (then (local.set $n (array.len (local.get $y)))))
    (if (i32.gt_u (local.get $n) (array.len (local.get $z))) (then (local.set $n (array.len (local.get $z)))))
    (select (i32.sub (local.get $n) (i32.const 1)) (i32.const 0) (local.get $n)))
  (func $least_r (param $n i32) (param $q (ref null $R)) (param $t (ref null $R)) (result i32)
    (if (i32.gt_u (local.get $n) (array.len (local.get $q))) (then (local.set $n (array.len (local.get $q)))))
    (if (i32.gt_u (local.get $n) (array.len (local.get $t))) (then (local.set $n (array.len (local.get $t)))))
    (select (i32.sub (local.get $n) (i32.const 1)) (i32.const 0) (local.get $n)))
  (func $may (param $a i32) (param $b i32)
    (if (i32.eq (i32.and (local.get $a) (i32.const 7)) (i32.and (local.get $b) (i32.const 7))) (then (throw $t (local.get $a)))))
  (func $fin (param $h i64) (param $k i32) (result i64)
    (if (i64.eq (i64.and (local.get $h) (i64.const 7)) (i64.extend_i32_u (i32.and (local.get $k) (i32.const 7)))) (then
      (throw $u (local.get $h))))
    (i64.xor (local.get $h) (i64.const 0x55aa)))
  (func $far (type $f2) (param $a i32) (param $b i32) (result i32) (local $i i32) (local $s i32)
    (loop $l
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 31)) (i32.xor (local.get $a) (local.get $i))))
      (if (i32.eq (i32.and (local.get $s) (i32.const 15)) (i32.and (local.get $b) (i32.const 15))) (then
        (if (i32.and (local.get $s) (i32.const 16)) (then (throw $u (i64.extend_i32_s (local.get $s)))))
        (if (i32.and (local.get $s) (i32.const 32)) (then (throw $z)))
        (throw $t (local.get $s))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 3))))
    (global.set $g32 (local.get $s))
    (local.get $s))
  (func $near (type $f2) (param $a i32) (param $b i32) (result i32)
    (call $may (local.get $b) (local.get $a))
    (i32.mul (local.get $a) (i32.const 7)))""" % ("""  (type $cg (cont $f2)) (type $fv (func (result i32))) (type $cv (cont $fv))
  (type $ff (func (param i32 i32) (result i64))) (type $cf (cont $ff))
  (type $fl (func (result i64))) (type $cl (cont $fl)) (type $fa (func (param i32) (result i64))) (type $ca (cont $fa))
  (tag $y (param i32)) (tag $q (param i32) (result i32))
  (elem declare func $gen %s)
  (func $gen (type $f2) (param $a i32) (param $b i32) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (i32.and (local.get $a) (i32.const 7))))
      (suspend $y (i32.mul (local.get $i) (local.get $b)))
      (call $may (local.get $i) (local.get $b))
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 5)) (local.get $i)))
      (if (i32.eq (local.get $i) (i32.const 4)) (then (local.set $s (suspend $q (local.get $s)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
""" % " ".join("$f%d" % i for i in range(self.nfn)) if self.cont else "")]
        fill = """(local.set $i (i32.const 0)) (loop $l
      (array.set $%s (global.get $%s) (local.get $i) (i32.mul (i32.add (local.get $i) (i32.const %d)) (i32.const %d)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d))))"""
        out.append("""  (func $init (local $i i32) (local $o (ref null $S))
    (global.set $x0 (array.new_default $W (i32.const %d))) (global.set $x1 (array.new_default $W (i32.const %d)))
    (global.set $z0 (array.new_default $B (i32.const %d)))
    %s
    %s
    %s
    (global.set $o0 (struct.new $S (i32.const %d) (i32.const 5) (ref.null $S) (global.get $x0) (i32.const 3)))
    (global.set $o1 (struct.new $S (i32.const %d) (i32.const 77) %s %s (i32.const 2)))
    (local.set $o (struct.new $S (i32.const %d) (i32.const 9) (global.get $o1) (global.get $x1) (i32.const 11)))
    (struct.set $S $next (global.get $o0) (struct.new $S (i32.const 7) (i32.const -4) (local.get $o) (global.get $x0) (i32.const 1)))
    (global.set $r0 (array.new $R (global.get $o1) (i32.const %d))) (global.set $r1 (array.new $R (local.get $o) (i32.const %d)))
    (local.set $i (i32.const 0))
    (loop $l
      (array.set $R (global.get $r0) (local.get $i) (struct.new $S (local.get $i) (i32.const 8) (ref.null $S) (ref.null $W) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 3))) (i32.const %d)))))
  (start $init)""" % (lens[0], lens[1], lens[2], fill % ("W", "x0", 3, r.choice((1, 7, 40503)), lens[0]),
                      fill % ("W", "x1", 1, r.choice((1, 5, 65537)), lens[1]), fill % ("B", "z0", 0, 37, lens[2]),
                      r.choice((3, 12, 20, 31)), r.choice((0, 6, 13)), end, maybe, r.choice((1, 2, 30)),
                      lens[3], lens[4], lens[3]))
        hs = "\n    ".join("""(local.set $i (i32.const 0)) (loop $l
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get%s $%s (global.get $%s) (local.get $i)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d))))""" % (u, t, g, n)
                           for u, t, g, n in (("", "W", "x0", lens[0]), ("", "W", "x1", lens[1]), ("_u", "B", "z0", lens[2])))
        hs += "\n    " + "\n    ".join("""(local.set $i (i32.const 0)) (loop $l
      (local.set $h (call $mix (local.get $h) (call $id (array.get $R (global.get $%s) (local.get $i)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const %d))))""" % (g, n)
                                       for g, n in (("r0", lens[3]), ("r1", lens[4])))
        out.append("""  (func (export "state") (result i64) (local $i i32) (local $h i64) (local $o (ref null $S))
    (local.set $h (i64.add (global.get $g64) (i64.extend_i32_u (global.get $g32))))
    %s
    (local.set $o (global.get $o0)) (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (call $mix (local.get $h) (call $id (local.get $o))))
      (if (i32.eqz (ref.is_null (local.get $o))) (then
        (local.set $o (struct.get $S $next (local.get $o)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 5))))))
    (local.get $h))""" % hs)
        for i in range(self.nfn):               # what a function lets out is an answer, too
            call = "(return (call $f%d (local.get $n) (local.get $k)))" % i
            if self.cont:                       # in a continuation, which now and then is thrown into
                call = """(local.set $c (cont.bind $cf $cl (local.get $n) (local.get $k) (cont.new $cf (ref.func $f%d))))
      (loop $next
        (block $ask (result i32 (ref $ca))
          (block $yield (result i32 (ref $cl))
            (if (i32.eq (local.tee $m (i32.add (local.get $m) (i32.const 1))) (i32.and (local.get $k) (i32.const 15)))
              (then (return (resume_throw $cl $t (on $y $yield) (on $q $ask) (local.get $m) (local.get $c)))))
            (return (resume $cl (on $y $yield) (on $q $ask) (local.get $c))))
          (local.set $c) (local.set $v)
          (global.set $g64 (call $mix (global.get $g64) (i64.extend_i32_u (local.get $v))))
          (br $next))
        (local.set $a) (local.set $v)
        (local.set $c (cont.bind $ca $cl (i32.add (i32.mul (local.get $v) (i32.const 3)) (local.get $m)) (local.get $a)))
        (br $next))""" % i
            out.append("""  (func (export "e%d") (param $n i32) (param $k i32) (result i64)%s
    (block $z (block $r (result (ref null $S)) (block $u (result i64) (block $t (result i32)
      (try_table (catch $t $t) (catch $u $u) (catch $r $r) (catch $z $z) %s)
      (unreachable)) (return (i64.add (i64.extend_i32_u) (i64.const 1000)))) (return (i64.xor (i64.const 77))))
      (return (i64.add (call $id) (i64.const 3))))
    (i64.const 99))""" % (i, " (local $c (ref null $cl)) (local $a (ref null $ca)) (local $m i32) (local $v i32)" if self.cont else "",
                          call))
        return "\n".join(out + fns) + ")\n"


def make(seed, kind):
    """the module and the runs: each a list of calls (function, n, k)"""
    r = random.Random(seed)
    m = Module(r, kind)
    text = m.module()
    runs = []
    for _ in range(4):
        calls = []
        for _ in range(3):
            n = r.choice((0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 23, 33, 40))
            k = r.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 13, 31, 100, 255, 1 << 20, -1, -7, 0x7fffffff))
            order = list(range(m.nfn))
            r.shuffle(order)
            calls += [(e, n, k) for e in order]
        runs.append(calls)
    return text, runs


class Ways(fuzz_loops.Loops):
    name, option, families = "ways", "kind", ("ways", "eh", "cont")
    make = staticmethod(make)

    def against_wasmtime(self, text, runs, want, wast):
        if "(cont " not in text:                # which it has on few processors
            super().against_wasmtime(text, runs, want, wast)


if __name__ == "__main__":
    sys.exit(fuzzrun.main(Ways, __doc__))
