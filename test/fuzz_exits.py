"""Random loops that tests in their bodies leave, each level against -O0.

test/fuzz_loops.py makes loops of every kind, some of which leave early by
their counter.  Here nearly every one does, by tests of every form, and a third
of the functions have one that opt.c's vectorize_one takes: as many rounds in
vectors as every test lets pass, and the scalar loop from there.  What can go
wrong is the number of those rounds, and what is read past the loop by a way
that no longer goes through it.  A module is made of

  * a kind: whole numbers of every width in one memory or two, in GC arrays,
    or in both; references that are only moved; floats that are whole numbers,
    whose sums come to the same in any order;
  * two to four functions, each a loop, two of them one after the other, or
    one in another.  A loop counts in 32 or 64 bits, up or down, by one or by
    more, to an end tested at the top or the bottom; it sums, looks for the
    least and its place, stores, and leaves by up to a dozen tests;
  * tests of the loop's counter or of one beside it, or of a sum, a multiple,
    a difference of one, by every relation, either side first, taken or not
    taken, alone or in ands and ors; against a parameter, a number, a global,
    an array's length.  An array's accesses have most often a test each, as
    languages make them.  In some functions also what no number of rounds can
    be told of: a test of what was read or summed, a counter whose step only
    the caller knows, or that not every round counts on;
  * ways out: to the block past the loop's end, to another, to both where they
    meet, to the next round of the outer loop or its end, by a return, a trap
    or a throw to a handler here or in the caller.  Some of those blocks are
    led to from ahead of the loop as well, and most read the counters, the
    sums and what the last round read;
  * `state`, a hash of all there is in memory and arrays.

A function is called with numbers that end most of its tests about the round
its loop ends in, one before, one behind, before the first or never, counters
that wrap on the way, arrays that are short of an element, empty or null, and
addresses near the memory's end; `state` after each call.  What the calls
answer and the state must be what -O0 has, the state after a trap only with
-fexact-trap.  With --wasmtime, -O0 itself is held against wasmtime.

A failure prints its seed and leaves the module in --out; the same seed makes
the same module.  This is a soak tool like test/fuzz.py, not part of `make
check`.

Usage: fuzz_exits.py [--seed N] [--count N] [--jobs N] [--build DIR]
                     [--kind all|mem|mem2|arr|mix|ref|flt] [--out DIR] [--wasmtime]
"""
import random
import re
import subprocess
import sys

import fuzzrun
from fuzzrun import Wrong

PAGE = 65536
M32 = (1 << 32) - 1
TOP = 1 << 31

NEG = {"lt_u": "ge_u", "ge_u": "lt_u", "lt_s": "ge_s", "ge_s": "lt_s", "le_u": "gt_u", "gt_u": "le_u",
       "le_s": "gt_s", "gt_s": "le_s", "ne": "eq", "eq": "ne"}
MIRROR = {"lt_u": "gt_u", "gt_u": "lt_u", "lt_s": "gt_s", "gt_s": "lt_s", "le_u": "ge_u", "ge_u": "le_u",
          "le_s": "ge_s", "ge_s": "le_s", "ne": "ne", "eq": "eq"}

# element: (type of the value, bytes, load, store, array type, array get)
ELEMS = {
    "i8u": ("i32", 1, "i32.load8_u", "i32.store8", "b", "array.get_u"),
    "i8s": ("i32", 1, "i32.load8_s", "i32.store8", "b", "array.get_s"),
    "i16u": ("i32", 2, "i32.load16_u", "i32.store16", "h", "array.get_u"),
    "i16s": ("i32", 2, "i32.load16_s", "i32.store16", "h", "array.get_s"),
    "i32": ("i32", 4, "i32.load", "i32.store", "w", "array.get"),
    "i64": ("i64", 8, "i64.load", "i64.store", "l", "array.get"),
    "f32": ("f32", 4, "f32.load", "f32.store", "f", "array.get"),
    "f64": ("f64", 8, "f64.load", "f64.store", "d", "array.get"),
    "ref": ("ref", 8, None, None, "r", "array.get"),
}
BOX = "(ref null $box)"
ANY = ("i32",) * 7 + ("i8u", "i8u", "i8s", "i16u", "i16s", "i64", "i64", "f32", "f64")
# kind: the elements it may have, and its bases: p and q in memory, a and b arrays
KINDS = {"mem": (ANY, "pq"), "mem2": (ANY, "pq"), "arr": (ANY, "ab"), "mix": (ANY, "pqab"),
         "ref": (("ref",), "ab"), "flt": (("f32", "f32", "f64"), "ab")}
WEIGHTS = ("mem",) * 6 + ("arr",) * 4 + ("mix",) * 2 + ("mem2", "ref", "flt")

# passes a level may be run without, one to three at a time
OFF = ("fold dce cse licm branch thread nodesplit key-split mem bce strength inline reassoc "
       "rotate addroff memptr align split edge-tests ldcomb gloop "
       "loopclose cpool gssa small-loop-align barelide merge reach prune unroll ifconv mulwide "
       "cmp-sink test-chain way-split arr-bias").split()
# what -O3 adds that may take an address that wraps round for one that does
# not, or change a sum of floats that are not whole
O3 = "-O3 -fno-fma -fno-addr-nowrap"


def signed(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def const(t, v):
    return "(%s.const %d)" % (t, signed(v, 64 if t == "i64" else 32))


def get(name):
    return "(local.get $%s)" % name


def add(t, x, c):
    return "(%s.add %s %s)" % (t, x, const(t, c)) if c else x


class Loop:
    """What the tests, the accesses and the arguments have to know of a loop."""

    def __init__(self, rounds, step, start, ways):
        self.rounds = rounds            # the argument that says how many there are
        self.step, self.start = step, start     # start(args): what the counter begins with
        self.ways = ways
        self.beside = []                # counters beside its own: (name, type, step, start)
        self.steps = {}                 # and what counts each on
        self.bounds = []                # parameters it is tested against
        self.ahead = []                 # text to stand before it
        self.lanes = 1                  # elements a round takes
        self.scale = {}                 # base -> 2 where only every other element is used
        self.touch = {}                 # base -> the offsets from the counter that are used


class Fn:
    def __init__(self, r, number, kind):
        self.r, self.number, self.kind = r, number, kind
        self.p = p = lambda q: r.random() < q
        elems, self.bases = KINDS[kind]
        self.elem = r.choice(elems)
        self.vt, self.size = ELEMS[self.elem][:2]
        self.isf = self.vt[0] == "f"
        self.t = "i64" if p(.2) else "i32"          # the counter's type
        self.bits = 64 if self.t == "i64" else 32
        self.down = p(.25)
        self.plain = p(.72)             # nothing the vectoriser is known to refuse
        self.counts = kind == "mem" and p(.06)      # only counts: no memory at all
        self.ptr = "p" in self.bases and "a" not in self.bases and not self.counts and p(.2)
        self.shifted = "a" in self.bases and p(.3)  # the arrays are entered at i + o
        self.shape = r.choice(("nest",) * 4 + ("two",) * 3 + ("one",) * 11)
        self.throws = False
        self.params, self.locals = [], {}
        self.made = {}                  # prefix -> how many names it has given
        self.live = []                  # locals worth reading past the loop: (name, type)
        self.loops = []
        self.text = self.build()

    def new(self, prefix, t=None):
        k = self.made[prefix] = self.made.get(prefix, -1) + 1
        if t:
            self.locals[prefix + str(k)] = t
        return prefix + str(k)

    def param(self, name, t, make):
        """a parameter, and what makes its argument from those before it"""
        self.params.append((name, t, make))
        return get(name)

    # ---- the tests
    def counter(self, L):
        r = self.r
        if L.beside and self.p(.3):
            return r.choice(L.beside)
        if self.p(.86):
            return "i", self.t, L.step, L.start
        name = self.new("j")
        t = r.choice((self.t, self.t, "i32", "i64"))
        step = r.choice((1, 1, 2, 4, 8, -1, -1, -2, -4, 1 << 20) + (() if self.plain else (3, 1 << 21)))
        self.param(name, t, lambda a: r.choice((0, 0, 1, -1, 5, 100, -20, TOP - 20, TOP, 40 - TOP, 2 * TOP - 8, 2 * TOP)))
        by = const(t, step)
        if not self.plain and self.p(.2):       # a step that only the caller knows, or none
            by = self.param(self.new("k"), t, lambda a: r.choice((step, step, 1, 0, -1)))
        L.steps[name] = "(local.set $%s (%s.add %s %s))" % (name, t, get(name), by)
        L.beside.append((name, t, step, lambda a: a[name]))
        return L.beside[-1]

    def of(self, name, t):
        """something made of a counter: its text, its type, and what it is
        where the counter is v and the arguments are a"""
        r, x, val = self.r, get(name), lambda v, a: v
        if t == "i64" and self.p(.35):
            x, t = "(i32.wrap_i64 %s)" % x, "i32"
        elif t == "i32" and not self.plain and self.p(.1):
            if self.p(.5):
                x, val = "(i64.extend_i32_s %s)" % x, lambda v, a: signed(v, 32)
            else:
                x, val = "(i64.extend_i32_u %s)" % x, lambda v, a: v & M32
            t = "i64"
        w = r.random()
        if w < .5:
            return x, t, val
        if w < .62:
            k = r.choice((1, 2, 3, 4, 7, -1, -2, -4, 100, -100))
            return add(t, x, k), t, lambda v, a: val(v, a) + k
        if w < .68:
            k = r.choice((1, 2, 3) if self.plain else (1, 2, 3, 31 if t == "i32" else 63))
            return "(%s.shl %s %s)" % (t, x, const(t, k)), t, lambda v, a: val(v, a) << k
        if w < .76:
            m = r.choice((2, 4, 8, -1, -2, -4) + (() if self.plain else (3, 5, 1 << 30)))
            k = r.choice((0, 0, 1, 2, -1, 7))
            y = "(%s.mul %s %s)" % ((t, x, const(t, m)) if self.p(.7) else (t, const(t, m), x))
            return add(t, y, k), t, lambda v, a: val(v, a) * m + k
        if w < .92:
            z = self.new("z")
            self.param(z, t, lambda a: r.choice((0, 1, 5, -9, 100, a["rounds"], TOP, TOP - 1, 9 - TOP, -30, r.randrange(1 << 32))))
            if w < .82:
                return "(%s.sub %s %s)" % (t, get(z), x), t, lambda v, a: a[z] - val(v, a)
            k = r.choice((0, 0, 1, -3))
            y = "(%s.add %s %s)" % ((t, x, get(z)) if self.p(.5) else (t, get(z), x))
            return add(t, y, k), t, lambda v, a: val(v, a) + a[z] + k
        k = r.choice((0, 5, 64))
        return "(%s.sub %s %s)" % (t, const(t, k), x), t, lambda v, a: k - val(v, a)

    def one(self, L):
        """a comparison that loop L goes on with"""
        r = self.r
        data = [(s, t) for s, t in self.locals.items() if t in ("i32", "i64") and re.fullmatch(r"[xs]\d+", s)]
        if not self.plain and data and self.p(.06):     # of what it reads or sums, which no number of rounds says
            s, t = r.choice(data)
            return "(%s.%s %s %s)" % (t, r.choice(("ne", "lt_s", "gt_s", "ge_u")), get(s), const(t, r.choice((0, 1, 7, 1000, -1000, -TOP, 0x10000))))
        name, ct, step, start = self.counter(L)
        x, t, val = self.of(name, ct)
        half = 1 << (63 if t == "i64" else 31)
        rel = r.choice(tuple(NEG) + ("lt_u", "lt_s", "ge_s", "ne")) if self.p(.5) else r.choice(
            ("ge_s", "ge_u", "gt_s", "ne") if L.step < 0 else ("lt_s", "lt_u", "le_s", "ne"))
        if self.plain and rel == "eq":
            rel = "ne"

        def soon(a):
            """a number that x comes to about some round"""
            w, k = r.random(), a[L.rounds]
            if w < .8:
                rd = r.choice((0, 1, 2, 3, 4, 7, 8, 15, 16, 17, 31, 32, 33, k - 2, k - 1, k - 1, k, k, k, k + 1, k + 5, k + 30,
                               k // 2, r.randrange(k + 2), -1))
                return val(start(a) + rd * step, a) + r.choice((0, 0, 0, 0, 1, -1, 2, -2))
            if w < .9:
                return r.choice((0, 1, -1, half, half - 1, -2, 2, 1 - half))
            return val(start(a), a) + r.choice((1000, 100000, -1000, 1 << 30, -(1 << 30)))

        w = r.random()
        if "a" in self.bases and t == "i32" and w < .5:
            y = "(array.len %s)" % get(r.choice("ab"))
            if self.p(.12):
                self.locals["len"] = "i32"
                L.ahead.append("(local.set $len %s)" % y)
                y = get("len")
        elif w < .85:
            bound = self.new("y")
            y = self.param(bound, t, soon)
            L.bounds.append((bound, t))
            if self.p(.08):
                L.ahead.append("(global.set $y_%s %s)" % (t, y))
                y = "(global.get $y_%s)" % t
            elif self.p(.08):
                y = "(%s.add %s %s)" % (t, y, const(t, r.randrange(2)))
        else:
            y = const(t, r.choice((0, 0, 0, 1, 2, 3, 4, 7, 8, 15, 16, 17, 33, 64, 65, -1, -2, -TOP, TOP - 1, M32)))
        return "(%s.%s %s %s)" % ((t, MIRROR[rel], y, x) if self.p(.35) else (t, rel, x, y))

    def stay(self, L):
        """a test that loop L goes on with"""
        w, x = self.r.random(), self.one(L)
        no = lambda s: "(i32.eqz %s)" % s
        if w < .7:
            return x
        y = self.one(L)
        if w < .82:
            return "(i32.and %s %s)" % (x, y)
        if w < .9:
            return no("(i32.or %s %s)" % (no(x), no(y)))
        if w < .93 or self.plain:
            return "(i32.and %s (i32.and %s %s))" % (x, y, self.one(L))
        return self.r.choice(("(if (result i32) %s (then %s) (else (i32.const 0)))", "(select %s (i32.const 0) %s)", "(i32.or %s %s)")) % (x, y)

    def leave(self, L, test):
        """out of loop L unless the test holds"""
        r, no = self.r, "(i32.eqz %s)" % test
        m = re.match(r"\((i32|i64)\.(\w+) ", test)
        if m and m.group(2) in NEG and self.p(.6):
            no = "(%s.%s %s" % (m.group(1), NEG[m.group(2)], test[m.end():])
        elif test.startswith("(i32.eqz ") and self.p(.7):
            no = test[9:-1]
        to = r.choice(L.ways)
        note = ""
        if self.p(.15):                 # which way it was, for whoever reads it
            self.locals["w"] = "i32"
            note = "(local.set $w (i32.const %d)) " % r.randrange(1, 9)
        if to == "trap":
            go = "(unreachable)"
        elif to == "throw":
            self.throws = True
            go = "(throw $out %s)" % self.reads(.7)
        elif to == "return":
            go = "(return %s)" % self.reads(.8)
        else:
            go = "(br $%s)" % to
            if not note and self.p(.6):
                return "(br_if $%s %s)" % (to, no)
            if not note and self.p(.15):
                on = self.new("on")
                return "(block $%s (br_table $%s $%s %s))" % ((on, to, on, test) if self.p(.5) else (on, on, to, no))
        if self.p(.25):
            on = self.new("on")
            return "(block $%s (br_if $%s %s) %s%s)" % (on, on, test, note, go)
        return "(if %s (then %s%s))" % (no, note, go)

    def reads(self, some):
        """an i64 made of a number and, more often than not, of what the loops
        have left"""
        h = const("i64", self.r.randrange(1, 1000))
        if self.p(.3):                  # a number that the loop most likely has too
            h = "(call $mix %s (i64.extend_i32_u (i32.xor (local.get $n) (i32.const %d))))" % (
                h, self.r.choice((1, 2, 3, 4, 5, 7, 100, 100, -1, 8, -4)))
        for name, t in self.live if self.p(some) else ():
            if self.p(.5):
                h = "(call $mix %s %s)" % (h, {"i64": "%s", "i32": "(i64.extend_i32_u %s)", "ref": "(call $hr %s)", "f64": "(call $hf %s)",
                                               "f32": "(call $hf (f64.promote_f32 %s))"}[t] % get(name))
        return h

    # ---- the elements: number i * scale + c of a base
    def index(self, L, base, c):
        i = "(i32.wrap_i64 %s)" % get("i") if self.t == "i64" else get("i")
        if L.scale.get(base):
            i = "(i32.mul %s (i32.const 2))" % i if self.p(.5) else "(i32.shl %s (i32.const 1))" % i
        i = add("i32", i, c)
        return "(i32.add %s %s)" % (i, get("o")) if self.shifted else i

    def at(self, L, base, c):
        L.touch.setdefault(base, set()).add(c)
        if base in "ab":
            return "%s %s" % (get(base), self.index(L, base, c))
        off = 0
        if c >= 0 and self.p(.5):
            off, c = c * self.size, 0
        i, t = get("i"), self.t
        if t == "i64" and self.p(.5):
            i, t = "(i32.wrap_i64 %s)" % i, "i32"
        if L.scale.get(base):
            i = "(%s.mul %s %s)" % (t, i, const(t, 2)) if self.p(.5) else "(%s.shl %s %s)" % (t, i, const(t, 1))
        i = add(t, i, c * self.size if self.ptr else c)
        if not self.ptr and self.size > 1:
            i = "(%s.shl %s %s)" % (t, i, const(t, self.size.bit_length() - 1))
        if t == "i64":
            i = "(i32.wrap_i64 %s)" % i
        return "%s%s(i32.add %s %s)" % ("$m1 " if base == "q" and self.kind == "mem2" else "", "offset=%d " % off if off else "",
                                        *((get(base), i) if self.p(.7) else (i, get(base))))

    def load(self, L, base, c):
        _, _, ld, _, arr, get_ = ELEMS[self.elem]
        return "(%s $%s %s)" % (get_, arr, self.at(L, base, c)) if base in "ab" else "(%s %s)" % (ld, self.at(L, base, c))

    def store(self, L, base, c, v):
        _, _, _, st, arr, _ = ELEMS[self.elem]
        return "(array.set $%s %s %s)" % (arr, self.at(L, base, c), v) if base in "ab" else "(%s %s %s)" % (st, self.at(L, base, c), v)

    def expr(self, L, xs, depth):
        r, t = self.r, self.vt
        if not depth or self.p(.35):
            w = r.random()
            if w < .75 and xs:
                return r.choice(xs)
            if w >= .9 and self.size >= 4 and t == self.t and L.lanes == 1:
                return get("i")
            return "(%s.const %d)" % (t, r.choice((0, 1, 2, 3, 5, 7, 100, -1)))
        a, b = self.expr(L, xs, depth - 1), self.expr(L, xs, depth - 1)
        if not self.plain and not self.isf and self.p(.2):
            return "(select %s %s (%s.%s %s (%s.const 9)))" % (a, b, t, r.choice(("lt_s", "gt_u", "eq", "ne")), a, t)
        op = r.choice(("add", "sub", "mul", "min") if self.isf else ("add", "add", "xor", "sub", "and", "or", "mul", "shl"))
        if op == "shl":
            return "(%s.shl %s (%s.const %d))" % (t, a, t, r.randrange(4))
        return "(%s.%s %s %s)" % (t, "add" if op == "mul" and t == "i64" else op, a, b)

    # ---- a loop
    def sums(self, L, xs, goes_on):
        """what a round adds to or looks for; xs, what each of its lanes read"""
        r, p, out = self.r, self.p, []
        if self.vt == "i32" and self.size == 2 and xs[0] and L.lanes == 1 and p(.25):
            s = self.new("s", "i32")    # a dot product
            self.live.append((s, "i32"))
            return ["(local.set $%s (i32.add %s (i32.mul %s %s)))" % (s, get(s), xs[0][0], xs[0][-1])]
        if self.elem == "i32" and xs[0] and L.lanes == 1 and p(.1):
            s, w = self.new("s", "i32"), self.new("s", "i32")       # the least, and its place
            self.live += [(s, "i32"), (w, "i32")]
            self.locals["c"] = "i32"
            i = get("i") if self.t == "i32" else "(i32.wrap_i64 %s)" % get("i")
            return ["(local.set $c (i32.%s %s %s))" % (r.choice(("lt_s", "gt_s", "lt_u", "ge_s")), xs[0][0], get(s)),
                    "(local.set $%s (select %s %s (local.get $c)))" % (s, xs[0][0], get(s)),
                    "(local.set $%s (select %s %s (local.get $c)))" % (w, i, get(w))]
        if self.vt == "ref" or not (xs[0] or self.counts) or self.isf and self.kind != "flt" and p(.8):
            return out
        for _ in range(r.choice((1, 1, 2) if self.counts or self.kind == "flt" else (0, 1, 1, 1, 2))):
            old = [s for s, t in self.live if s[0] == "s" and t == self.vt]
            if goes_on and old and p(.6):
                s, t = r.choice(old), self.vt
                if any("$%s " % s in x for x in out):
                    continue
            else:
                t = "i64" if self.vt == "i32" and not self.counts and p(.15) else self.vt
                s = self.new("s", t)
                self.live.append((s, t))
            w, order = r.random(), r.choice(("lt_s", "gt_s", "lt_u", "gt_u"))
            for l in range(L.lanes):
                v = xs[l][0] if xs[l] else "(%s.const 2)" % t if self.isf else self.count(t)
                if not self.isf and xs[l] and p(.5):
                    v = self.expr(L, xs[l], 1)
                if t != self.vt:
                    v = "(i64.extend_i32_%s %s)" % (r.choice("su"), v)
                if self.isf:
                    v = "(%s.%s %s %s)" % (t, ("add", "sub", "min", "max")[int(w * 4)] if self.kind == "flt" else "min", get(s), v)
                elif w < .6 or t == "i64" and w >= .8:
                    v = "(%s.add %s %s)" % (t, get(s), v)
                elif w < .8:
                    v = "(%s.%s %s %s)" % (t, "or" if w < .65 else "and" if w < .7 else "xor", get(s), v)
                else:
                    self.locals["m"] = "i32"
                    out.append("(local.set $m %s)" % v)
                    v = "(select (local.get $m) %s (i32.%s (local.get $m) %s))" % (get(s), order, get(s))
                out.append("(local.set $%s %s)" % (s, v))
        return out

    def count(self, t):
        i = get("i")
        if t != self.t:
            i = "(i32.wrap_i64 %s)" % i if t == "i32" else "(i64.extend_i32_s %s)" % i
        return "(%s.and %s (%s.const 7))" % (t, i, t)

    def work(self, L, second):
        """what a round does beside its tests"""
        r, p = self.r, self.p
        xs, body = [[] for _ in range(L.lanes)], []
        n = 0 if self.counts else r.choice((1, 1, 1, 2, 2, 0))
        if self.kind == "flt" or L.scale:
            n = max(n, len(L.scale) + 1)
        reads = r.choice((self.bases, self.bases[0] + self.bases[-1], self.bases[0], self.bases[0]))
        for k in range(n):
            base, c = r.choice(reads), r.choice((0,) * 8 + (1, 1, -1, 2))
            if L.scale:
                base, c = next(iter(L.scale)), k
            for l in range(L.lanes):
                x = self.new("x", BOX if self.vt == "ref" else self.vt)
                body.append("(local.set $%s %s)" % (x, self.load(L, base, c + l)))
                xs[l].append(get(x))
                if p(.03 if self.plain else .12):
                    self.live.append((x, self.vt))
        last = []
        if not self.plain and xs[0] and L.lanes == 1 and p(.15):       # what the round before read
            self.locals["last"] = BOX if self.vt == "ref" else self.vt
            self.live.append(("last", self.vt))
            last = ["(local.set $last %s)" % xs[0][0]]
            xs[0].insert(r.randrange(2), get("last"))
        sums = self.sums(L, xs, second)
        body += sums
        if self.counts or self.kind == "flt":
            return body + last
        for _ in range(r.choice((0, 1, 1, 1, 2)) if sums else 1 if self.vt == "ref" else r.choice((1, 1, 2))):
            base = r.choice({"pq": "qqp", "ab": "bba", "pqab": "qbqpba"}[self.bases])
            c = r.choice((0,) * 8 + (1, -1, 16 if base in "pq" else 2))
            stores = []
            for l in range(L.lanes):
                if self.vt == "ref":
                    v = xs[l][0] if xs[l] else r.choice(("(ref.null $box)", "(global.get $some)"))
                else:
                    v = self.expr(L, xs[l], 2)
                stores.append(self.store(L, base, c + l, v))
            if xs[0] and L.lanes == 1 and not self.isf and self.vt != "ref" and p(.12):
                stores = ["(if (%s.%s %s (%s.const 5)) (then %s))" % (self.vt, r.choice(("lt_s", "gt_u", "ne")), xs[0][0], self.vt, stores[0])]
            body += stores
        return body + last

    def bounds_checks(self, L):
        """a test for each element of an array that the round comes to"""
        out = []
        for base in "ab":
            for c in sorted(L.touch.get(base, ())):
                i, n, w = self.index(L, base, c), "(array.len %s)" % get(base), self.r.random()
                if w < .6:
                    out.append(self.leave(L, "(i32.lt_u %s %s)" % (i, n)))
                elif w < .8:
                    out.append(self.leave(L, "(i32.eqz (i32.or (i32.lt_s %s (i32.const 0)) (i32.ge_s %s %s)))" % (i, i, n)))
                elif w < .9:
                    out += [self.leave(L, "(i32.ge_s %s (i32.const 0))" % i), self.leave(L, "(i32.lt_s %s %s)" % (i, n))]
                else:
                    out.append(self.leave(L, "(i32.gt_u %s %s)" % (n, i)))
        return out

    def loop(self, ways, second=False):
        """a loop that goes on to the block `done` past its end; the second goes
        on from where the first came to"""
        r, p, t = self.r, self.p, self.t
        unit = self.size if self.ptr else 1
        if second:
            by, lanes = self.by, self.loops[0].lanes
        else:
            lanes = 1 if self.counts or p(.85) else r.choice((2, 2, 4, 3))
            by = unit * lanes * (r.choice((2, 4) if self.plain else (2, 4, 3)) if not self.ptr and p(.07) else 1)
            self.by = by
        first, d = (lambda a: a["i"]), -by if self.down else by
        L = Loop("rounds2" if second else "rounds", d, (lambda a: first(a) + a["rounds"] * d) if second else first, ways)
        L.lanes = lanes
        if lanes == 1 and not self.counts and self.vt != "ref" and p(.1):
            L.scale[r.choice(self.bases)] = 2
        top = p(.6 if second else .45)
        rel = r.choice(("ne", "lt_s", "lt_s", "lt_s", "lt_u", "lt_u", "le_s", "le_u"))
        rel = MIRROR["lt_s" if top and rel == "ne" and p(.5) else rel] if self.down else rel
        fixed = r.choice((8, 16, 17, 24, 31, 32, 33, 40, 48, 64, 65)) if self.from_ is not None and self.shape != "nest" and not second and p(.2) else None

        def end(a):
            e, way = L.start(a) + a[L.rounds] * d, 1 if d > 0 else -1
            if rel != "ne":             # any number the last round does not come to
                e -= d if "e" in rel else 0
                e += (1 if "e" in rel else -1) * way * r.choice((0, 0, r.randrange(by)))
                if fixed is None and r.random() < .03:
                    e = r.choice((0, 1, -1, 1 << (self.bits - 1), (1 << (self.bits - 1)) - 1))
            return e

        if fixed:
            self.fixed = fixed
            e = const(t, end({"rounds": fixed, "i": self.from_}))
        else:
            e = self.param("e2" if second else "e", t, end)

        body = self.work(L, second)
        n = r.choice((0, 1, 1, 2)) if second else r.choice((1, 1, 1, 2, 2, 3, 3, 5))
        checks = []
        if "a" in self.bases and p(.75):
            checks, n = self.bounds_checks(L), max(0, n - r.choice((1, 1, 2, 2)))
        said = []
        for _ in range(n):              # (now and then one that was there already)
            said.append(r.choice(said) if said and p(.1) else self.stay(L))
            body.insert(r.randrange(len(body) + 1) if p(.6) else 0, self.leave(L, said[-1]))
        body = checks + body
        step = "(local.set $i (%s.%s %s %s))" % ((t, "sub", get("i"), const(t, by)) if self.down and p(.5) else (t, "add", get("i"), const(t, d)))
        # a test of the next value, in some
        late = self.leave(L, self.stay(L)) if p(.12) else ""
        beside = [L.steps[j] for j, _, _, _ in L.beside]
        if beside and not self.plain and p(.2):         # not in every round
            beside[0] = "(if (i32.and %s (i32.const 3)) (then %s))" % (get("i") if t == "i32" else "(i32.wrap_i64 %s)" % get("i"), beside[0])
        body += [step, late] + beside if late or p(.3) else beside + [step]
        self.live += [(j, jt) for j, jt, _, _ in L.beside if p(.4)]
        go_on = "(%s.%s %s %s)" % ((t, MIRROR[rel], e, get("i")) if p(.2) else (t, rel, get("i"), e))
        body = ["(br_if $done (i32.eqz %s))" % go_on] + body + ["(br $l)"] if top else body + ["(br_if $l %s)" % go_on]
        if p(.12):                      # another way into what is past the loop
            to = r.choice([w for w in ways if w in ("side", "done", "row", "all")])
            L.ahead.append("(br_if $%s (i32.eq (local.get $n) (i32.const %d)))" % (to, r.choice((16, 33, 40))))
        if p(.2):                       # a call beside it that may throw
            self.throws = True
            L.ahead.append("(call $maybe (local.get $n))")
        self.loops.append(L)
        return "\n        ".join(L.ahead + ["(loop $l"] + [x for x in body if x]) + ")"

    # ---- the function around them
    def build(self):
        r, p = self.r, self.p
        self.from_ = r.choice((0, 0, 0, 0, 1, 3, 5)) if p(.45) else None    # the counter's start, where it is a constant
        self.fixed = None               # and so many rounds, where they are
        self.param("n", "i32", lambda a: a["rounds"])
        self.param("i", self.t, self.first)
        self.live.append(("i", self.t))
        if self.shifted:
            self.param("o", "i32", lambda a: r.choice((0, 0, 0, 1, 2, -1)) - min(self.extent(a, b)[0] for b in "ab"))
        for b in self.bases:
            if b in "pq":
                self.param(b, "i32", lambda a, b=b: self.place(a, b))
        self.locals["h"] = "i64"
        mix = lambda some, often: "(local.set $h (call $mix (local.get $h) %s))" % self.reads(some) if p(often) else ""
        text = {"nest": self.nest, "two": self.two, "one": self.alone}[self.shape](mix)
        if self.throws and p(.6):       # a handler of its own
            text = "(block $caught (result i64) (try_table (result i64) (catch $out $caught)\n    %s))" % text
            if p(.5):
                text = "(drop %s) %s" % (text, self.reads(.7))
        arr = ELEMS[self.elem][4]
        start = ["(local.set $i %s)" % const(self.t, self.from_)] if self.from_ is not None else []
        if "a" in self.bases:
            self.locals["a"] = self.locals["b"] = "(ref null $%s)" % arr
            start.append("(local.set $a (global.get $a_%s)) (local.set $b (global.get $b_%s))" % (arr, arr))
        for s, t in self.locals.items():
            if re.fullmatch(r"s\d+", s) and p(.5):
                start.append("(local.set $%s (%s.const %d))" % (s, t, r.choice((1, 7, -1, 100))))
        ps = " ".join("(param $%s %s)" % x[:2] for x in self.params)
        call = "(call $f%d %s)" % (self.number, " ".join(get(x[0]) for x in self.params))
        if self.throws or p(.3):
            call = "(block $c (result i64) (try_table (result i64) (catch $out $c) %s))" % call
        if "a" in self.bases:
            call = "(call $arrays_%s (local.get $la) (local.get $lb)) %s" % (arr, call)
        return "  (func $f%d %s (result i64)\n    %s\n    %s\n    %s)\n  (func (export \"e%d\") %s (result i64) %s)" % (
            self.number, ps, " ".join("(local $%s %s)" % x for x in self.locals.items()), "\n    ".join(start), text,
            self.number, ps + (" (param $la i32) (param $lb i32)" if "a" in self.bases else ""), call)

    def alone(self, mix):
        """the loop, and what is past its end and past `side`: apart, meeting, or
        meeting only further on"""
        p, loop, w = self.p, self.loop(("side",) * 4 + ("done",) * 2 + ("return",) * 2 + ("throw", "trap")), self.r.random()
        if w < .45:
            past, last = "(return %s)" % self.reads(.85), self.reads(.7)
        else:
            past, last = mix(.6, .6), "(call $mix (local.get $h) %s)" % self.reads(.8)
        if w >= .75:
            past += ("\n      (if (i32.and (local.get $n) (i32.const 1)) (then (global.set $g (i32.add (global.get $g) (i32.const 1)))))"
                     "\n      (if (i32.and (local.get $n) (i32.const 2)) (then %s))\n      (br $end)" % mix(.6, 1))
            return "(block $end (block $side (block $done\n        %s)\n      %s)\n      %s)\n    %s" % (loop, past, mix(.4, .5), last)
        return "(block $side (block $done\n        %s)\n      %s)\n    %s" % (loop, past, last)

    def two(self, mix):
        one = self.loop(("side",) * 4 + ("done",) * 2 + ("return",) * 2 + ("throw", "trap"))
        between = mix(.6, .4)
        other = self.loop(("side",) * 3 + ("done",) * 2 + ("end",) * 2 + ("return", "throw", "trap"), True)
        return "(block $end (block $side (block $done\n        %s)\n      %s\n      (block $done\n        %s)\n      %s)\n      %s)\n    (call $mix (local.get $h) %s)" % (
            one, between, other, "(br $end)" if self.p(.5) else "", mix(.4, .6), self.reads(.8))

    def nest(self, mix):
        r, p = self.r, self.p
        loop, L = self.loop(("side",) * 4 + ("done",) * 2 + ("return",) * 2 + ("throw", "trap") + ("row",) * 5 + ("all",) * 3 + ("rows",) * 2), self.loops[0]
        self.locals["r"] = "i32"
        kept = [("i", self.t)] + [(j, t) for j, t, _, _ in L.beside]
        for x, t in kept:
            self.locals[x + "_"] = t
        again = ["(local.set $%s (local.get $%s_))" % (x, x) for x, _ in kept if x == "i" or p(.8)]
        again += ["(local.set $%s (%s.const 0))" % (s, t) for s, t in self.live if s[0] == "s" and p(.4)]
        if "q" in self.bases and not self.counts and p(.5):
            again.append("(local.set $q (i32.add (local.get $q) (i32.const %d)))" % self.size)
        if L.bounds and p(.6):
            y, t = r.choice(L.bounds)
            again.append("(local.set $%s (%s.sub (local.get $%s) (%s.const 1)))" % (y, t, y, t))
        return """%s
    (block $all (block $side
      (loop $rows
        (br_if $all (i32.ge_s (local.get $r) (i32.const %d)))
        (local.set $r (i32.add (local.get $r) (i32.const 1)))
        %s
        (block $row (block $done
        %s)
        %s)
        %s
        (br $rows)))
      %s)
    (call $mix (local.get $h) %s)""" % (" ".join("(local.set $%s_ (local.get $%s))" % (x, x) for x, _ in kept), r.choice((2, 3, 5)), "\n        ".join(again),
                                          loop, mix(.6, .5), mix(.6, .7), mix(.5, .9), self.reads(.7))

    # ---- the arguments
    def first(self, a):
        """the counter's first value"""
        r, k, by = self.r, a["rounds"], self.by
        if self.from_ is not None:
            return self.from_
        if "a" in self.bases and not self.shifted:
            return (k - 1) * by + r.choice((0, 0, 0, 1, -1)) if self.down else r.choice((0, 0, 0, 0, 0, 1, 2, -1, -3))
        i = r.choice((0, 0, 0, 1, 3, 5, 9, 100, -1, -5, -30, -k * by, TOP - 30, TOP - 5, TOP, 7 - TOP, 1 << 20, (k - 1) * by, (k - 1) * by, k * by))
        if self.bits == 64 and r.random() < .2:
            i += r.choice((1 << 32, 1 << 40, (1 << 63) - 30, -(1 << 33), (1 << 32) - 20))
        return i

    def extent(self, a, base):
        """the elements of base that the loops come to, [lowest, highest + 1)"""
        ends = []
        for L in self.loops:
            for c in L.touch.get(base, ()):
                for k in (0, max(1, a[L.rounds]) - 1):
                    i = L.start(a) + k * L.step
                    ends.append((i // self.size if self.ptr and base in "pq" else i) * L.scale.get(base, 1) + c)
        return (min(ends), max(ends) + 1) if ends else (0, 1)

    def place(self, a, base):
        """where p or q points to, for the loops to have a half of the memory
        each, to come to the other's elements, or to the memory's end"""
        r = self.r
        if self.counts:
            return 0
        lo, hi = self.extent(a, base)
        x = {"p": 1024, "q": 32768}[base] + r.choice((0, 0, 0, self.size, 64, 3, 1))
        if base == "q" and self.kind != "mem2" and r.random() < .25:
            x = a["p"] + self.extent(a, "p")[0] * self.size + self.size * r.choice((0, 0, 1, -1, 2, 4, -4, 16, 40, -40))
        if r.random() < .12:
            k = hi - lo
            x = PAGE - self.size * max(1, r.choice((k, k, k + 1, k - 1, k // 2, k + 2, r.randrange(1, k + 3))))
        return x - lo * self.size

    def args(self):
        r = self.r
        rounds = lambda: r.choice((1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 20, 31, 32, 33, 34, 40, 63, 64, 65, 66, 70, 71))
        a = {"rounds": self.fixed or rounds(), "rounds2": rounds()}
        if not self.fixed and r.random() < .3 and self.size == 1:
            a["rounds"] = r.randrange(60, 200)
        if not self.fixed and r.random() < .04:
            a["rounds"] = 0
        for name, _, make in self.params:
            a[name] = make(a)
        out = [signed(a[name], 64 if t == "i64" else 32) for name, t, _ in self.params]
        if "a" in self.bases:
            def length(base):
                n = self.extent(a, base)[1] + a.get("o", 0)
                n = n if 0 <= n <= 1000 else r.randrange(80)
                n += r.choice((0, 0, 0, 0, 1, 2, 5, -1, -2, -5, -17, -33, -(n // 2), 20, 400))
                return r.choice((-1, 0)) if r.random() < .06 else max(-1, min(600, n))      # (-1: none)
            la, lb = length("a"), length("b")
            out += [la, -2 if r.random() < .15 else lb]         # (-2: the first again)
        return out


HEAD = """(module
  (type $box (struct (field i32)))
  (type $b (array (mut i8))) (type $h (array (mut i16))) (type $w (array (mut i32))) (type $l (array (mut i64)))
  (type $f (array (mut f32))) (type $d (array (mut f64))) (type $r (array (mut (ref null $box))))
  (tag $out (param i64))
  (global $g (mut i32) (i32.const 0)) (global $y_i32 (mut i32) (i32.const 0)) (global $y_i64 (mut i64) (i64.const 0))
  (global $some (mut (ref null $box)) (struct.new $box (i32.const 4242)))
  (memory 1 1)%s
  (table%s 1 funcref) (elem (i32.const 0) $thrower)
  (func $thrower (param $n i32) (if (i32.eq (i32.and (local.get $n) (i32.const 15)) (i32.const 1)) (then (throw $out (i64.const 99)))))
  (func $maybe (param $n i32) (call_indirect (param i32) (local.get $n) (i32.const 0)))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (i64.mul (i64.xor (i64.rotl (local.get $h) (i64.const 5)) (local.get $v)) (i64.const 0x9e3779b97f4a7c15)))
  (func $hf (param $v f64) (result i64)
    (select (i64.reinterpret_f64 (local.get $v)) (i64.const 0x7ff8000000000000) (f64.eq (local.get $v) (local.get $v))))
  (func $hr (param $v (ref null $box)) (result i64)
    (if (result i64) (ref.is_null (local.get $v)) (then (i64.const 0xdead)) (else (i64.extend_i32_u (struct.get $box 0 (local.get $v))))))
  ;; the word at i, not that of a NaN
  (func $word (param $i i32) (result i32) (local $x i32)
    (local.set $x (i32.mul (i32.add (local.get $i) (i32.const 77)) (i32.const 0x9E3779B1)))
    (local.set $x (i32.xor (local.get $x) (i32.shr_u (local.get $x) (i32.const 15))))
    (select (i32.and (local.get $x) (i32.const 0x0f030f07)) (local.get $x) (i32.and (local.get $x) (i32.const 0x10000))))
"""
WORD = "(call $word (local.get $i))"
FILL = {"b": WORD, "h": WORD, "w": WORD, "l": "(i64.mul (i64.extend_i32_s %s) (i64.const 0x10001))" % WORD,
        "f": "(f32.convert_i32_s (i32.shr_s %s (i32.const 20)))" % WORD, "d": "(f64.convert_i32_s (i32.shr_s %s (i32.const 20)))" % WORD,
        "r": "(if (result (ref null $box)) (i32.and (local.get $i) (i32.const 6)) (then (struct.new $box (local.get $i))) (else (ref.null $box)))"}
HASH = {"l": "%s", "f": "(call $hf (f64.promote_f32 %s))", "d": "(call $hf %s)", "r": "(call $hr %s)"}
ARRAYS = """  (global $a_%(x)s (mut (ref null $%(x)s)) (ref.null $%(x)s)) (global $b_%(x)s (mut (ref null $%(x)s)) (ref.null $%(x)s))
  (func $new_%(x)s (param $n i32) (result (ref null $%(x)s)) (local $k i32) (local $i i32) (local $a (ref null $%(x)s))
    (if (i32.lt_s (local.get $n) (i32.const 0)) (then (return (ref.null $%(x)s))))
    (local.set $a (array.new_default $%(x)s (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $k) (local.get $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 5)))
      (array.set $%(x)s (local.get $a) (local.get $k) %(fill)s)
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $arrays_%(x)s (param $la i32) (param $lb i32)
    (global.set $a_%(x)s (call $new_%(x)s (local.get $la)))
    (global.set $b_%(x)s (if (result (ref null $%(x)s)) (i32.eq (local.get $lb) (i32.const -2)) (then (global.get $a_%(x)s))
      (else (call $new_%(x)s (local.get $lb))))))
"""
HELD = """    (if (i32.eqz (ref.is_null (global.get $%(g)s))) (then
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_u (local.get $i) (array.len (global.get $%(g)s))))
        (local.set $h (call $mix (local.get $h) %(v)s))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))))
"""


def kind_of(seed, family):
    return random.Random(seed).choice(WEIGHTS) if family == "all" else family


def make(seed, family):
    """the module's text, and the calls: (function, arguments)"""
    r, kind = random.Random(seed), kind_of(seed, family)
    fns = [Fn(r, k, kind) for k in range(r.choice((2, 3, 3, 4)))]
    mems = ("", "$m1 ") if kind == "mem2" else ("",)
    each = lambda what, by: "    (loop $l %s\n      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const %d))) (i32.const %d))))\n" % (
        " ".join(what % m for m in mems), by, PAGE)
    # (a call through a table that is exported stays one)
    out = [HEAD % (" (memory $m1 1 1)" if kind == "mem2" else "", ' (export "table")' if r.random() < .6 else "")]
    out.append("  (func $reset (local $i i32)\n%s  )\n  (start $reset)\n" % each("(i32.store %%s(local.get $i) %s)" % WORD, 4))
    used = sorted({ELEMS[f.elem][4] for f in fns}) if "a" in KINDS[kind][1] else []
    out += [ARRAYS % {"x": x, "fill": FILL[x]} for x in used]
    out.append('  (func (export "state") (result i64) (local $i i32) (local $h i64)\n    (local.set $h (i64.extend_i32_u (global.get $g)))\n    (global.set $g (i32.const 0))\n')
    out.append(each("(local.set $h (call $mix (local.get $h) (i64.load %s(local.get $i))))", 8))
    for x in used:
        for g in ("a_" + x, "b_" + x):
            v = "(array.get%s $%s (global.get $%s) (local.get $i))" % ("_u" if x in "bh" else "", x, g)
            out.append(HELD % {"g": g, "v": HASH.get(x, "(i64.extend_i32_u %s)") % v})
        out.append("    (global.set $a_%s (ref.null $%s)) (global.set $b_%s (ref.null $%s))\n" % ((x,) * 4))
    out.append("    (call $reset)\n    (local.get $h))\n")
    return "".join(out) + "\n".join(f.text for f in fns) + ")\n", [("e%d" % f.number, f.args()) for f in fns for _ in range(36)]


def levels(seed, kind):
    """what a module is compiled with beside the reference: flags, and what the
    compiler finds in its environment"""
    r = random.Random(seed ^ 0x5a5a)
    o3 = O3 if kind == "flt" else O3 + " -fno-float-reassoc"
    return [("-O2", {}), ("-O2 -fexact-trap", {}), (o3, {}),
            ("-O2 " + " ".join("-fno-" + p for p in r.sample(OFF, r.randint(1, 3))), {}),
            r.choice((("-O2", {"WARMC_VEC_COPIES": "1"}), ("-O2 -fexact-trap", {"WARMC_VEC_COPIES": "2"}), ("-O2 -fno-bce -fno-unroll", {}),
                      (o3 + " -fexact-trap", {}), ("-O2 -fno-licm -fno-inline", {}), ("-O1", {})))]


REFERENCE = "-O0 -fexact-trap"


class Exits(fuzzrun.Runner):
    name, option, families = "exits", "kind", tuple(KINDS)

    @staticmethod
    def text(seed, family):
        return make(seed, family)[0]

    def answers(self, exe, calls):
        """what each call answers, or its trap, and `state` after it"""
        argv = [exe, "--catch"]
        for name, args in calls:
            argv += [name] + [str(x) for x in args] + ["--", "state", "--"]
        q = self.run(argv[:-1], stderr=subprocess.STDOUT)
        out = [l for l in q.stdout.split("\n") if l] if q else ["no end"]
        if q and len(out) != 2 * len(calls):
            out.append("exit code %d" % q.returncode)
        return out

    def against_wasmtime(self, text, calls, want, wast):
        w = [text]
        for i, (name, args) in enumerate(calls):
            types = re.findall(r"\(param \$\w+ (\w+)\)", re.search(r'\(func \(export "%s"\) (.*?)\(result' % name, text).group(1))
            call = '(invoke "%s" %s)' % (name, " ".join("(%s.const %d)" % x for x in zip(types, args)))
            got, state = want[2 * i], want[2 * i + 1]
            w.append('(assert_trap %s "%s")' % (call, got[6:].removesuffix(" executed")) if got.startswith("trap: ") else
                     "(assert_return %s (i64.const %s))" % (call, got[4:]))
            w.append('(assert_return (invoke "state") (i64.const %s))' % state[4:])
        with open(wast, "w") as fh:
            fh.write("\n".join(w) + "\n")
        q = self.wasmtime(["wast", "-W", "gc=y,function-references=y,exceptions=y,multi-memory=y", wast])
        if q and q.returncode:
            raise Wrong(REFERENCE + " is not wasmtime's", q.stderr.strip()[:600])

    def check(self, seed, text, wat, exe):
        calls = make(seed, self.a.family)[1]
        self.compile(wat, exe, REFERENCE)
        want = self.answers(exe, calls)
        if want == ["no end"]:          # (a loop that a wild number is the end of)
            return 0, 0
        if len(want) != 2 * len(calls):
            raise Wrong(REFERENCE + " does not answer", "\n".join(want[-3:]))
        if self.a.wasmtime:
            self.against_wasmtime(text, calls, want, wat + ".wast")
        for flags, env in levels(seed, kind_of(seed, self.a.family)):
            at = " ".join([flags] + ["%s=%s" % x for x in env.items()])
            self.compile(wat, exe, flags, env=env)
            got = self.answers(exe, calls)
            for i, (name, args) in enumerate(calls):
                g, w = got[2 * i:2 * i + 2], want[2 * i:2 * i + 2]
                if w[0].startswith("trap") and "-fexact-trap" not in flags:
                    g, w = g[:1], w[:1]
                if g != w:
                    raise Wrong("wrong at " + at, "%s(%s) and the state after it: %s, -O0 %s" % (
                        name, ", ".join(map(str, args)), " ".join(g) or "nothing", " ".join(w)))
        return len(calls), sum(x.startswith("trap") for x in want)


if __name__ == "__main__":
    sys.exit(fuzzrun.main(Exits, __doc__))
